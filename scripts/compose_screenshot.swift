import Cocoa
// usage: swift compose_screenshot.swift <out.png> <window1.png> [window2.png ...]
// ウィンドウのキャプチャ（影つき）をグラデーション背景の上に横並びで配置する。
let args = CommandLine.arguments
let out = args[1]
let images = args.dropFirst(2).map { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: $0)))! }

let pad = 90, gap = 20
let w = images.reduce(0) { $0 + $1.pixelsWide } + gap * (images.count - 1) + pad * 2
let h = (images.map(\.pixelsHigh).max() ?? 0) + pad * 2

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let canvas = NSRect(x: 0, y: 0, width: w, height: h)

// 背景: アイコンと同じ緑系の斜めグラデーション + 上部の淡い光
NSGradient(colors: [
    NSColor(calibratedRed: 0.13, green: 0.62, blue: 0.45, alpha: 1),
    NSColor(calibratedRed: 0.05, green: 0.30, blue: 0.30, alpha: 1),
    NSColor(calibratedRed: 0.03, green: 0.12, blue: 0.16, alpha: 1),
])!.draw(in: canvas, angle: -35)
NSGradient(colors: [NSColor(white: 1, alpha: 0.18), NSColor(white: 1, alpha: 0)])!
    .draw(fromCenter: NSPoint(x: CGFloat(w) * 0.3, y: CGFloat(h) * 0.95), radius: 0,
          toCenter: NSPoint(x: CGFloat(w) * 0.3, y: CGFloat(h) * 0.95), radius: CGFloat(w) * 0.6, options: [])

var x = pad
for img in images {
    let y = h - pad - img.pixelsHigh  // 上端をそろえる
    img.draw(in: NSRect(x: x, y: y, width: img.pixelsWide, height: img.pixelsHigh),
             from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    x += img.pixelsWide + gap
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
