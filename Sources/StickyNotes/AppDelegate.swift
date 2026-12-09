import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {

    /// 菜单栏图标 + 下拉菜单（原生 NSMenu，风格和 BiuBiu Notch 一致）
    private var statusMenu: StatusMenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 菜单栏常驻，不占 Dock
        NSApp.setActivationPolicy(.accessory)

        statusMenu = StatusMenuController()

        registerHotKeys()

        ReminderScheduler.shared.configure()

        let store = NoteStore.shared
        if store.notes.isEmpty {
            store.createNote(text: Self.welcomeText)
        }
        NoteWindowManager.shared.openAll()
        store.reschedulePendingReminders()

        // 排查提醒不弹：STICKY_TEST_NOTI=<秒数> 时走真实提醒的代码路径，
        // 到点发一条真实的便签提醒，并把授权/排定/已投递状态写进日志
        if let raw = ProcessInfo.processInfo.environment["STICKY_TEST_NOTI"] {
            let delay = TimeInterval(Int(raw) ?? 5)
            ReminderScheduler.shared.startDiagnostics()
            ReminderScheduler.shared.logState("启动")
            ReminderScheduler.shared.ensureAuthorization { granted in
                ReminderScheduler.shared.logState("自检授权完成 granted=\(granted)")
                if let note = store.notes.first {
                    ReminderScheduler.shared.scheduleRealPathTest(
                        noteID: note.id,
                        title: note.displayTitle,
                        after: delay
                    )
                } else {
                    ReminderScheduler.shared.scheduleSelfTest(after: delay)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay + 6) {
                    ReminderScheduler.shared.logState("自检 \(Int(delay) + 6) 秒后")
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NoteStore.shared.saveNow()
    }

    private func registerHotKeys() {
        // ⌥⌘N 新建便签
        HotKeyManager.shared.register(
            keyCode: UInt32(kVK_ANSI_N),
            modifiers: UInt32(cmdKey | optionKey)
        ) {
            NoteWindowManager.shared.createNote()
        }

        // ⌥⌘H 收起 / 展开全部
        HotKeyManager.shared.register(
            keyCode: UInt32(kVK_ANSI_H),
            modifiers: UInt32(cmdKey | optionKey)
        ) {
            NoteWindowManager.shared.toggleAll()
        }
    }

    private static let welcomeText = """
    欢迎使用便签 👋

    · 拖动窗口空白处即可移动、拖边缘可缩放
    · 右上角调色板换颜色；想让它浮在最上层时点一下图钉（默认不置顶）
    · 点清单图标 → 变成任务清单，回车就能一直往下加任务
    · 点铃铛 → 15 分钟 / 30 分钟 / 1 小时后提醒，也能自己填时间
    · 点 ✕ 只是关掉窗口，便签仍留在菜单栏里
    · ⌥⌘N 新建便签，⌥⌘H 收起／展开全部
    """
}
