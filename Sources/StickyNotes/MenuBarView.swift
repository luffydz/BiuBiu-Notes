import SwiftUI
import AppKit

/// 菜单栏下拉面板
struct MenuBarView: View {
    @ObservedObject private var store = NoteStore.shared
    @ObservedObject private var manager = NoteWindowManager.shared

    private var sortedNotes: [Note] {
        store.notes.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("biubiu便签")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(store.notes.count) 条")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.top, 11)
            .padding(.bottom, 7)

            menuRow("新建便签", icon: "plus.circle.fill") {
                manager.createNote()
            }
            .keyboardShortcut("n", modifiers: [.command, .option])

            Divider().padding(.vertical, 5)

            if sortedNotes.isEmpty {
                Text("还没有便签，点上面新建一条")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(sortedNotes) { note in
                            noteRow(note)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .frame(maxHeight: 330)
            }

            Divider().padding(.vertical, 5)

            menuRow("显示全部便签", icon: "rectangle.on.rectangle") {
                manager.openAll()
            }
            menuRow("收起全部窗口", icon: "eye.slash") {
                manager.hideAll()
            }
            .keyboardShortcut("h", modifiers: [.command, .option])

            Divider().padding(.vertical, 5)

            menuRow("退出便签", icon: "power") {
                NSApp.terminate(nil)
            }
        }
        .frame(width: 292)
        .padding(.bottom, 8)
    }

    // MARK: - 行

    private func menuRow(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                    .frame(width: 16)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 12.5))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowButtonStyle())
    }

    private func noteRow(_ note: Note) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(note.color.swatch)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 1) {
                Text(note.displayTitle)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                HStack(spacing: 4) {
                    if let date = note.reminderDate {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 8))
                        Text(reminderText(date))
                    } else if note.kind == .checklist {
                        Text("已完成 \(note.doneCount)/\(note.items.count)")
                    } else {
                        Text(note.updatedAt, format: .relative(presentation: .named))
                    }
                }
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 4)

            if manager.isOpen(note.id) {
                Image(systemName: "square.on.square")
                    .font(.system(size: 9))
                    .foregroundStyle(.quaternary)
            }

            Button {
                manager.delete(note.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("删除")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(manager.isOpen(note.id) ? Color.black.opacity(0.055) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            manager.show(note.id)
        }
    }

    private func reminderText(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "今天 " + time }
        if calendar.isDateInTomorrow(date) { return "明天 " + time }
        return date.formatted(.dateTime.month().day()) + " " + time
    }
}

/// 菜单行悬停底色
private struct MenuRowButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(hovering ? Color.black.opacity(0.06) : Color.clear)
            )
            .padding(.horizontal, 6)
            .onHover { hovering = $0 }
    }
}
