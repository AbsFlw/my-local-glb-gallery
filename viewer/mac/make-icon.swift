// 生成 AppIcon.icns：深色圆角底 + 等轴测立方体线框
// 用法: swift viewer/mac/make-icon.swift <输出.icns>
import AppKit
import Foundation

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"
let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

guard let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }

// ---- 背景：macOS 风格圆角矩形（留 10% 边距 + 渐变）----
let inset: CGFloat = 84
let radius: CGFloat = 210
let rect = CGRect(x: inset, y: inset, width: S - inset * 2, height: S - inset * 2)
let bg = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.saveGState()
ctx.addPath(bg)
ctx.clip()
let grad = CGGradient(colorsSpace: cs,
                      colors: [CGColor(red: 0.16, green: 0.21, blue: 0.30, alpha: 1),
                               CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1)] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: S), end: CGPoint(x: 0, y: 0), options: [])
ctx.restoreGState()

// 内描边，增加立体感
ctx.addPath(bg)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
ctx.setLineWidth(6)
ctx.strokePath()

// ---- 等轴测立方体 ----
let cx: CGFloat = S / 2
let topY: CGFloat = 742
let w: CGFloat = 288        // 水平半宽
let hh: CGFloat = 164       // 顶部菱形半高
let d: CGFloat = 268        // 竖直棱长

let A = CGPoint(x: cx, y: topY)                   // 顶点
let L = CGPoint(x: cx - w, y: topY - hh)          // 左上
let M = CGPoint(x: cx, y: topY - 2 * hh)          // 中心
let R = CGPoint(x: cx + w, y: topY - hh)          // 右上
let L2 = CGPoint(x: L.x, y: L.y - d)
let M2 = CGPoint(x: M.x, y: M.y - d)
let R2 = CGPoint(x: R.x, y: R.y - d)

func poly(_ pts: [CGPoint], fill: CGColor, stroke: CGColor? = nil, lw: CGFloat = 10) {
    ctx.beginPath()
    ctx.move(to: pts[0])
    for p in pts.dropFirst() { ctx.addLine(to: p) }
    ctx.closePath()
    ctx.setFillColor(fill)
    ctx.fillPath()
    if let stroke {
        ctx.beginPath()
        ctx.move(to: pts[0])
        for p in pts.dropFirst() { ctx.addLine(to: p) }
        ctx.closePath()
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(lw)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }
}

let edge = CGColor(red: 1, green: 1, blue: 1, alpha: 0.92)
poly([A, L, M, R], fill: CGColor(red: 0.36, green: 0.66, blue: 0.98, alpha: 1), stroke: edge)      // 顶面
poly([L, L2, M2, M], fill: CGColor(red: 0.19, green: 0.45, blue: 0.78, alpha: 1), stroke: edge)     // 左面
poly([R, R2, M2, M], fill: CGColor(red: 0.12, green: 0.31, blue: 0.58, alpha: 1), stroke: edge)     // 右面

// 地面上的一点阴影/光斑
ctx.saveGState()
ctx.setFillColor(CGColor(red: 0.36, green: 0.66, blue: 0.98, alpha: 0.16))
let glow = CGRect(x: cx - 300, y: 96, width: 600, height: 120)
ctx.addEllipse(in: glow)
ctx.fillPath()
ctx.restoreGState()

guard let image = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)

// ---- 写 iconset 再转 icns ----
let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

let sizes: [(Int, Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
for (px, scale) in sizes {
    let dim = px
    let out = tmp.appendingPathComponent(scale == 1 ? "icon_\(dim)x\(dim).png" : "icon_\(dim)x\(dim)@2x.png")
    let target = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: dim, pixelsHigh: dim,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: target)
    NSGraphicsContext.current?.imageInterpolation = .high
    rep.draw(in: NSRect(x: 0, y: 0, width: dim, height: dim))
    NSGraphicsContext.restoreGraphicsState()
    try? target.representation(using: .png, properties: [:])?.write(to: out)
}

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", tmp.path, "-o", outPath]
try? p.run()
p.waitUntilExit()
try? FileManager.default.removeItem(at: tmp)
guard p.terminationStatus == 0 else { FileHandle.standardError.write(Data("iconutil 失败\n".utf8)); exit(1) }
print("✓ \(outPath)")
