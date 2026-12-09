import AppKit
import CoreText

// MARK: - 画布与基础

/// 统一版式：1080×1440（小红书 3:4 竖版），全部图共用同一套背景、边距、页脚
let scale: CGFloat = 1
let W: CGFloat = 1080
let H: CGFloat = 1440
let M: CGFloat = 84

func newContext() -> CGContext {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: Int(W * scale), height: Int(H * scale),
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

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

func alpha(_ c: CGColor, _ a: CGFloat) -> CGColor {
    c.copy(alpha: a) ?? c
}

// 深色背景上的文字层级
let inkWhite = color(1, 1, 1, 0.96)
let inkMono = color(1, 1, 1, 0.62)
let inkFaint = color(1, 1, 1, 0.38)

// 便签内部的墨色
let noteInk = color(0, 0, 0, 0.86)
let noteInkSoft = color(0, 0, 0, 0.46)
let noteInkFaint = color(0, 0, 0, 0.24)

// MARK: - 文字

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

@discardableResult
func textWidth(_ s: String, size: CGFloat, bold: Bool = false) -> CGFloat {
    let name = bold ? "PingFangSC-Semibold" : "PingFangSC-Regular"
    let font = CTFontCreateWithName(name as CFString, size, nil)
    let attrs: [CFString: Any] = [kCTFontAttributeName: font]
    guard let attr = CFAttributedStringCreate(nil, s as CFString, attrs as CFDictionary) else { return 0 }
    let line = CTLineCreateWithAttributedString(attr)
    return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
}

/// 右对齐文字
func textRight(_ ctx: CGContext, _ s: String, right: CGFloat, baseline: CGFloat, size: CGFloat,
               color: CGColor, bold: Bool = false) {
    text(ctx, s, x: right - textWidth(s, size: size, bold: bold), baseline: baseline,
         size: size, color: color, bold: bold)
}

/// 用 tint 把模板图标着色成单色
func symbol(_ ctx: CGContext, _ name: String, center: CGPoint, size: CGFloat, alpha a: CGFloat, tint: CGColor) {
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return }
    var rect = CGRect(x: 0, y: 0, width: size, height: size)
    guard let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }
    let box = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
    ctx.saveGState()
    ctx.setAlpha(a)
    ctx.clip(to: box, mask: cg)
    ctx.setFillColor(tint)
    ctx.fill(box)
    ctx.restoreGState()
}

// MARK: - 形状

func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ ctx: CGContext, _ path: CGPath, _ c: CGColor) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setFillColor(c)
    ctx.fillPath()
    ctx.restoreGState()
}

func stroke(_ ctx: CGContext, _ path: CGPath, _ c: CGColor, _ width: CGFloat) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(c)
    ctx.setLineWidth(width)
    ctx.strokePath()
    ctx.restoreGState()
}

// MARK: - 配色（与 App 内一致）

struct Theme {
    let fill: CGColor
    let header: CGColor
    let accent: CGColor
}

let yellow = Theme(fill: color(0.996, 0.960, 0.760), header: color(0.941, 0.907, 0.718),
                   accent: color(0.96, 0.76, 0.22))
let blue = Theme(fill: color(0.910, 0.950, 1.000), header: color(0.845, 0.905, 0.975),
                 accent: color(0.42, 0.66, 0.96))
let purple = Theme(fill: color(0.950, 0.920, 0.995), header: color(0.905, 0.865, 0.970),
                   accent: color(0.66, 0.54, 0.92))
let green = Theme(fill: color(0.918, 0.980, 0.900), header: color(0.850, 0.940, 0.830),
                  accent: color(0.42, 0.76, 0.47))

// MARK: - 统一背景

/// 深色底 + 主题色柔光 + 四角压暗，5 张图共用这一套
func background(_ ctx: CGContext, accent c: CGColor) {
    let base = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [color(0.086, 0.094, 0.122), color(0.030, 0.033, 0.045)] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(base, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 0), options: [])

    // 右上角主题色柔光
    let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [alpha(c, 0.30), alpha(c, 0.10), alpha(c, 0)] as CFArray,
                          locations: [0, 0.45, 1])!
    let gc = CGPoint(x: W * 0.86, y: H * 0.88)
    ctx.drawRadialGradient(glow, startCenter: gc, startRadius: 0, endCenter: gc, endRadius: 760, options: [])

    // 左下一点冷光，避免整张死板
    let cool = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [color(1, 1, 1, 0.07), color(1, 1, 1, 0)] as CFArray,
                          locations: [0, 1])!
    let cc = CGPoint(x: W * 0.10, y: H * 0.12)
    ctx.drawRadialGradient(cool, startCenter: cc, startRadius: 0, endCenter: cc, endRadius: 640, options: [])

    // 四角压暗
    let vig = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                         colors: [color(0, 0, 0, 0), color(0, 0, 0, 0.55)] as CFArray,
                         locations: [0.55, 1])!
    let vc = CGPoint(x: W / 2, y: H / 2)
    ctx.drawRadialGradient(vig, startCenter: vc, startRadius: 0, endCenter: vc, endRadius: 900, options: [])
}

/// 顶部品牌行
func brand(_ ctx: CGContext, accent c: CGColor) {
    let y = H - 110
    fill(ctx, CGPath(ellipseIn: CGRect(x: M, y: y - 3, width: 18, height: 18), transform: nil), c)
    text(ctx, "BiuBiu 便签", x: M + 32, baseline: y + 6, size: 26, color: color(1, 1, 1, 0.55))
}

/// 主标题 + 副标题，返回内容区可用顶部 y
func headline(_ ctx: CGContext, lines: [String], subtitle: String) -> CGFloat {
    var y = H - 268
    for line in lines {
        text(ctx, line, x: M, baseline: y, size: 78, color: inkWhite, bold: true)
        y -= 100
    }
    y -= 6
    text(ctx, subtitle, x: M, baseline: y, size: 30, color: inkMono)
    return y - 64
}

/// 底部标签 + 页码
func footer(_ ctx: CGContext, chips: [String], page: String) {
    var x = M
    let cy: CGFloat = 128
    for chip in chips {
        let w = textWidth(chip, size: 24) + 40
        let r = CGRect(x: x, y: cy - 19, width: w, height: 42)
        fill(ctx, rounded(r, 21), color(1, 1, 1, 0.07))
        stroke(ctx, rounded(r, 21), color(1, 1, 1, 0.14), 1)
        text(ctx, chip, x: x + 20, baseline: cy - 8, size: 24, color: color(1, 1, 1, 0.66))
        x += w + 12
    }
    textRight(ctx, page, right: W - M, baseline: cy - 8, size: 22, color: inkFaint)
}

// MARK: - 便签窗口

/// 画一个便签窗口，返回内容区顶部 y
@discardableResult
func noteWindow(_ ctx: CGContext, _ rect: CGRect, theme: Theme, radius: CGFloat = 24) -> CGFloat {
    // 主题色外发光
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 80, color: alpha(theme.accent, 0.42))
    ctx.addPath(rounded(rect, radius))
    ctx.setFillColor(theme.fill)
    ctx.fillPath()
    ctx.restoreGState()

    // 贴身投影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -36), blur: 56, color: color(0, 0, 0, 0.55))
    ctx.addPath(rounded(rect, radius))
    ctx.setFillColor(theme.fill)
    ctx.fillPath()
    ctx.restoreGState()

    let top = rect.maxY

    // 顶部工具栏
    ctx.saveGState()
    ctx.addPath(rounded(rect, radius))
    ctx.clip()
    ctx.setFillColor(theme.header)
    ctx.fill(CGRect(x: rect.minX, y: top - 56, width: rect.width, height: 56))
    ctx.restoreGState()

    // 红绿灯
    let lights: [(CGColor, CGFloat)] = [(color(1, 0.37, 0.34), rect.minX + 26),
                                        (color(0.996, 0.74, 0.18), rect.minX + 50),
                                        (color(0.16, 0.78, 0.25), rect.minX + 74)]
    for (c, x) in lights {
        fill(ctx, CGPath(ellipseIn: CGRect(x: x - 7, y: top - 35, width: 14, height: 14), transform: nil), c)
    }

    // 右侧工具栏图标：铃铛 / 清单 / 图钉 / 调色
    let icons = ["bell", "list.bullet", "pin", "paintpalette"]
    var ix = rect.maxX - 30
    for name in icons.reversed() {
        symbol(ctx, name, center: CGPoint(x: ix, y: top - 28), size: 19, alpha: 0.42, tint: color(0, 0, 0, 1))
        ix -= 34
    }

    return top - 56
}

func noteLine(_ ctx: CGContext, _ s: String, x: CGFloat, baseline: CGFloat, size: CGFloat,
              color c: CGColor, bold: Bool = false) {
    text(ctx, s, x: x, baseline: baseline, size: size, color: c, bold: bold)
}

/// 清单一行（圆圈 + 文字 + 可选铃铛）
func checkRow(_ ctx: CGContext, x: CGFloat, centerY: CGFloat, right: CGFloat,
              text label: String, done: Bool, bell: Bool, bellStrong: Bool = false) {
    let size: CGFloat = 36
    let dot: CGFloat = 27
    let circle = CGRect(x: x, y: centerY - dot / 2, width: dot, height: dot)
    if done {
        fill(ctx, CGPath(ellipseIn: circle, transform: nil), color(0.35, 0.35, 0.35, 0.55))
        symbol(ctx, "checkmark", center: CGPoint(x: circle.midX, y: circle.midY), size: 15,
               alpha: 0.95, tint: color(1, 1, 1, 1))
    } else {
        stroke(ctx, CGPath(ellipseIn: circle, transform: nil), noteInkFaint, 2)
    }

    let tx = x + dot + 22
    let baseline = centerY - size * 0.36
    noteLine(ctx, label, x: tx, baseline: baseline, size: size,
             color: done ? color(0, 0, 0, 0.34) : noteInk)
    if done {
        let w = textWidth(label, size: size)
        fill(ctx, CGPath(rect: CGRect(x: tx, y: centerY + 2, width: w, height: 2.5), transform: nil), color(0, 0, 0, 0.30))
    }

    if bell {
        symbol(ctx, "bell.fill", center: CGPoint(x: right, y: centerY), size: 21,
               alpha: bellStrong ? 0.72 : 0.22, tint: color(0, 0, 0, 1))
    }
}

// MARK: - 标注

/// 细引线 + 小标签：anchor 是要指的位置，labelPoint 是文字落点
func annotation(_ ctx: CGContext, _ label: String, anchor: CGPoint, labelPoint: CGPoint,
                alignRight: Bool = false) {
    let c = color(1, 1, 1, 0.5)
    fill(ctx, CGPath(ellipseIn: CGRect(x: anchor.x - 4, y: anchor.y - 4, width: 8, height: 8), transform: nil), c)

    ctx.saveGState()
    ctx.setStrokeColor(alpha(c, 0.40))
    ctx.setLineWidth(1.4)
    ctx.setLineDash(phase: 0, lengths: [5, 5])
    ctx.move(to: anchor)
    let midY = anchor.y + (labelPoint.y - anchor.y) * 0.55
    ctx.addLine(to: CGPoint(x: labelPoint.x, y: midY))
    ctx.addLine(to: labelPoint)
    ctx.strokePath()
    ctx.restoreGState()

    let w = textWidth(label, size: 26)
    let x = alignRight ? labelPoint.x - w : labelPoint.x
    text(ctx, label, x: x, baseline: labelPoint.y - 8, size: 26, color: color(1, 1, 1, 0.58))
}

/// 卡片下方的一行说明（比引线标注稳，不会出界）
func caption(_ ctx: CGContext, _ s: String, y: CGFloat) {
    fill(ctx, CGPath(ellipseIn: CGRect(x: M, y: y + 6, width: 12, height: 12), transform: nil),
         color(1, 1, 1, 0.45))
    text(ctx, s, x: M + 26, baseline: y, size: 28, color: inkMono)
}

// MARK: - 图 0：封面

func makeCover() {
    let ctx = newContext()
    background(ctx, accent: yellow.accent)
    brand(ctx, accent: yellow.accent)

    text(ctx, "贴在屏幕边的", x: M, baseline: H - 300, size: 96, color: inkWhite, bold: true)
    text(ctx, "隐身便签", x: M, baseline: H - 412, size: 96, color: yellow.accent, bold: true)
    text(ctx, "鼠标碰一下就滑出来，走开立刻收回去", x: M, baseline: H - 486, size: 30, color: inkMono)

    // 便签卡片稍微倾斜
    ctx.saveGState()
    let angle: CGFloat = -4 * .pi / 180
    ctx.translateBy(x: W / 2, y: 590)
    ctx.rotate(by: angle)
    ctx.translateBy(x: -W / 2, y: -590)
    let card = CGRect(x: 148, y: 330, width: 784, height: 520)
    let top = noteWindow(ctx, card, theme: yellow, radius: 28)
    noteLine(ctx, "这周的待办", x: card.minX + 56, baseline: top - 88, size: 46, color: noteInk, bold: true)
    let lines = ["· 把稿子改完发给编辑", "· 周四下午 3 点开会", "· 顺路取快递", "· 买两枝洋桔梗"]
    var y = top - 170
    for l in lines {
        noteLine(ctx, l, x: card.minX + 56, baseline: y, size: 34, color: noteInkSoft)
        y -= 72
    }
    ctx.restoreGState()

    // 底部说明条
    let bar = CGRect(x: M, y: 148, width: W - M * 2, height: 92)
    fill(ctx, rounded(bar, 24), color(1, 1, 1, 0.06))
    stroke(ctx, rounded(bar, 24), color(1, 1, 1, 0.12), 1)
    text(ctx, "macOS 14+　·　菜单栏常驻　·　免费开源", x: bar.minX + 30, baseline: bar.minY + 50,
         size: 26, color: color(1, 1, 1, 0.66))
    textRight(ctx, "MIT", right: bar.maxX - 30, baseline: bar.minY + 50, size: 26, color: color(1, 1, 1, 0.38))

    save(ctx, "docs/images/00-cover.png")
}

// MARK: - 图 1：文字便签

func makeTextNote() {
    let ctx = newContext()
    background(ctx, accent: yellow.accent)
    brand(ctx, accent: yellow.accent)
    let contentTop = headline(ctx, lines: ["每条便签", "都是一个独立窗口"],
                              subtitle: "拖到哪儿就待在哪儿，位置和大小下次还在原处")

    let card = CGRect(x: M, y: contentTop - 620, width: W - M * 2, height: 620)
    let top = noteWindow(ctx, card, theme: yellow)

    noteLine(ctx, "周末", x: card.minX + 56, baseline: top - 86, size: 50, color: noteInk, bold: true)

    let lines = ["· 去花市买两枝洋桔梗", "· 把相册里的照片导出来",
                 "· 晚上煮一锅番茄牛腩", "· 看《漫长的季节》最后两集"]
    var y = top - 180
    for l in lines {
        noteLine(ctx, l, x: card.minX + 56, baseline: y, size: 34, color: noteInk)
        y -= 74
    }

    let dotY = card.minY + 52
    fill(ctx, CGPath(ellipseIn: CGRect(x: card.minX + 56, y: dotY - 5, width: 10, height: 10), transform: nil),
         color(0.2, 0.55, 0.25, 0.55))
    noteLine(ctx, "已自动保存", x: card.minX + 76, baseline: dotY - 14, size: 25, color: noteInkFaint)
    textRight(ctx, "128 字", right: card.maxX - 56, baseline: dotY - 14, size: 25, color: noteInkFaint)

    caption(ctx, "拖空白处移动 · 拖边缘缩放 · 右上角换色和置顶", y: card.minY - 52)

    footer(ctx, chips: ["多窗口", "自动记忆位置", "六种配色"], page: "01 / 04")
    save(ctx, "docs/images/01-text-note.png")
}

// MARK: - 图 2：任务清单

func makeChecklist() {
    let ctx = newContext()
    background(ctx, accent: blue.accent)
    brand(ctx, accent: blue.accent)
    let contentTop = headline(ctx, lines: ["一行一条任务", "打勾就划掉"],
                              subtitle: "回车接着加，鼠标移过去点 ✕ 就删")

    let card = CGRect(x: M, y: contentTop - 620, width: W - M * 2, height: 620)
    let top = noteWindow(ctx, card, theme: blue)

    let rows: [(String, Bool, Bool, Bool)] = [
        ("整理项目文档", true, false, false),
        ("给客户回邮件", false, true, true),
        ("买咖啡豆", false, false, false),
        ("预约体检", false, true, true),
        ("订周四的会议室", false, false, false),
    ]
    var cy = top - 92
    for (label, done, bell, strong) in rows {
        checkRow(ctx, x: card.minX + 56, centerY: cy, right: card.maxX - 62,
                 text: label, done: done, bell: bell, bellStrong: strong)
        cy -= 86
    }

    noteLine(ctx, "已完成 1/5", x: card.minX + 56, baseline: card.minY + 40, size: 25, color: noteInkFaint)
    textRight(ctx, "每个铃铛都是这一条自己的", right: card.maxX - 56, baseline: card.minY + 40,
              size: 25, color: noteInkFaint)

    caption(ctx, "勾掉的自动加删除线 · 每行的铃铛只管这一条", y: card.minY - 52)

    footer(ctx, chips: ["清单模式", "逐条提醒", "勾选划线"], page: "02 / 04")
    save(ctx, "docs/images/02-checklist.png")
}

// MARK: - 图 3：提醒

func makeReminder() {
    let ctx = newContext()
    background(ctx, accent: purple.accent)
    brand(ctx, accent: purple.accent)
    let contentTop = headline(ctx, lines: ["整条能提醒", "每条任务也能"],
                              subtitle: "两边互不覆盖，各按各的时间到点提示")

    let card = CGRect(x: M, y: contentTop - 560, width: 680, height: 560)
    let top = noteWindow(ctx, card, theme: purple)

    noteLine(ctx, "今晚 18:00 前", x: card.minX + 56, baseline: top - 84, size: 44, color: noteInk, bold: true)
    let rows = ["· 把设计稿发给阿May", "· 交周报", "· 顺路买牛奶"]
    var y = top - 168
    for l in rows {
        noteLine(ctx, l, x: card.minX + 56, baseline: y, size: 34, color: noteInkSoft)
        y -= 70
    }
    noteLine(ctx, "整条便签：今天 18:00", x: card.minX + 56, baseline: card.minY + 40, size: 25, color: noteInkFaint)

    // 提醒弹窗
    let popup = CGRect(x: 540, y: 302, width: 500, height: 386)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -24), blur: 60, color: color(0, 0, 0, 0.55))
    ctx.addPath(rounded(popup, 26))
    ctx.setFillColor(color(1, 1, 1, 0.97))
    ctx.fillPath()
    ctx.restoreGState()

    text(ctx, "提醒我", x: popup.minX + 34, baseline: popup.maxY - 44, size: 30, color: noteInk, bold: true)
    let options = ["15 分钟后", "30 分钟后", "1 小时后", "今天 18:00"]
    var oy = popup.maxY - 108
    for (i, o) in options.enumerated() {
        let selected = i == 3
        if selected {
            fill(ctx, rounded(CGRect(x: popup.minX + 18, y: oy - 22, width: popup.width - 36, height: 46), 12),
                 color(0.66, 0.54, 0.92, 0.16))
        }
        symbol(ctx, "clock", center: CGPoint(x: popup.minX + 46, y: oy), size: 20,
               alpha: 0.5, tint: color(0, 0, 0, 1))
        text(ctx, o, x: popup.minX + 76, baseline: oy - 10, size: 30,
             color: selected ? noteInk : noteInkSoft)
        if selected {
            symbol(ctx, "checkmark", center: CGPoint(x: popup.maxX - 46, y: oy), size: 20,
                   alpha: 0.8, tint: color(0.45, 0.33, 0.85, 1))
        }
        oy -= 62
    }

    caption(ctx, "整条一个铃铛 · 每条任务各一个", y: card.minY - 52)

    footer(ctx, chips: ["两层提醒", "自定义时间", "系统通知"], page: "03 / 04")
    save(ctx, "docs/images/03-reminder.png")
}

// MARK: - 图 4：贴边收起

func makeDocked() {
    let ctx = newContext()
    background(ctx, accent: green.accent)
    brand(ctx, accent: green.accent)
    let contentTop = headline(ctx, lines: ["贴到边上", "就自己收起来"],
                              subtitle: "只留一条 12pt 的圆角边，鼠标碰一下整块滑出来")

    // 屏幕边缘（右侧为屏幕外）
    let edgeX: CGFloat = 620
    let screenTop = contentTop - 10
    let screenBottom: CGFloat = 300
    let screen = CGRect(x: 0, y: screenBottom, width: edgeX, height: screenTop - screenBottom)
    fill(ctx, rounded(screen, 28), color(1, 1, 1, 0.045))
    stroke(ctx, rounded(screen, 28), color(1, 1, 1, 0.12), 1)

    // 屏幕外区域
    let off = CGRect(x: edgeX + 6, y: screenBottom, width: W - edgeX - 6, height: screen.height)
    fill(ctx, rounded(off, 28), color(0, 0, 0, 0.35))
    text(ctx, "屏幕外", x: off.minX + 26, baseline: screenBottom + 40, size: 24, color: color(1, 1, 1, 0.26))
    text(ctx, "桌面", x: 38, baseline: screenBottom + 40, size: 24, color: color(1, 1, 1, 0.26))

    // 便签：12pt 在屏幕内，其余在屏幕外
    let visW: CGFloat = 12
    let noteRect = CGRect(x: edgeX - visW, y: screenBottom + 80, width: 620, height: 470)

    // 屏外的主体：半透明画出整块便签（只露出边缘那一截），再加虚线轮廓
    ctx.saveGState()
    ctx.clip(to: CGRect(x: edgeX, y: 0, width: W - edgeX, height: H))
    ctx.setAlpha(0.18)
    let offTop = noteWindow(ctx, noteRect, theme: green)
    noteLine(ctx, "周末", x: noteRect.minX + 56, baseline: offTop - 86, size: 50, color: noteInk, bold: true)
    var offY = offTop - 180
    for l in ["· 去花市买两枝洋桔梗", "· 把相册里的照片导出来", "· 晚上煮一锅番茄牛腩"] {
        noteLine(ctx, l, x: noteRect.minX + 56, baseline: offY, size: 34, color: noteInk)
        offY -= 74
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setStrokeColor(alpha(green.fill, 0.55))
    ctx.setLineWidth(2)
    ctx.setLineDash(phase: 0, lengths: [10, 8])
    ctx.addPath(rounded(noteRect, 24))
    ctx.strokePath()
    ctx.restoreGState()

    // 露出的那一条
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 40, color: alpha(green.accent, 0.35))
    ctx.addPath(rounded(CGRect(x: edgeX - visW, y: noteRect.minY, width: visW + 3, height: noteRect.height), 7))
    ctx.setFillColor(green.fill)
    ctx.fillPath()
    ctx.restoreGState()

    // 放大镜：把 12pt 那条放大展示
    let zoom = CGRect(x: 84, y: 470, width: 396, height: 296)
    fill(ctx, rounded(zoom, 24), color(1, 1, 1, 0.06))
    stroke(ctx, rounded(zoom, 24), color(1, 1, 1, 0.14), 1)
    let zBar = CGRect(x: zoom.minX + 58, y: zoom.minY + 62, width: 46, height: 180)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: alpha(green.accent, 0.5))
    ctx.addPath(rounded(zBar, 16))
    ctx.setFillColor(green.fill)
    ctx.fillPath()
    ctx.restoreGState()
    text(ctx, "12pt", x: zBar.maxX + 26, baseline: zBar.midY + 26, size: 44, color: inkWhite, bold: true)
    text(ctx, "就是窗口圆角那一圈", x: zBar.maxX + 26, baseline: zBar.midY - 14, size: 24, color: inkMono)
    text(ctx, "放大后", x: zoom.minX + 58, baseline: zoom.minY + 34, size: 22, color: inkFaint)

    caption(ctx, "窗口尺寸不变，只是横向移出屏幕", y: 246)

    footer(ctx, chips: ["所有桌面可见", "不挡视线", "即碰即出"], page: "04 / 04")
    save(ctx, "docs/images/04-dock.png")
}

// MARK: - 生成

makeCover()
makeTextNote()
makeChecklist()
makeReminder()
makeDocked()
