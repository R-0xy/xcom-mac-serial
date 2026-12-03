import AppKit
import Foundation

// 生成 1024x1024 应用图标并导出为 iconset 全部尺寸
let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: make_icon.swift <output.iconset>\n", stderr)
    exit(1)
}
let iconsetPath = args[1]
try FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size px: Int) -> Data? {
    let s = CGFloat(px)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.interpolationQuality = .high

    // 圆角背景卡片（macOS 风格比例）
    let margin = s * 0.08
    let cardRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: s * 0.20, yRadius: s * 0.20)

    let grad = NSGradient(colors: [
        NSColor(calibratedRed: 0.08, green: 0.45, blue: 0.88, alpha: 1.0),
        NSColor(calibratedRed: 0.05, green: 0.24, blue: 0.56, alpha: 1.0)
    ])!
    grad.draw(in: cardPath, angle: -90)

    // 轻微内高光边框
    NSColor.white.withAlphaComponent(0.22).setStroke()
    cardPath.lineWidth = max(1, s * 0.012)
    cardPath.stroke()

    // 模拟 DB9 串口梯形接口图标（上半部）
    let portW = s * 0.50
    let portH = s * 0.24
    let portX = (s - portW) / 2
    let portY = s * 0.50
    let bevel = s * 0.05

    let db9 = NSBezierPath()
    db9.move(to: NSPoint(x: portX, y: portY + portH))
    db9.line(to: NSPoint(x: portX + portW, y: portY + portH))
    db9.line(to: NSPoint(x: portX + portW - bevel, y: portY))
    db9.line(to: NSPoint(x: portX + bevel, y: portY))
    db9.close()
    NSColor.white.withAlphaComponent(0.18).setFill()
    db9.fill()
    NSColor.white.withAlphaComponent(0.92).setStroke()
    db9.lineWidth = max(1.5, s * 0.022)
    db9.lineJoinStyle = .round
    db9.stroke()

    // DB9 9 针（上排 5 针，下排 4 针）
    let pinR = s * 0.022
    NSColor(calibratedRed: 0.45, green: 0.96, blue: 0.68, alpha: 1.0).setFill()
    for i in 0..<5 {
        let fx = portX + portW * (0.18 + CGFloat(i) * 0.16)
        let fy = portY + portH * 0.68
        NSBezierPath(ovalIn: CGRect(x: fx - pinR, y: fy - pinR, width: pinR * 2, height: pinR * 2)).fill()
    }
    NSColor.white.withAlphaComponent(0.95).setFill()
    for i in 0..<4 {
        let fx = portX + portW * (0.26 + CGFloat(i) * 0.16)
        let fy = portY + portH * 0.32
        NSBezierPath(ovalIn: CGRect(x: fx - pinR, y: fy - pinR, width: pinR * 2, height: pinR * 2)).fill()
    }

    // 底部 XCOM 字样
    let title = "XCOM" as NSString
    let titleFont = NSFont.systemFont(ofSize: s * 0.18, weight: .heavy)
    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: titleFont,
        .foregroundColor: NSColor.white
    ]
    let titleSize = title.size(withAttributes: titleAttrs)
    title.draw(
        at: NSPoint(x: (s - titleSize.width) / 2, y: s * 0.24),
        withAttributes: titleAttrs
    )

    let sub = "UART · MAC" as NSString
    let subFont = NSFont.monospacedSystemFont(ofSize: s * 0.068, weight: .semibold)
    let subAttrs: [NSAttributedString.Key: Any] = [
        .font: subFont,
        .foregroundColor: NSColor(calibratedRed: 0.72, green: 0.90, blue: 1.0, alpha: 0.95)
    ]
    let subSize = sub.size(withAttributes: subAttrs)
    sub.draw(
        at: NSPoint(x: (s - subSize.width) / 2, y: s * 0.145),
        withAttributes: subAttrs
    )

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    if let data = renderIcon(size: px) {
        let out = (iconsetPath as NSString).appendingPathComponent(filename)
        try data.write(to: URL(fileURLWithPath: out))
    }
}
