import AppKit

/// 菜单栏图标 + 原生下拉菜单。
/// 风格对齐 BiuBiu Notch：状态栏图标配一个系统 NSMenu，
/// 不用 SwiftUI 的自定义面板，下拉出来就是系统菜单的样子。
final class StatusMenuController: NSObject, NSMenuDelegate {

    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    /// 由 AppDelegate 持有，活到进程结束
    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "BiuBiu便签")
            button.image?.isTemplate = true
        }

        menu.delegate = self
        statusItem.menu = menu
    }

    // MARK: - 每次点开菜单时按最新数据重建

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    private func rebuild() {
        menu.removeAllItems()

        let newItem = NSMenuItem(title: "新建便签", action: #selector(createNote), keyEquivalent: "n")
        newItem.keyEquivalentModifierMask = [.command, .option]
        newItem.target = self
        menu.addItem(newItem)

        let notes = NoteStore.shared.notes.sorted { $0.updatedAt > $1.updatedAt }

        if !notes.isEmpty {
            menu.addItem(.separator())
            for note in notes {
                let open = NoteWindowManager.shared.isOpen(note.id)
                let item = NSMenuItem(title: note.displayTitle, action: #selector(showNote(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = note.id
                item.image = dot(color: note.color.nsSwatch, filled: open)
                item.toolTip = open ? "已打开，点击切到这条便签" : "点击打开这条便签"
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let showAll = NSMenuItem(title: "显示全部便签", action: #selector(showAll), keyEquivalent: "")
        showAll.target = self
        menu.addItem(showAll)

        let hideAll = NSMenuItem(title: "收起全部窗口", action: #selector(hideAll), keyEquivalent: "h")
        hideAll.keyEquivalentModifierMask = [.command, .option]
        hideAll.target = self
        menu.addItem(hideAll)

        if !notes.isEmpty {
            let deleteItem = NSMenuItem(title: "删除便签", action: nil, keyEquivalent: "")
            let deleteMenu = NSMenu()
            for note in notes {
                let item = NSMenuItem(title: note.displayTitle, action: #selector(deleteNote(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = note.id
                deleteMenu.addItem(item)
            }
            deleteItem.submenu = deleteMenu
            menu.addItem(deleteItem)
        }

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 BiuBiu便签", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    /// 实心点 = 窗口已打开，空心点 = 收在菜单里没打开
    private func dot(color: NSColor, filled: Bool) -> NSImage {
        let size = NSSize(width: 10, height: 10)
        let image = NSImage(size: size)
        image.lockFocus()
        let path = NSBezierPath(ovalIn: NSRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1))
        if filled {
            color.setFill()
            path.fill()
        } else {
            color.setStroke()
            path.lineWidth = 1.4
            path.stroke()
        }
        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    // MARK: - 菜单动作

    @objc private func createNote() {
        NoteWindowManager.shared.createNote()
    }

    @objc private func showNote(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        NoteWindowManager.shared.show(id)
    }

    @objc private func showAll() {
        NoteWindowManager.shared.openAll()
    }

    @objc private func hideAll() {
        NoteWindowManager.shared.hideAll()
    }

    @objc private func deleteNote(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        NoteWindowManager.shared.delete(id)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
