import Foundation
import AppKit
import SwiftUI

// MARK: - 颜色主题

enum NoteColor: String, Codable, CaseIterable, Identifiable {
    case yellow, pink, blue, green, purple, graphite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .yellow: return "奶油黄"
        case .pink: return "樱花粉"
        case .blue: return "晴空蓝"
        case .green: return "薄荷绿"
        case .purple: return "薰衣草"
        case .graphite: return "石墨灰"
        }
    }

    /// 便签底色
    private var backgroundRGB: (Double, Double, Double) {
        switch self {
        case .yellow: return (0.996, 0.960, 0.760)
        case .pink: return (1.000, 0.910, 0.918)
        case .blue: return (0.910, 0.950, 1.000)
        case .green: return (0.918, 0.980, 0.900)
        case .purple: return (0.950, 0.920, 0.995)
        case .graphite: return (0.945, 0.945, 0.950)
        }
    }

    /// 顶部工具栏颜色（比底色深一点）
    private var headerRGB: (Double, Double, Double) {
        let (r, g, b) = backgroundRGB
        return (r * 0.945, g * 0.945, b * 0.945)
    }

    /// 代表色（小圆点 / 调色盘）
    private var accentRGB: (Double, Double, Double) {
        switch self {
        case .yellow: return (0.949, 0.812, 0.290)
        case .pink: return (0.949, 0.639, 0.702)
        case .blue: return (0.478, 0.702, 0.965)
        case .green: return (0.522, 0.816, 0.553)
        case .purple: return (0.702, 0.612, 0.929)
        case .graphite: return (0.612, 0.627, 0.651)
        }
    }

    var background: Color {
        let (r, g, b) = backgroundRGB
        return Color(red: r, green: g, blue: b)
    }

    var header: Color {
        let (r, g, b) = headerRGB
        return Color(red: r, green: g, blue: b)
    }

    var swatch: Color {
        let (r, g, b) = accentRGB
        return Color(red: r, green: g, blue: b)
    }

    var nsBackground: NSColor {
        let (r, g, b) = backgroundRGB
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// 菜单里那个小圆点用的颜色（和界面上的色点一致）
    var nsSwatch: NSColor {
        let (r, g, b) = accentRGB
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }
}

// MARK: - 便签形态

enum NoteKind: String, Codable {
    /// 普通文字便签
    case text
    /// 任务清单
    case checklist
}

// MARK: - 清单条目

struct ChecklistItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var text: String = ""
    var isDone: Bool = false
    /// 这一条自己的提醒时间（nil 表示这条没有提醒）
    var reminderDate: Date?

    init() {}

    // 新字段容错解码，保证老的 notes.json（条目里没有 reminderDate）还能读
    private enum CodingKeys: String, CodingKey {
        case id, text, isDone, reminderDate
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        isDone = try container.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
        reminderDate = try container.decodeIfPresent(Date.self, forKey: .reminderDate)
    }
}

// MARK: - 便签数据

struct Note: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var text: String = ""
    var color: NoteColor = .yellow
    /// 是否置顶（浮在所有窗口之上）。默认不置顶，跟普通窗口一样
    var isPinned: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    /// 文字便签 / 任务清单
    var kind: NoteKind = .text
    /// 清单模式下的任务条目
    var items: [ChecklistItem] = []
    /// 提醒时间（nil 表示没有提醒）
    var reminderDate: Date?

    init() {}

    /// 第一行有内容的文字，用于窗口/菜单里的标题
    var titleLine: String {
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                return String(trimmed)
            }
        }
        return ""
    }

    var displayTitle: String {
        switch kind {
        case .text:
            let t = titleLine
            return t.isEmpty ? "空白便签" : t
        case .checklist:
            if let first = items.first(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
                return first.text.trimmingCharacters(in: .whitespaces)
            }
            return "任务清单"
        }
    }

    var hasContent: Bool {
        switch kind {
        case .checklist:
            return items.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        case .text:
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var doneCount: Int {
        var count = 0
        for item in items where item.isDone {
            count += 1
        }
        return count
    }

    // 新增字段全部容错解码，保证老的 notes.json 还能读
    private enum CodingKeys: String, CodingKey {
        case id, text, color, isPinned, createdAt, updatedAt, kind, items, reminderDate
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        color = try container.decodeIfPresent(NoteColor.self, forKey: .color) ?? .yellow
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        kind = try container.decodeIfPresent(NoteKind.self, forKey: .kind) ?? .text
        items = try container.decodeIfPresent([ChecklistItem].self, forKey: .items) ?? []
        reminderDate = try container.decodeIfPresent(Date.self, forKey: .reminderDate)
    }
}

// MARK: - 窗口位置

struct NoteFrame: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(rect: NSRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    var rect: NSRect {
        NSRect(x: x, y: y, width: width, height: height)
    }

    static let standard = NoteFrame(x: 0, y: 0, width: 300, height: 320)
}
