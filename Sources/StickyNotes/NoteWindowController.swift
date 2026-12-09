import AppKit
import QuartzCore
import SwiftUI
import Combine

/// 让 SwiftUI 内容铺满整个窗口（不再为标题栏自动让出顶部 28pt），
/// 这样自定义工具栏就能和系统红绿灯处在同一行。
final class FullBleedHostingView<Content: View>: NSHostingView<Content> {
    override var safeAreaInsets: NSEdgeInsets {
        NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    }
}

/// 单条便签的窗口
final class NoteWindowController: NSObject, NSWindowDelegate {
    let noteID: UUID

    private let store: NoteStore
    private(set) var window: NSWindow
    private var frameSaveWork: DispatchWorkItem?
    private var subscription: AnyCancellable?

    // MARK: - 边缘自动缩进

    /// 收起后露在屏幕里的宽度：大约是窗口圆角的宽度，视觉上就是一条圆角边
    private let dockedVisibleWidth: CGFloat = 12
    /// 展开时的窗口最小尺寸
    private static let expandedMinSize = NSSize(width: 240, height: 180)
    /// 收起 / 展开的动画时长（对齐系统通知从屏幕边缘滑入的手感）
    private let dockAnimationDuration: TimeInterval = 0.24
    private let undockAnimationDuration: TimeInterval = 0.28
    /// 距离屏幕左/右边缘多近才允许自动缩进（超出这个范围就原地不动）
    private let dockThreshold: CGFloat = 48
    private enum DockSide {
        case left
        case right
    }
    private var isDocked = false
    private var isAnimatingDock = false
    /// 缩进去以后窗口实际的落位
    private var dockedFrame: NSRect?
    /// 展开时的窗口位置，缩进去之后用它还原
    private var homeFrame: NSRect = .zero
    private var lastMouseInside = Date()
    /// 这一次展开是"鼠标碰边缘"引起的：鼠标一离开便签就立刻收回去，不再等 1.8s
    private var isHoverExpanded = false
    /// 刚因为鼠标离开而收起：要等鼠标先离开边缘热区，才允许再次滑出（否则会在边缘来回抽动）
    private var suppressHoverUntilLeave = false
    /// 刚打开的一小段时间内不自动缩进，先让人看清便签
    private var suppressDockUntil = Date.distantPast
    private var mouseTimer: Timer?
    private var lastSystemUIState = false

    var onClosed: ((UUID) -> Void)?

    init(note: Note, store: NoteStore, autoFocus: Bool) {
        self.noteID = note.id
        self.store = store

        let saved = store.frame(for: note.id) ?? NoteWindowManager.shared.defaultFrame()
        let rect = NoteWindowController.sanitized(saved.rect)

        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        super.init()

        homeFrame = rect

        window.delegate = self
        window.isReleasedWhenClosed = false
        window.title = "BiuBiu便签"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // 保留系统红绿灯（关闭/最小化/缩放），外观与系统窗口一致
        window.isMovableByWindowBackground = true
        window.isOpaque = true
        window.backgroundColor = note.color.nsBackground
        window.minSize = NoteWindowController.expandedMinSize
        // 便签属于它所在的那个桌面：保留 .managed，才能在调度中心里被拖到别的桌面
        window.collectionBehavior = [.managed]
        window.level = note.isPinned ? .floating : .normal
        window.hidesOnDeactivate = false

        let root = NoteView(note: note, store: store, autoFocus: autoFocus)
        let hosting = FullBleedHostingView(rootView: root)
        hosting.autoresizingMask = [.width, .height]
        window.contentView = hosting
        hosting.frame = window.contentView?.bounds ?? rect

        // 颜色 / 置顶状态变化时同步窗口背景与层级
        subscription = store.$notes.sink { [weak self] notes in
            guard let self,
                  let current = notes.first(where: { $0.id == self.noteID }) else { return }

            let background = current.color.nsBackground
            if self.window.backgroundColor != background {
                self.window.backgroundColor = background
            }

            let level: NSWindow.Level = current.isPinned ? .floating : .normal
            if self.window.level != level {
                self.window.level = level
            }
        }

        // 切换桌面时把缩起来的小尾巴钉回原位
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceDidChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
    }

    // MARK: - 显示 / 关闭

    func present() {
        diag("present 进入 isDocked=\(isDocked) frame=\(window.frame)")
        // 从菜单栏点开时，如果它正缩在边缘，先完整滑出来（并归属到当前桌面）
        if isDocked && !isAnimatingDock {
            undock()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        lastMouseInside = Date()
        suppressDockUntil = Date().addingTimeInterval(2.5)
        startMouseTracking()
    }

    private func diag(_ message: String) {
        guard ProcessInfo.processInfo.environment["STICKY_DIAG"] == "1" else { return }
        let line = "[\(Date().formatted(date: .omitted, time: .standard))] \(message) | frame=\(window.frame) docked=\(isDocked) behavior=\(window.collectionBehavior.rawValue) screen=\(screenVisibleFrame)\n"
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StickyNotes/diag.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8) ?? Data())
            try? handle.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func close() {
        guard window.isVisible else { return }
        window.close()
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        guard !isDocked, !isAnimatingDock else { return }
        // 用户手动拖过窗口，就当成普通窗口对待（不再鼠标一离开就收）
        isHoverExpanded = false
        homeFrame = window.frame
        scheduleFrameSave()
    }

    func windowDidResize(_ notification: Notification) {
        guard !isDocked, !isAnimatingDock else { return }
        isHoverExpanded = false
        homeFrame = window.frame
        scheduleFrameSave()
    }

    func windowWillClose(_ notification: Notification) {
        stopMouseTracking()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        persistFrame()
        subscription?.cancel()
        subscription = nil
        window.delegate = nil
        onClosed?(noteID)
    }

    // MARK: - 位置持久化

    private func scheduleFrameSave() {
        frameSaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.persistFrame()
        }
        frameSaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func persistFrame() {
        frameSaveWork?.cancel()
        frameSaveWork = nil
        // 缩在边缘时的位置不算，只记展开的位置；而且存的必须是整块可见的位置
        let frame = (isDocked || isAnimatingDock) ? homeFrame : window.frame
        guard frame.width >= 1, frame.height >= 1 else { return }
        store.setFrame(noteID, NoteFrame(rect: clampedToVisible(frame)))
    }

    // MARK: - 边缘自动缩进

    private var screenVisibleFrame: NSRect {
        (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
    }

    /// 调度中心 / Exposé / 台前调度 正在显示时，前台 App 会是系统的这几个进程
    private var isSystemUIActive: Bool {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return id == "com.apple.dock"
            || id == "com.apple.WindowManager"
            || id == "com.apple.exposelauncher"
    }

    private func startMouseTracking() {
        guard mouseTimer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.handleMouseTick()
        }
        // 用 .common 模式，拖窗口/看菜单时也能持续判断
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer
    }

    private func stopMouseTracking() {
        mouseTimer?.invalidate()
        mouseTimer = nil
    }

    private func handleMouseTick() {
        guard window.isVisible, !isAnimatingDock else { return }

        // 状态变化时记一笔，方便确认"调度中心是否被识别出来了"
        let systemUI = isSystemUIActive
        if systemUI != lastSystemUIState {
            lastSystemUIState = systemUI
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil"
            diag("系统UI状态变化 isSystemUIActive=\(systemUI) frontmost=\(front)")
        }

        guard Date() >= suppressDockUntil else { return }
        // 调度中心 / Exposé 打开时不要碰边展开：否则会激活窗口、把调度中心顶掉并跳到便签所在桌面
        guard !systemUI else { return }

        let mouse = NSEvent.mouseLocation

        if isDocked {
            // 鼠标碰到露出来的那一条 → 滑出来（命中范围放宽，免得要精确怼准）
            let hitRect = visibleTabRect().insetBy(dx: -8, dy: -12)
            if suppressHoverUntilLeave {
                // 刚被鼠标"甩开"收回去：鼠标还贴在热区里，先别又滑出来
                if !hitRect.contains(mouse) {
                    suppressHoverUntilLeave = false
                }
                return
            }
            if hitRect.contains(mouse) {
                diag("鼠标碰到贴边条 → undock（鼠标离开即收回）")
                undock(hover: true)
            }
            return
        }

        let mouseInside = window.frame.insetBy(dx: -2, dy: -2).contains(mouse)

        if isHoverExpanded, !mouseInside, !window.isKeyWindow {
            // 鼠标碰边缘滑出来的便签：鼠标离开便签区域就立刻收回，不等 1.8s
            diag("鼠标离开便签（碰边缘展开态）→ 立即 dock")
            lastMouseInside = Date()
            dock()
            return
        }

        if mouseInside {
            lastMouseInside = Date()
        } else if !window.isKeyWindow,
                  !NSApp.isActive,
                  Date().timeIntervalSince(lastMouseInside) > 1.8 {
            diag("鼠标离开 1.8s 且 App 不活跃 → dock")
            dock()
        }
    }

    /// 只有贴着左/右屏幕边缘（一定范围内）才缩进去；在屏幕中间就原地不动
    private func dock() {
        guard !isDocked else { return }
        guard let side = dockSide(for: window.frame) else { return }

        let visible = screenVisibleFrame
        let frame = window.frame
        guard visible.width > 0, frame.width > dockedVisibleWidth + 60 else { return }

        homeFrame = frame

        // 只是横向移出屏幕，窗口尺寸不变：露出来的那一条正好是窗口圆角的宽度
        var target = frame
        switch side {
        case .right:
            target.origin.x = visible.maxX - dockedVisibleWidth
        case .left:
            target.origin.x = visible.minX - (frame.width - dockedVisibleWidth)
        }

        isDocked = true
        dockedFrame = target
        // 收起瞬间鼠标可能还贴在边缘热区里：等它离开后，才允许再次碰边滑出
        isHoverExpanded = false
        suppressHoverUntilLeave = true
        diag("dock 落位 target=\(target)")
        // 收起来后这一条要在所有桌面都能看到
        setDockedCollectionBehavior(true)
        animateFrame(to: target, duration: dockAnimationDuration)
    }

    /// 缩在边缘时 = 所有桌面都能看到那一条；展开时 = 普通可管理窗口
    private func setDockedCollectionBehavior(_ docked: Bool) {
        window.collectionBehavior = docked ? [.canJoinAllSpaces, .managed] : expandedBehavior
    }

    /// 收起后露在屏幕里的那一条（屏幕坐标）
    private func visibleTabRect() -> NSRect {
        window.frame.intersection(screenVisibleFrame)
    }

    /// 平滑滑出 / 滑入：easeOut，手感对齐系统通知从屏幕边缘出入
    private func animateFrame(to target: NSRect, duration: TimeInterval, completion: (() -> Void)? = nil) {
        isAnimatingDock = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().setFrame(target, display: true)
        }, completionHandler: { [weak self] in
            guard let self else { return }
            // 动画结束后精确落位，抹掉系统取整带来的像素误差
            self.window.setFrame(target, display: true)
            self.isAnimatingDock = false
            completion?()
        })
    }

    /// 判断这个位置靠近哪一侧边缘，不靠边就返回 nil
    private func dockSide(for frame: NSRect) -> DockSide? {
        let visible = screenVisibleFrame
        guard visible.width > 0 else { return nil }

        let gapLeft = frame.minX - visible.minX
        let gapRight = visible.maxX - frame.maxX

        let nearLeft = gapLeft <= dockThreshold
        let nearRight = gapRight <= dockThreshold

        switch (nearLeft, nearRight) {
        case (true, true):
            return gapLeft <= gapRight ? .left : .right
        case (true, false):
            return .left
        case (false, true):
            return .right
        default:
            return nil
        }
    }

    private func undock(hover: Bool = false) {
        guard isDocked else { return }
        isDocked = false
        // 碰边缘滑出来的记为"悬停展开"：鼠标离开就立刻收回
        isHoverExpanded = hover
        suppressHoverUntilLeave = false
        lastMouseInside = Date()
        diag("undock home=\(homeFrame) 夹后=\(clampedToVisible(homeFrame))")

        // 先让它归属到用户眼前这个桌面：moveToActiveSpace 会在窗口被激活时
        // 把它挪到当前空间，而不是把当前空间切走
        window.collectionBehavior = [.moveToActiveSpace, .managed]

        // 窗口本来就停在贴边那条位置，直接滑回原处
        // （如果原来被拖成半截露在屏幕外，这里夹回可见区域）
        window.orderFront(nil)
        animateFrame(to: clampedToVisible(homeFrame), duration: undockAnimationDuration)

        // 注意：这里绝不做 NSApp.activate / makeKeyAndOrderFront 兜底。
        // 激活一个窗口在别的桌面上的 App，系统会直接把当前桌面切到那个窗口所在的桌面
        // （表现就是"在 B 桌面四指上滑，结果跳到 A 桌面"）。归属交给 .moveToActiveSpace 自己处理。

        // 归属稳定后改回普通行为，这样它还能被手动拖到别的桌面
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, !self.isDocked else { return }
            self.window.collectionBehavior = self.expandedBehavior
        }
    }

    /// 展开状态的行为：普通可管理窗口，能被手动拖到别的桌面
    /// 注意：不要加 .fullScreenAuxiliary —— 带这个标记的窗口会被系统当成
    /// "全屏空间附属窗口"，在调度中心的普通桌面缩略图里就不会被绘制出来
    private var expandedBehavior: NSWindow.CollectionBehavior {
        [.managed]
    }

    /// 把窗口位置夹进屏幕可见区域，保证整块便签都看得到
    private func clampedToVisible(_ frame: NSRect) -> NSRect {
        let visible = screenVisibleFrame
        guard visible.width > 0, visible.height > 0 else { return frame }

        var result = frame
        let maxX = max(visible.minX, visible.maxX - result.width)
        result.origin.x = min(max(result.minX, visible.minX), maxX)

        let maxY = max(visible.minY, visible.maxY - result.height)
        result.origin.y = min(max(result.minY, visible.minY), maxY)

        return result
    }

    /// 切桌面时把缩起来的窗口钉回小尾巴位置，避免系统重排后露出整块便签
    @objc private func activeSpaceDidChange() {
        diag("切桌面 回调 isOnActiveSpace=\(window.isOnActiveSpace)")
        guard isDocked, let dockedFrame else { return }
        if window.frame != dockedFrame {
            isAnimatingDock = true
            window.setFrame(dockedFrame, display: true)
            isAnimatingDock = false
        }
    }

    // MARK: - 屏幕校验

    /// 位置如果落在屏幕外（比如拔掉了外接屏），回到主屏中央
    private static func sanitized(_ rect: NSRect) -> NSRect {
        var safe = rect
        safe.size.width = max(safe.width, 240)
        safe.size.height = max(safe.height, 180)

        let onScreen = NSScreen.screens.contains { screen in
            let intersection = screen.visibleFrame.intersection(safe)
            return intersection.width > 80 && intersection.height > 80
        }
        if onScreen { return safe }

        guard let visible = NSScreen.main?.visibleFrame else { return safe }
        return NSRect(
            x: visible.midX - safe.width / 2,
            y: visible.midY - safe.height / 2,
            width: safe.width,
            height: safe.height
        )
    }
}
