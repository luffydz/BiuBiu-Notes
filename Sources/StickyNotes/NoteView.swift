import SwiftUI
import AppKit

/// 一条便签的界面（文字便签 / 任务清单共用同一个窗口）
struct NoteView: View {
    let noteID: UUID
    @ObservedObject var store: NoteStore
    let autoFocus: Bool

    @State private var text: String
    @State private var showPalette = false
    @State private var showReminderPopover = false
    @FocusState private var editorFocused: Bool
    @FocusState private var focusedItem: UUID?

    init(note: Note, store: NoteStore, autoFocus: Bool = false) {
        self.noteID = note.id
        _store = ObservedObject(wrappedValue: store)
        self.autoFocus = autoFocus
        _text = State(initialValue: note.text)
    }

    private var current: Note {
        store.note(id: noteID) ?? Note()
    }

    private var color: NoteColor { current.color }

    var body: some View {
        VStack(spacing: 0) {
            header
            if current.kind == .text {
                editor
            } else {
                checklist
            }
            footer
        }
        .background(color.background)
        .ignoresSafeArea()
        .contextMenu {
            Button("新建便签") {
                NoteWindowManager.shared.createNote()
            }
            Divider()
            Button("删除这条便签", role: .destructive) {
                NoteWindowManager.shared.delete(noteID)
            }
        }
        .onChange(of: current.kind) { _, newKind in
            // 从清单转回文字时，编辑框要同步成合并后的文本
            if newKind == .text {
                text = store.note(id: noteID)?.text ?? ""
            }
        }
    }

    // MARK: - 顶部工具栏

    private var header: some View {
        HStack(spacing: 2) {
            // 左边留给系统红绿灯（关闭 / 最小化 / 缩放）
            Spacer(minLength: 72)

            iconButton(
                systemName: current.reminderDate == nil ? "bell" : "bell.fill",
                active: current.reminderDate != nil,
                help: reminderHelp
            ) {
                showReminderPopover.toggle()
            }
            .popover(isPresented: $showReminderPopover, arrowEdge: .bottom) {
                ReminderPopover(
                    existing: current.reminderDate,
                    onSet: { date in
                        store.setReminder(noteID, date)
                        showReminderPopover = false
                    },
                    onClear: {
                        store.setReminder(noteID, nil)
                        showReminderPopover = false
                    }
                )
            }

            iconButton(
                systemName: current.kind == .text ? "checklist" : "text.alignleft",
                active: current.kind == .checklist,
                help: current.kind == .text ? "变成任务清单" : "转回纯文本"
            ) {
                toggleKind()
            }

            iconButton(
                systemName: current.isPinned ? "pin.fill" : "pin",
                active: current.isPinned,
                help: current.isPinned ? "取消置顶" : "置顶显示"
            ) {
                store.setPinned(noteID, !current.isPinned)
            }

            iconButton(systemName: "paintpalette", active: false, help: "换个颜色") {
                showPalette.toggle()
            }
            .popover(isPresented: $showPalette, arrowEdge: .bottom) {
                palette
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(color.header)
    }

    private var reminderHelp: String {
        if let date = current.reminderDate {
            return reminderText(date) + " 提醒"
        }
        return "设置提醒"
    }

    private func iconButton(
        systemName: String,
        active: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Color.black.opacity(active ? 0.62 : 0.32))
                .frame(width: 17, height: 17)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var palette: some View {
        HStack(spacing: 9) {
            ForEach(NoteColor.allCases) { candidate in
                Button {
                    store.setColor(noteID, candidate)
                    showPalette = false
                } label: {
                    Circle()
                        .fill(candidate.swatch)
                        .frame(width: 19, height: 19)
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    Color.black.opacity(candidate == color ? 0.55 : 0.12),
                                    lineWidth: candidate == color ? 1.6 : 1
                                )
                        }
                }
                .buttonStyle(.plain)
                .help(candidate.displayName)
            }
        }
        .padding(11)
    }

    // MARK: - 文字便签

    private var editor: some View {
        TextEditor(text: $text)
            .font(.system(size: 14))
            .lineSpacing(4)
            .foregroundStyle(Color.black.opacity(0.86))
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .padding(.horizontal, 8)
            .padding(.top, 4)
            .focused($editorFocused)
            .onChange(of: text) { _, newValue in
                store.updateText(noteID, newValue)
            }
            .onAppear {
                guard autoFocus else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    editorFocused = true
                }
            }
    }

    // MARK: - 任务清单

    private var checklist: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(current.items) { item in
                    ChecklistRow(
                        item: item,
                        focusedItem: $focusedItem,
                        onToggle: { store.toggleItem(noteID, item.id) },
                        onTextChange: { store.updateItemText(noteID, item.id, $0) },
                        onDelete: { store.deleteItem(noteID, item.id) },
                        onSetReminder: { date in
                            store.setItemReminder(noteID, itemID: item.id, date)
                        },
                        onSubmit: { addItem(after: item.id) }
                    )
                }
                addItemButton
            }
            .padding(.horizontal, 9)
            .padding(.top, 5)
            .padding(.bottom, 6)
        }
        .onAppear {
            guard autoFocus, let first = current.items.first else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                focusedItem = first.id
            }
        }
    }

    private var addItemButton: some View {
        Button {
            addItem(after: current.items.last?.id)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 13))
                Text("添加任务")
                    .font(.system(size: 12.5))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.black.opacity(0.32))
            .padding(.vertical, 4)
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addItem(after itemID: UUID?) {
        guard let newID = store.addItem(noteID, after: itemID) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            focusedItem = newID
        }
    }

    private func toggleKind() {
        let note = current

        if note.kind == .text {
            store.convertToChecklist(noteID)
            if let first = store.note(id: noteID)?.items.first {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    focusedItem = first.id
                }
            }
        } else {
            if note.doneCount > 0 {
                let alert = NSAlert()
                alert.messageText = "转回纯文本？"
                alert.informativeText = "清单里的勾选状态会丢失，任务文字会合并成多行文本。"
                alert.addButton(withTitle: "转回纯文本")
                alert.addButton(withTitle: "取消")
                NSApp.activate(ignoringOtherApps: true)
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            store.convertToText(noteID)
        }
    }

    // MARK: - 底部状态

    private var statText: String {
        if current.kind == .checklist {
            return "已完成 \(current.doneCount)/\(current.items.count)"
        }
        return "\(text.count) 字"
    }

    private var footer: some View {
        HStack(spacing: 5) {
            Text(statText)
                .monospacedDigit()
            Spacer(minLength: 8)
            if let date = current.reminderDate {
                HStack(spacing: 3) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 8))
                    Text(reminderText(date))
                }
                .foregroundStyle(Color.black.opacity(0.45))
            } else {
                Text("已自动保存")
            }
        }
        .font(.system(size: 9.5))
        .foregroundStyle(Color.black.opacity(0.26))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

// MARK: - 提醒弹窗（整条便签 / 单条任务共用）

private struct ReminderPopover: View {
    /// 当前已设的提醒时间（nil = 还没设）
    let existing: Date?
    let onSet: (Date) -> Void
    let onClear: () -> Void

    @State private var customMinutes = ""
    @State private var customDate = Date().addingTimeInterval(3600)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("提醒我")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                presetButton("15 分钟", minutes: 15)
                presetButton("30 分钟", minutes: 30)
                presetButton("1 小时", minutes: 60)
            }

            Divider()

            HStack(spacing: 6) {
                TextField("分钟", text: $customMinutes)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .frame(width: 56)
                Text("分钟后提醒")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("设定") {
                    applyCustomMinutes()
                }
                .disabled(customMinutesValue == nil)
            }

            Divider()

            HStack(spacing: 6) {
                DatePicker("", selection: $customDate, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Spacer(minLength: 4)
                Button("设定") {
                    onSet(customDate)
                }
            }

            if let date = existing {
                Divider()
                Button {
                    onClear()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "trash")
                            .font(.system(size: 9.5))
                        Text("清除提醒（\(reminderText(date))）")
                            .font(.system(size: 11.5))
                    }
                    .foregroundStyle(Color.red.opacity(0.8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 258)
        .onAppear {
            customDate = existing ?? Date().addingTimeInterval(3600)
            customMinutes = ""
        }
    }

    private func presetButton(_ title: String, minutes: Int) -> some View {
        Button {
            onSet(Date().addingTimeInterval(TimeInterval(minutes * 60)))
        } label: {
            Text(title)
                .font(.system(size: 11.5))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var customMinutesValue: Int? {
        guard let value = Int(customMinutes), value > 0 else { return nil }
        return value
    }

    private func applyCustomMinutes() {
        guard let minutes = customMinutesValue else { return }
        onSet(Date().addingTimeInterval(TimeInterval(minutes * 60)))
    }
}

/// 提醒时间的简短文字：今天 15:30 / 明天 09:00 / 12月9日 20:00
private func reminderText(_ date: Date) -> String {
    let calendar = Calendar.current
    let time = date.formatted(date: .omitted, time: .shortened)
    if calendar.isDateInToday(date) { return "今天 " + time }
    if calendar.isDateInTomorrow(date) { return "明天 " + time }
    return date.formatted(.dateTime.month().day()) + " " + time
}

// MARK: - 清单的一行

private struct ChecklistRow: View {
    let item: ChecklistItem
    let onToggle: () -> Void
    let onTextChange: (String) -> Void
    let onDelete: () -> Void
    /// 给这一条设提醒（nil = 清除）
    let onSetReminder: (Date?) -> Void
    let onSubmit: () -> Void

    @FocusState.Binding var focusedItem: UUID?

    @State private var text: String
    @State private var hovering = false
    @State private var showReminder = false

    init(
        item: ChecklistItem,
        focusedItem: FocusState<UUID?>.Binding,
        onToggle: @escaping () -> Void,
        onTextChange: @escaping (String) -> Void,
        onDelete: @escaping () -> Void,
        onSetReminder: @escaping (Date?) -> Void,
        onSubmit: @escaping () -> Void
    ) {
        self.item = item
        self._focusedItem = focusedItem
        self.onToggle = onToggle
        self.onTextChange = onTextChange
        self.onDelete = onDelete
        self.onSetReminder = onSetReminder
        self.onSubmit = onSubmit
        self._text = State(initialValue: item.text)
    }

    var body: some View {
        HStack(spacing: 7) {
            Button(action: onToggle) {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.black.opacity(item.isDone ? 0.5 : 0.28))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.isDone ? "标记为未完成" : "标记为已完成")

            if item.isDone {
                Text(item.text.isEmpty ? " " : item.text)
                    .font(.system(size: 13.5))
                    .strikethrough(true, color: Color.black.opacity(0.35))
                    .foregroundStyle(Color.black.opacity(0.38))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                TextField("输入任务…", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .focused($focusedItem, equals: item.id)
                    .onSubmit {
                        onSubmit()
                    }
                    .onChange(of: text) { _, newValue in
                        onTextChange(newValue)
                    }
            }

            // 单条提醒：每行最右侧常显，设了提醒就点亮
            Button {
                showReminder.toggle()
            } label: {
                Image(systemName: item.reminderDate == nil ? "bell" : "bell.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.black.opacity(bellOpacity))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.reminderDate.map { reminderText($0) + " 提醒" } ?? "给这条设个提醒")
            .popover(isPresented: $showReminder, arrowEdge: .bottom) {
                ReminderPopover(
                    existing: item.reminderDate,
                    onSet: { date in
                        onSetReminder(date)
                        showReminder = false
                    },
                    onClear: {
                        onSetReminder(nil)
                        showReminder = false
                    }
                )
            }

            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.35))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("删除这条任务")
            // 固定占位、只做淡入淡出，避免鼠标划过时闹铃位置左右跳
            .opacity(hovering ? 1 : 0)
            .allowsHitTesting(hovering)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 3)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(hovering ? Color.black.opacity(0.045) : Color.clear)
        )
        .onHover { hovering = $0 }
        .contextMenu {
            Button("删除这条任务", role: .destructive) {
                onDelete()
            }
        }
    }

    /// 没设提醒 = 淡色；设了 = 加深；已完成的任务再淡一档
    private var bellOpacity: Double {
        guard item.reminderDate != nil else { return 0.25 }
        return item.isDone ? 0.4 : 0.62
    }
}
