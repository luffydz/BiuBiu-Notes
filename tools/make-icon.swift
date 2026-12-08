import Foundation
import CoreGraphics
import ImageIO

let S: CGFloat = 1024
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

let card = CGRect(x: 72, y: 72, width: 880, height: 880)
let cardPath = CGPath(roundedRect: card, cornerWidth: 200, cornerHeight: 200, transform: nil)

// 投影
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34,
              color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.16))
ctx.addPath(cardPath)
ctx.setFillColor(CGColor(red: 1.0, green: 0.965, blue: 0.85, alpha: 1))
ctx.fillPath()
ctx.restoreGState()

// 便签本体（黄色渐变）
ctx.saveGState()
ctx.addPath(cardPath)
ctx.clip()
let gradient = CGGradient(colorsSpace: cs, colors: [
    CGColor(red: 1.00, green: 0.975, blue: 0.870, alpha: 1),
    CGColor(red: 1.00, green: 0.850, blue: 0.520, alpha: 1)
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient,
                       start: CGPoint(x: 0, y: card.maxY),
                       end: CGPoint(x: 0, y: card.minY),
                       options: [])

// 顶部工具栏条 + 分隔线
let headerH: CGFloat = 168
ctx.setFillColor(CGColor(red: 0.955, green: 0.862, blue: 0.640, alpha: 1))
ctx.fill(CGRect(x: card.minX, y: card.maxY - headerH, width: card.width, height: headerH))
ctx.setFillColor(CGColor(red: 0.860, green: 0.760, blue: 0.520, alpha: 0.85))
ctx.fill(CGRect(x: card.minX, y: card.maxY - headerH - 3, width: card.width, height: 3))
ctx.restoreGState()

// 第一行：勾选框 + 一行文字（呼应清单形态）
let ink = { (a: CGFloat) in CGColor(red: 0.40, green: 0.35, blue: 0.24, alpha: a) }
ctx.setStrokeColor(ink(0.62))
ctx.setLineWidth(9)
ctx.addEllipse(in: CGRect(x: 166, y: 622, width: 56, height: 56))
ctx.strokePath()
// 勾
ctx.beginPath()
ctx.move(to: CGPoint(x: 180, y: 650))
ctx.addLine(to: CGPoint(x: 194, y: 634))
ctx.addLine(to: CGPoint(x: 210, y: 662))
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.strokePath()
// 第一行文字
ctx.addPath(CGPath(roundedRect: CGRect(x: 258, y: 626, width: 484, height: 46),
                   cornerWidth: 23, cornerHeight: 23, transform: nil))
ctx.setFillColor(ink(0.58))
ctx.fillPath()

// 其余文字行
let rows: [(CGFloat, CGFloat, CGFloat)] = [(511, 630, 0.30), (396, 500, 0.30), (281, 570, 0.30)]
for (y, w, a) in rows {
    ctx.addPath(CGPath(roundedRect: CGRect(x: 168, y: y, width: w, height: 44),
                       cornerWidth: 22, cornerHeight: 22, transform: nil))
    ctx.setFillColor(ink(a))
    ctx.fillPath()
}

guard let image = ctx.makeImage() else { exit(1) }
let out = URL(fileURLWithPath: "Resources/icon-1024.png") as CFURL
guard let dest = CGImageDestinationCreateWithURL(out, "public.png" as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
print("wrote Resources/icon-1024.png")
