import AppKit
import SwiftUI
import Combine

/// 管理所有便签窗口的打开/关闭/新建
final class NoteWindowManager: ObservableObject {
    static let shared = NoteWindowManager()

    /// 当前打开的便签 id（菜单栏列表据此高亮）
    @Published private(set) var openIDs: Set<UUID> = []

    private var controllers: [UUID: NoteWindowController] = [:]
    private var store: NoteStore { NoteStore.shared }

    private init() {}

    // MARK: - 打开 / 关闭

    func show(_ id: UUID) {
        if let existing = controllers[id] {
            existing.present()
            return
        }
        guard let note = store.note(id: id) else { return }

        let controller = NoteWindowController(note: note, store: store, autoFocus: false)
        controller.onClosed = { [weak self] closedID in
            self?.controllers[closedID] = nil
            self?.openIDs.remove(closedID)
        }
        controllers[id] = controller
        openIDs.insert(id)
        controller.present()
    }

    func openAll() {
        for note in store.notes {
            show(note.id)
        }
    }

    func createNote() {
        let note = store.createNote()
        let frame = nextCascadeFrame()
        store.setFrame(note.id, frame)

        let controller = NoteWindowController(note: note, store: store, autoFocus: true)
        controller.onClosed = { [weak self] closedID in
            self?.controllers[closedID] = nil
            self?.openIDs.remove(closedID)
        }
        controllers[note.id] = controller
        openIDs.insert(note.id)
        controller.present()
    }

    func hide(_ id: UUID) {
        controllers[id]?.close()
    }

    func hideAll() {
        for controller in controllers.values {
            controller.close()
        }
    }

    func toggleAll() {
        if controllers.isEmpty {
            openAll()
        } else {
            hideAll()
        }
    }

    func isOpen(_ id: UUID) -> Bool {
        controllers[id] != nil
    }

    func delete(_ id: UUID) {
        guard let note = store.note(id: id) else { return }

        if note.hasContent {
            let alert = NSAlert()
            alert.messageText = "删除这条便签？"
            alert.informativeText = "「\(note.displayTitle)」删除后无法恢复。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除")
            alert.addButton(withTitle: "取消")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        controllers[id]?.close()
        store.delete(id)
    }

    // MARK: - 新建窗口位置

    /// 没有保存过位置时的默认位置：屏幕中央偏上
    func defaultFrame() -> NoteFrame {
        guard let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else {
            return NoteFrame.standard
        }
        let width = 300.0
        let height = 320.0
        return NoteFrame(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2 + 60,
            width: width,
            height: height
        )
    }

    private func nextCascadeFrame() -> NoteFrame {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return NoteFrame.standard }

        let width = 300.0
        let height = 320.0
        let step = Double(controllers.count % 6) * 28.0
        let x = visible.midX - width / 2 + step
        let y = visible.midY - height / 2 + 140 - step
        return NoteFrame(x: x, y: y, width: width, height: height)
    }
}
