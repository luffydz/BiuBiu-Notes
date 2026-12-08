import Foundation
import Combine

/// 便签数据仓库：负责内存状态与磁盘持久化（内容 + 窗口位置分开存，避免拖动窗口时触发 UI 重绘）
final class NoteStore: ObservableObject {
    static let shared = NoteStore()

    @Published private(set) var notes: [Note] = []

    /// 窗口位置单独存放：只在保存/恢复时用，不参与 UI 绑定
    private var frames: [UUID: NoteFrame] = [:]

    private let notesURL: URL
    private let framesURL: URL
    private var pendingSave: DispatchWorkItem?

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("StickyNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        notesURL = dir.appendingPathComponent("notes.json")
        framesURL = dir.appendingPathComponent("layout.json")
        load()
    }

    // MARK: - 查询

    func note(id: UUID) -> Note? {
        notes.first { $0.id == id }
    }

    func frame(for id: UUID) -> NoteFrame? {
        frames[id]
    }

    // MARK: - 变更

    @discardableResult
    func createNote(text: String = "") -> Note {
        var note = Note()
        note.text = text
        if text.isEmpty {
            note.updatedAt = Date()
        }
        notes.append(note)
        scheduleSave()
        return note
    }

    func updateText(_ id: UUID, _ text: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].text != text else { return }
        notes[index].text = text
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    func setColor(_ id: UUID, _ color: NoteColor) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].color != color else { return }
        notes[index].color = color
        scheduleSave()
    }

    func setPinned(_ id: UUID, _ pinned: Bool) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].isPinned != pinned else { return }
        notes[index].isPinned = pinned
        scheduleSave()
    }

    // MARK: - 任务清单

    /// 文字便签 → 清单：每个非空行变成一条任务
    func convertToChecklist(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].kind == .text else { return }

        let lines = notes[index].text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var items: [ChecklistItem] = lines.map { line in
            var item = ChecklistItem()
            item.text = line
            return item
        }
        if items.isEmpty {
            items = [ChecklistItem()]
        }

        notes[index].items = items
        notes[index].kind = .checklist
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    /// 清单 → 文字：任务文字合成多行文本（勾选状态会丢，界面上已提示）
    func convertToText(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].kind == .checklist else { return }

        // 条目会被清空，先把每条已排的单条提醒全部撤掉，避免留下"幽灵闹铃"
        for item in notes[index].items {
            ReminderScheduler.shared.cancelItem(noteID: id, itemID: item.id)
        }

        notes[index].text = notes[index].items
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        notes[index].items = []
        notes[index].kind = .text
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    /// 在某条任务后面插入一条新任务，返回新任务 id
    @discardableResult
    func addItem(_ noteID: UUID, after itemID: UUID?) -> UUID? {
        guard let index = notes.firstIndex(where: { $0.id == noteID }) else { return nil }

        let item = ChecklistItem()
        var insertAt = notes[index].items.count
        if let itemID,
           let position = notes[index].items.firstIndex(where: { $0.id == itemID }) {
            insertAt = position + 1
        }
        notes[index].items.insert(item, at: insertAt)
        notes[index].updatedAt = Date()
        scheduleSave()
        return item.id
    }

    func updateItemText(_ noteID: UUID, _ itemID: UUID, _ text: String) {
        guard let index = notes.firstIndex(where: { $0.id == noteID }) else { return }
        guard let position = notes[index].items.firstIndex(where: { $0.id == itemID }) else { return }
        guard notes[index].items[position].text != text else { return }
        notes[index].items[position].text = text
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    func toggleItem(_ noteID: UUID, _ itemID: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == noteID }) else { return }
        guard let position = notes[index].items.firstIndex(where: { $0.id == itemID }) else { return }
        notes[index].items[position].isDone.toggle()
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    func deleteItem(_ noteID: UUID, _ itemID: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == noteID }) else { return }
        // 这一条如果排了提醒，先撤掉系统通知
        ReminderScheduler.shared.cancelItem(noteID: noteID, itemID: itemID)
        notes[index].items.removeAll { $0.id == itemID }
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    // MARK: - 提醒

    /// notify = false 时只改数据，不碰系统通知（读数据时用）
    func setReminder(_ id: UUID, _ date: Date?, notify: Bool = true) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].reminderDate = date
        scheduleSave()

        guard notify else { return }

        guard let date else {
            ReminderScheduler.shared.cancel(noteID: id)
            return
        }

        let title = notes[index].displayTitle
        ReminderScheduler.shared.ensureAuthorization { [weak self] granted in
            guard granted else {
                self?.setReminder(id, nil, notify: false)
                ReminderScheduler.shared.showPermissionAlert()
                return
            }
            ReminderScheduler.shared.schedule(noteID: id, title: title, at: date)
        }
    }

    /// 给清单里的某一条设置 / 清除提醒（和整条便签的提醒互不影响）
    func setItemReminder(_ noteID: UUID, itemID: UUID, _ date: Date?, notify: Bool = true) {
        guard let index = notes.firstIndex(where: { $0.id == noteID }),
              let position = notes[index].items.firstIndex(where: { $0.id == itemID }) else { return }
        notes[index].items[position].reminderDate = date
        scheduleSave()

        guard notify else { return }

        guard let date else {
            ReminderScheduler.shared.cancelItem(noteID: noteID, itemID: itemID)
            return
        }

        let itemText = notes[index].items[position].text
        let noteTitle = notes[index].displayTitle
        ReminderScheduler.shared.ensureAuthorization { [weak self] granted in
            guard granted else {
                self?.setItemReminder(noteID, itemID: itemID, nil, notify: false)
                ReminderScheduler.shared.showPermissionAlert()
                return
            }
            ReminderScheduler.shared.scheduleItem(
                noteID: noteID,
                itemID: itemID,
                itemText: itemText,
                noteTitle: noteTitle,
                at: date
            )
        }
    }

    /// 把还在未来的提醒重新登记到系统（App 重启后保证不丢）
    func reschedulePendingReminders() {
        let now = Date()
        for note in notes {
            if let date = note.reminderDate, date > now {
                ReminderScheduler.shared.schedule(noteID: note.id, title: note.displayTitle, at: date)
            }
            for item in note.items {
                guard let date = item.reminderDate, date > now else { continue }
                ReminderScheduler.shared.scheduleItem(
                    noteID: note.id,
                    itemID: item.id,
                    itemText: item.text,
                    noteTitle: note.displayTitle,
                    at: date
                )
            }
        }
    }

    func delete(_ id: UUID) {
        ReminderScheduler.shared.cancel(noteID: id)
        // 便签里的每一条单条提醒也一并撤掉
        if let note = notes.first(where: { $0.id == id }) {
            for item in note.items {
                ReminderScheduler.shared.cancelItem(noteID: id, itemID: item.id)
            }
        }
        notes.removeAll { $0.id == id }
        frames[id] = nil
        saveNow()
    }

    func setFrame(_ id: UUID, _ frame: NoteFrame) {
        frames[id] = frame
        scheduleSave()
    }

    // MARK: - 持久化

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        if let data = try? encoder.encode(notes) {
            try? data.write(to: notesURL, options: .atomic)
        }

        let stringKeyed = Dictionary(uniqueKeysWithValues: frames.map { ($0.key.uuidString, $0.value) })
        if let data = try? encoder.encode(stringKeyed) {
            try? data.write(to: framesURL, options: .atomic)
        }
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: notesURL),
           let decoded = try? decoder.decode([Note].self, from: data) {
            notes = decoded
        }

        // 已经过期的提醒直接清掉（对应的系统通知早前已经弹过了），单条提醒同理
        let now = Date()
        var cleanedExpired = false
        for index in notes.indices {
            if let date = notes[index].reminderDate, date <= now {
                notes[index].reminderDate = nil
                cleanedExpired = true
            }
            for position in notes[index].items.indices {
                if let date = notes[index].items[position].reminderDate, date <= now {
                    notes[index].items[position].reminderDate = nil
                    cleanedExpired = true
                }
            }
        }
        if cleanedExpired {
            scheduleSave()
        }

        if let data = try? Data(contentsOf: framesURL),
           let decoded = try? decoder.decode([String: NoteFrame].self, from: data) {
            var result: [UUID: NoteFrame] = [:]
            for (key, value) in decoded {
                if let id = UUID(uuidString: key) {
                    result[id] = value
                }
            }
            frames = result
        }
    }
}
