import AppKit
import CoreText

let scale: CGFloat = 2

func newContext(_ w: CGFloat, _ h: CGFloat) -> CGContext {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: Int(w * scale), height: Int(h * scale),
                        bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: scale, y: scale)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    return ctx
}

func save(_ ctx: CGContext, _ path: String) {
    guard let img = ctx.makeImage() else { print("图像生成失败"); return }
    let url = URL(fileURLWithPath: path) as CFURL
    guard let dest = CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
    print("wrote \(path)")
}

func text(_ ctx: CGContext, _ s: String, x: CGFloat, baseline: CGFloat, size: CGFloat,
          color: CGColor, bold: Bool = false) {
    let name = bold ? "PingFangSC-Semibold" : "PingFangSC-Regular"
    let font = CTFontCreateWithName(name as CFString, size, nil)
    let attrs: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: color,
    ]
    guard let attr = CFAttributedStringCreate(nil, s as CFString, attrs as CFDictionary) else { return }
    let line = CTLineCreateWithAttributedString(attr)
    ctx.saveGState()
    ctx.textPosition = CGPoint(x: x, y: baseline)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

func textWidth(_ s: String, size: CGFloat) -> CGFloat {
    let font = CTFontCreateWithName("PingFangSC-Regular" as CFString, size, nil)
    let attrs: [CFString: Any] = [kCTFontAttributeName: font]
    guard let attr = CFAttributedStringCreate(nil, s as CFString, attrs as CFDictionary) else { return 0 }
    let line = CTLineCreateWithAttributedString(attr)
    return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
}

func symbol(_ ctx: CGContext, _ name: String, center: CGPoint, size: CGFloat, alpha: CGFloat) {
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return }
    var rect = CGRect(x: 0, y: 0, width: size, height: size)
    guard let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }
    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.draw(cg, in: CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size))
    ctx.restoreGState()
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ ctx: CGContext, _ path: CGPath, _ color: CGColor) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath()
    ctx.restoreGState()
}

func stroke(_ ctx: CGContext, _ path: CGPath, _ color: CGColor, _ width: CGFloat) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(color)
    ctx.setLineWidth(width)
    ctx.strokePath()
    ctx.restoreGState()
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

// 便签配色（与 App 内一致）
let paperFill = color(0.996, 0.960, 0.760)
let paperHeader = color(0.941, 0.907, 0.718)
let ink = color(0, 0, 0, 0.86)
let inkSoft = color(0, 0, 0, 0.42)
let inkFaint = color(0, 0, 0, 0.26)

/// 画一个便签窗口外壳，返回内容区顶部 y
func noteWindow(_ ctx: CGContext, _ origin: CGPoint, _ size: CGSize) -> CGFloat {
    let frame = CGRect(origin: origin, size: size)
    let path = rounded(frame, 12)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: color(0, 0, 0, 0.20))
    ctx.addPath(path)
    ctx.setFillColor(paperFill)
    ctx.fillPath()
    ctx.restoreGState()

    let top = frame.maxY
    // 顶部工具栏
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.setFillColor(paperHeader)
    ctx.fill(CGRect(x: frame.minX, y: top - 28, width: frame.width, height: 28))
    ctx.restoreGState()

    // 红绿灯
    let lights: [(CGColor, CGFloat)] = [(color(1, 0.37, 0.34), frame.minX + 16), (color(0.996, 0.74, 0.18), frame.minX + 34), (color(0.16, 0.78, 0.25), frame.minX + 52)]
    for (c, x) in lights {
        fill(ctx, CGPath(ellipseIn: CGRect(x: x - 5.5, y: top - 19.5, width: 11, height: 11), transform: nil), c)
    }
    return top - 28
}

// MARK: - 图 1：文字便签

func makeTextNote() {
    let w: CGFloat = 960, h: CGFloat = 600
    let ctx = newContext(w, h)
    // 桌面背景
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [color(0.93, 0.92, 0.90), color(0.85, 0.84, 0.82)] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])

    let size = CGSize(width: 560, height: 470)
    let origin = CGPoint(x: (w - size.width) / 2, y: (h - size.height) / 2)
    let contentTop = noteWindow(ctx, origin, size)
    let left = origin.x + 14

    // 顶部图标
    let iconY = contentTop + 14
    var iconX = origin.x + size.width - 18
    for name in ["paintpalette", "pin", "checklist", "bell.fill"] {
        let a: CGFloat = name == "bell.fill" ? 0.62 : 0.32
        symbol(ctx, name, center: CGPoint(x: iconX, y: iconY), size: 12, alpha: a)
        iconX -= 18
    }

    // 正文
    let lines = [
        "周五前把发布说明写完",
        "",
        "· 交稿前再过一遍错别字",
        "· 铃铛可以设整条便签的提醒",
        "· 换成清单后，每条任务也有自己的铃铛",
        "· 贴到屏幕边缘会自动侧移出去，只留一条圆角边",
        "· 收起后在所有桌面都能看到那条圆角边",
    ]
    var y = contentTop - 26
    for line in lines {
        if !line.isEmpty {
            text(ctx, line, x: left, baseline: y, size: 14, color: ink)
        }
        y -= 25
    }

    // 底部状态
    text(ctx, "86 字", x: left, baseline: origin.y + 18, size: 9.5, color: inkFaint)
    symbol(ctx, "bell.fill", center: CGPoint(x: origin.x + size.width - 78, y: origin.y + 15), size: 8, alpha: 0.45)
    text(ctx, "12月8日 18:00", x: origin.x + size.width - 70, baseline: origin.y + 18, size: 9.5, color: inkSoft)

    save(ctx, "docs/images/01-text-note.png")
}

// MARK: - 图 2：清单

func makeChecklist() {
    let w: CGFloat = 960, h: CGFloat = 600
    let ctx = newContext(w, h)
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [color(0.93, 0.92, 0.90), color(0.85, 0.84, 0.82)] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])

    let size = CGSize(width: 560, height: 470)
    let origin = CGPoint(x: (w - size.width) / 2, y: (h - size.height) / 2)
    let contentTop = noteWindow(ctx, origin, size)
    let left = origin.x + 14

    let iconY = contentTop + 14
    var iconX = origin.x + size.width - 18
    for name in ["paintpalette", "pin", "text.alignleft", "bell"] {
        symbol(ctx, name, center: CGPoint(x: iconX, y: iconY), size: 12, alpha: 0.32)
        iconX -= 18
    }

    struct Row {
        let title: String
        let done: Bool
        let bell: String?
    }
    let rows = [
        Row(title: "整理项目文档", done: true, bell: nil),
        Row(title: "给客户回邮件", done: false, bell: "15:00"),
        Row(title: "买咖啡豆", done: false, bell: nil),
        Row(title: "预约体检", done: false, bell: "明天 09:30"),
    ]

    var y = contentTop - 26
    for row in rows {
        let rowCenter = y + 4
        // 勾选框
        if row.done {
            symbol(ctx, "checkmark.circle.fill", center: CGPoint(x: left + 7, y: rowCenter), size: 14, alpha: 0.5)
        } else {
            symbol(ctx, "circle", center: CGPoint(x: left + 7, y: rowCenter), size: 14, alpha: 0.28)
        }
        // 文字
        let textColor = row.done ? color(0, 0, 0, 0.38) : color(0, 0, 0, 0.85)
        text(ctx, row.title, x: left + 24, baseline: y, size: 13.5, color: textColor)
        if row.done {
            // 删除线（按真实文字宽度）
            let width = textWidth(row.title, size: 13.5)
            ctx.saveGState()
            ctx.setStrokeColor(color(0, 0, 0, 0.38))
            ctx.setLineWidth(1.1)
            ctx.move(to: CGPoint(x: left + 24, y: y + 5))
            ctx.addLine(to: CGPoint(x: left + 24 + width, y: y + 5))
            ctx.strokePath()
            ctx.restoreGState()
        }
        // 这条自己的提醒（最右侧常显）
        let bellSet = row.bell != nil
        symbol(ctx, bellSet ? "bell.fill" : "bell",
               center: CGPoint(x: origin.x + size.width - 34, y: rowCenter),
               size: 10, alpha: bellSet ? 0.62 : 0.25)
        // 删除按钮（悬停才出现，这里画淡的表示位置）
        symbol(ctx, "xmark", center: CGPoint(x: origin.x + size.width - 16, y: rowCenter), size: 9, alpha: 0.0)
        y -= 30
    }

    text(ctx, "已完成 1/4", x: left, baseline: origin.y + 18, size: 9.5, color: inkFaint)
    text(ctx, "每条右侧的铃铛 = 这一条自己的提醒", x: origin.x + size.width - 240,
         baseline: origin.y + 18, size: 9.5, color: inkFaint)

    save(ctx, "docs/images/02-checklist.png")
}

// MARK: - 图 3：提醒弹窗

func makeReminder() {
    let w: CGFloat = 600, h: CGFloat = 440
    let ctx = newContext(w, h)
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [color(0.93, 0.92, 0.90), color(0.86, 0.85, 0.83)] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])

    let cardW: CGFloat = 300, cardH: CGFloat = 268
    let card = CGRect(x: (w - cardW) / 2, y: (h - cardH) / 2, width: cardW, height: cardH)
    let cardPath = rounded(card, 10)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 20, color: color(0, 0, 0, 0.18))
    ctx.addPath(cardPath)
    ctx.setFillColor(color(1, 1, 1))
    ctx.fillPath()
    ctx.restoreGState()

    let pad: CGFloat = 14
    var y = card.maxY - 30
    text(ctx, "提醒我", x: card.minX + pad, baseline: y, size: 11, color: color(0, 0, 0, 0.55), bold: true)
    y -= 26

    // 三个预设按钮
    let presets = ["15 分钟", "30 分钟", "1 小时"]
    var x = card.minX + pad
    for p in presets {
        let bw: CGFloat = 84, bh: CGFloat = 26
        let r = CGRect(x: x, y: y - 6, width: bw, height: bh)
        fill(ctx, rounded(r, 6), color(0, 0, 0, 0.06))
        text(ctx, p, x: r.minX + 10, baseline: r.minY + 9, size: 11.5, color: color(0, 0, 0, 0.85))
        x += bw + 8
    }
    y -= 44

    // 分隔线
    ctx.setFillColor(color(0, 0, 0, 0.10))
    ctx.fill(CGRect(x: card.minX + pad, y: y, width: card.width - pad * 2, height: 1))
    y -= 26

    // 自定义分钟
    let field = CGRect(x: card.minX + pad, y: y - 8, width: 56, height: 24)
    fill(ctx, rounded(field, 5), color(0, 0, 0, 0.04))
    stroke(ctx, rounded(field, 5), color(0, 0, 0, 0.15), 1)
    text(ctx, "45", x: field.minX + 10, baseline: field.minY + 7, size: 12, color: color(0, 0, 0, 0.7))
    text(ctx, "分钟后提醒", x: field.maxX + 8, baseline: y - 1, size: 11.5, color: color(0, 0, 0, 0.5))
    let setBtn = CGRect(x: card.maxX - pad - 44, y: y - 8, width: 44, height: 24)
    fill(ctx, rounded(setBtn, 5), color(0.2, 0.45, 0.9, 0.9))
    text(ctx, "设定", x: setBtn.minX + 9, baseline: setBtn.minY + 7, size: 11.5, color: color(1, 1, 1))
    y -= 42

    ctx.setFillColor(color(0, 0, 0, 0.10))
    ctx.fill(CGRect(x: card.minX + pad, y: y, width: card.width - pad * 2, height: 1))
    y -= 26

    // 日期
    let dateBox = CGRect(x: card.minX + pad, y: y - 8, width: 150, height: 24)
    fill(ctx, rounded(dateBox, 5), color(0, 0, 0, 0.04))
    stroke(ctx, rounded(dateBox, 5), color(0, 0, 0, 0.15), 1)
    text(ctx, "2026/12/8 18:00", x: dateBox.minX + 8, baseline: dateBox.minY + 7, size: 11, color: color(0, 0, 0, 0.7))
    let setBtn2 = CGRect(x: card.maxX - pad - 44, y: y - 8, width: 44, height: 24)
    fill(ctx, rounded(setBtn2, 5), color(0, 0, 0, 0.06))
    text(ctx, "设定", x: setBtn2.minX + 9, baseline: setBtn2.minY + 7, size: 11.5, color: color(0, 0, 0, 0.85))
    y -= 42

    ctx.setFillColor(color(0, 0, 0, 0.10))
    ctx.fill(CGRect(x: card.minX + pad, y: y, width: card.width - pad * 2, height: 1))
    y -= 24

    symbol(ctx, "trash", center: CGPoint(x: card.minX + pad + 5, y: y + 4), size: 9, alpha: 0.8)
    text(ctx, "清除提醒（今天 18:00）", x: card.minX + pad + 16, baseline: y, size: 11.5,
         color: color(0.86, 0.24, 0.22, 0.9))

    save(ctx, "docs/images/03-reminder.png")
}

// MARK: - 图 4：边缘收起（只留圆角边）

func makeDocked() {
    let w: CGFloat = 960, h: CGFloat = 460
    let ctx = newContext(w, h)
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [color(0.93, 0.92, 0.90), color(0.85, 0.84, 0.82)] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])

    let edgeX: CGFloat = 780
    // 屏幕外区域
    let off = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                         colors: [color(0.55, 0.54, 0.52), color(0.42, 0.41, 0.40)] as CFArray,
                         locations: [0, 1])!
    ctx.saveGState()
    ctx.clip(to: CGRect(x: edgeX, y: 0, width: w - edgeX, height: h))
    ctx.drawLinearGradient(off, start: CGPoint(x: edgeX, y: h), end: CGPoint(x: edgeX, y: 0), options: [])
    ctx.restoreGState()

    // 屏幕边缘
    ctx.setFillColor(color(0, 0, 0, 0.35))
    ctx.fill(CGRect(x: edgeX - 1, y: 0, width: 2, height: h))
    text(ctx, "屏幕边缘", x: edgeX + 20, baseline: h - 34, size: 11, color: color(1, 1, 1, 0.85))
    text(ctx, "屏幕外", x: edgeX + 20, baseline: h - 56, size: 11, color: color(1, 1, 1, 0.6))

    // 展开时的位置（虚线框）
    let ghost = CGRect(x: 300, y: 130, width: 320, height: 210)
    ctx.saveGState()
    ctx.setStrokeColor(color(0, 0, 0, 0.26))
    ctx.setLineWidth(1.2)
    ctx.setLineDash(phase: 0, lengths: [7, 6])
    ctx.addPath(rounded(ghost, 10))
    ctx.strokePath()
    ctx.restoreGState()
    text(ctx, "展开：整块便签", x: ghost.minX + 18, baseline: ghost.maxY - 30, size: 12,
         color: color(0, 0, 0, 0.42))
    text(ctx, "贴边 + 鼠标离开 1.8 秒", x: ghost.minX + 18, baseline: ghost.minY + 26, size: 11.5,
         color: color(0, 0, 0, 0.3))

    // 收起后只在边缘留 12pt（窗口尺寸不变，主体被横向推到屏幕外）
    let tab = CGRect(x: edgeX - tabW_, y: 150, width: tabW_, height: 170)
    ctx.saveGState()
    ctx.setAlpha(0.45)
    ctx.addPath(rounded(CGRect(x: edgeX, y: tab.minY, width: 110, height: tab.height), 8))
    ctx.setFillColor(paperFill)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: -4, height: -2), blur: 10, color: color(0, 0, 0, 0.26))
    ctx.addPath(rounded(tab, 5))
    ctx.setFillColor(paperFill)
    ctx.fillPath()
    ctx.restoreGState()
    symbol(ctx, "chevron.left", center: CGPoint(x: tab.midX, y: tab.midY), size: 9, alpha: 0.5)

    text(ctx, "收起：只露 12pt", x: ghost.maxX + 26, baseline: tab.maxY + 16, size: 12,
         color: color(0, 0, 0, 0.45))
    text(ctx, "主体在屏幕外·尺寸不变", x: edgeX + 16, baseline: tab.maxY + 14, size: 10.5,
         color: color(1, 1, 1, 0.85))

    // 说明
    text(ctx, "贴到屏幕左/右边缘、鼠标离开 1.8 秒后，整块便签侧移出屏幕，只留一条 12pt 的圆角边；", x: 52, baseline: 74, size: 12.5, color: color(0, 0, 0, 0.55))
    text(ctx, "圆角边在任何桌面都可见，鼠标碰到它整块滑出来；这样滑出来的便签，鼠标一离开就立刻收回。", x: 52, baseline: 48, size: 12.5, color: color(0, 0, 0, 0.55))

    save(ctx, "docs/images/04-dock.png")
}

let tabW_: CGFloat = 12

makeTextNote()
makeChecklist()
makeReminder()
makeDocked()
