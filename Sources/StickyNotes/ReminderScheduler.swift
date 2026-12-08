import Foundation
import AppKit
import UserNotifications

/// 便签提醒：用系统本地通知实现，App 没开着也能按时弹出来
final class ReminderScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderScheduler()

    private let center = UNUserNotificationCenter.current()
    private var diagTimer: Timer?

    private override init() {
        super.init()
    }

    func configure() {
        center.delegate = self
    }

    // MARK: - 诊断（仅 STICKY_DIAG=1 时写日志，和窗口日志同一个文件）

    private var diagEnabled: Bool {
        ProcessInfo.processInfo.environment["STICKY_DIAG"] == "1"
    }

    private func diag(_ message: String) {
        guard diagEnabled else { return }
        let line = "[\(Date().formatted(date: .omitted, time: .standard))] [提醒] \(message)\n"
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

    /// 记录授权状态 + 当前排定的通知清单，用来排查"设了却不弹"
    func logState(_ tag: String) {
        guard diagEnabled else { return }
        center.getNotificationSettings { settings in
            let status = settings.authorizationStatus.rawValue
            let alert = settings.alertSetting.rawValue
            let sound = settings.soundSetting.rawValue
            let notifCenter = settings.notificationCenterSetting.rawValue
            self.center.getPendingNotificationRequests { requests in
                let list = requests.map { $0.identifier }.joined(separator: ", ")
                self.center.getDeliveredNotifications { delivered in
                    let shown = delivered.map { $0.request.identifier }.joined(separator: ", ")
                    self.diag("\(tag) 授权=\(status) alert=\(alert) sound=\(sound) 通知中心=\(notifCenter) pending=\(requests.count) [\(list)] 已投递=\(delivered.count) [\(shown)]")
                }
            }
        }
    }

    /// 自检用：几秒后发一条测试通知，确认整条链路通不通
    func scheduleSelfTest(after seconds: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = "提醒自检"
        content.body = "看到这条横幅，说明通知链路是通的"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        let request = UNNotificationRequest(
            identifier: "selftest-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        center.add(request) { error in
            self.diag("自检通知 add: \(error?.localizedDescription ?? "ok")")
        }
    }

    /// 自检用：完全走真实便签提醒的代码路径（含 noteID 的 userInfo、同一套 identifier 规则）
    func scheduleRealPathTest(noteID: UUID, title: String, after seconds: TimeInterval) {
        let date = Date().addingTimeInterval(seconds)
        diag("真实路径测试 noteID=\(noteID) 定于 \(date)")
        schedule(noteID: noteID, title: title, at: date)
    }

    /// 诊断节拍（仅 STICKY_DIAG=1）：每 10 秒记一次 pending / 已投递，便于看通知是否真的被系统收下
    func startDiagnostics() {
        guard diagEnabled, diagTimer == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            self?.logState("心跳")
        }
        RunLoop.main.add(timer, forMode: .common)
        diagTimer = timer
    }

    // MARK: - 权限

    /// 确认有通知权限，没有就向系统申请一次
    func ensureAuthorization(_ completion: @escaping (Bool) -> Void) {
        center.getNotificationSettings { settings in
            self.diag("查询授权 status=\(settings.authorizationStatus.rawValue)")
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                DispatchQueue.main.async { completion(true) }
            case .notDetermined:
                self.center.requestAuthorization(options: [.alert, .sound]) { granted, error in
                    if let error {
                        NSLog("[便签] 通知授权失败: \(error.localizedDescription)")
                    }
                    self.diag("申请授权 granted=\(granted) err=\(error?.localizedDescription ?? "-")")
                    DispatchQueue.main.async { completion(granted) }
                }
            default:
                self.diag("授权被拒（系统设置里关掉了）")
                DispatchQueue.main.async { completion(false) }
            }
        }
    }

    func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "无法发送提醒"
        alert.informativeText = "系统里的通知权限被关掉了。请在「系统设置 → 通知 → 便签」里允许通知，然后重新设置一次提醒。"
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - 安排 / 取消

    func schedule(noteID: UUID, title: String, at date: Date) {
        cancel(noteID: noteID)

        let content = UNMutableNotificationContent()
        content.title = "便签提醒"
        content.body = title.isEmpty ? "有一条便签到时间了" : title
        content.sound = .default
        content.userInfo = ["noteID": noteID.uuidString]

        let interval = max(1, date.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(
            identifier: identifier(for: noteID),
            content: content,
            trigger: trigger
        )

        center.add(request) { error in
            if let error {
                NSLog("[便签] 提醒设置失败: \(error.localizedDescription)")
            }
            self.diag("整条提醒 add \(self.identifier(for: noteID)) 于 \(date) err=\(error?.localizedDescription ?? "ok")")
            self.logState("整条 add 后")
        }
    }

    func cancel(noteID: UUID) {
        let id = identifier(for: noteID)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    // MARK: - 单条任务提醒

    /// 给清单里的某一条设置提醒（和整条便签的提醒互不影响）
    func scheduleItem(noteID: UUID, itemID: UUID, itemText: String, noteTitle: String, at date: Date) {
        cancelItem(noteID: noteID, itemID: itemID)

        let content = UNMutableNotificationContent()
        content.title = "任务提醒"
        let trimmed = itemText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            content.body = noteTitle.isEmpty ? "有一条任务到时间了" : noteTitle
        } else {
            content.body = trimmed
        }
        content.sound = .default
        content.userInfo = [
            "kind": "item",
            "noteID": noteID.uuidString,
            "itemID": itemID.uuidString,
        ]

        let interval = max(1, date.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(
            identifier: itemIdentifier(for: noteID, itemID),
            content: content,
            trigger: trigger
        )

        center.add(request) { error in
            if let error {
                NSLog("[便签] 任务提醒设置失败: \(error.localizedDescription)")
            }
            self.diag("单条提醒 add \(self.itemIdentifier(for: noteID, itemID)) 于 \(date) err=\(error?.localizedDescription ?? "ok")")
            self.logState("单条 add 后")
        }
    }

    func cancelItem(noteID: UUID, itemID: UUID) {
        let id = itemIdentifier(for: noteID, itemID)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    private func itemIdentifier(for noteID: UUID, _ itemID: UUID) -> String {
        "item-reminder-\(noteID.uuidString)-\(itemID.uuidString)"
    }

    private func identifier(for noteID: UUID) -> String {
        "note-reminder-\(noteID.uuidString)"
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        diag("系统投递通知 id=\(notification.request.identifier)")
        // App 在前台时也把横幅弹出来
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let rawNote = info["noteID"] as? String
        let rawItem = info["itemID"] as? String

        if let rawNote, let id = UUID(uuidString: rawNote) {
            let itemID = rawItem.flatMap { UUID(uuidString: $0) }
            DispatchQueue.main.async {
                NoteWindowManager.shared.show(id)
                // 已经提醒过了，清掉提醒标记（单条 / 整条分别清）
                if let itemID {
                    NoteStore.shared.setItemReminder(id, itemID: itemID, nil, notify: false)
                } else {
                    NoteStore.shared.setReminder(id, nil, notify: false)
                }
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        completionHandler()
    }
}
