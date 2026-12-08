import AppKit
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

    /// 缩进去后留在屏幕里的那一小条（小尾巴）宽度
    private let dockedVisibleWidth: CGFloat = 16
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
        window.title = "biubiu便签"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // 保留系统红绿灯（关闭/最小化/缩放），外观与系统窗口一致
        window.isMovableByWindowBackground = true
        window.isOpaque = true
        window.backgroundColor = note.color.nsBackground
        window.minSize = NSSize(width: 240, height: 180)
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
        homeFrame = window.frame
        scheduleFrameSave()
    }

    func windowDidResize(_ notification: Notification) {
        guard !isDocked, !isAnimatingDock else { return }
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

    /// 缩进去以后露在屏幕里的那一小条（屏幕坐标）
    private func visibleTabRect() -> NSRect {
        window.frame.intersection(screenVisibleFrame)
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
            // 鼠标碰到露在屏幕里的那一小条 → 滑出来
            if visibleTabRect().insetBy(dx: -8, dy: -24).contains(mouse) {
                diag("鼠标碰到小尾巴 → undock")
                undock()
            }
            return
        }

        if window.frame.insetBy(dx: -2, dy: -2).contains(mouse) {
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

        var target = frame
        switch side {
        case .right:
            target.origin.x = visible.maxX - dockedVisibleWidth
        case .left:
            target.origin.x = visible.minX - (frame.width - dockedVisibleWidth)
        }

        isDocked = true
        dockedFrame = target
        diag("dock 落位 target=\(target)")
        // 缩起来后小尾巴要在所有桌面都能看到
        setDockedCollectionBehavior(true)
        // 直接落位，不做帧动画：动画中途切桌面会被系统打断，留下整块便签的残影
        isAnimatingDock = true
        window.setFrame(target, display: true)
        isAnimatingDock = false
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

    private func undock() {
        guard isDocked else { return }
        isDocked = false
        lastMouseInside = Date()
        diag("undock home=\(homeFrame) 夹后=\(clampedToVisible(homeFrame))")

        // 先让它归属到用户眼前这个桌面：moveToActiveSpace 会在窗口被激活时
        // 把它挪到当前空间，而不是把当前空间切走
        window.collectionBehavior = [.moveToActiveSpace, .managed]
        window.orderFront(nil)
        // 展开时必须整块回到屏幕里：如果原来被拖成半截露在屏幕外，这里夹回可见区域
        window.setFrame(clampedToVisible(homeFrame), display: true)

        // 注意：这里绝不做 NSApp.activate / makeKeyAndOrderFront 兜底。
        // 激活一个窗口在别的桌面上的 App，系统会直接把当前桌面切到那个窗口所在的桌面
        // （表现就是"在 B 桌面四指上滑，结果跳到 A 桌面"）。归属交给 .moveToActiveSpace 自己处理。

        // 归属稳定后改回普通行为，这样它还能被手动拖到别的桌面
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, !self.isDocked else { return }
            self.window.collectionBehavior = self.expandedBehavior
        }
    }

    /// 缩在边缘时 = 所有桌面都能看到小尾巴；展开时 = 普通可管理窗口
    /// 注意：展开状态不要加 .fullScreenAuxiliary —— 带这个标记的窗口会被系统当成
    /// "全屏空间附属窗口"，在调度中心的普通桌面缩略图里就不会被绘制出来
    private func setDockedCollectionBehavior(_ docked: Bool) {
        window.collectionBehavior = docked ? [.canJoinAllSpaces, .managed] : expandedBehavior
    }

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
