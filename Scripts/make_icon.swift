import AppKit

let outputPath = CommandLine.arguments[1]
let size = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let canvas = CGRect(x: 0, y: 0, width: size, height: size)

let iconRect = canvas.insetBy(dx: 100, dy: 100)
let path = CGPath(roundedRect: iconRect, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.addPath(path)
ctx.clip()

let colors = [
    NSColor(calibratedRed: 0.30, green: 0.32, blue: 0.96, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.14, green: 0.60, blue: 1.00, alpha: 1).cgColor
] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(
    gradient,
    start: CGPoint(x: 100, y: 924),
    end: CGPoint(x: 924, y: 100),
    options: []
)

ctx.setFillColor(NSColor.white.withAlphaComponent(0.10).cgColor)
ctx.fillEllipse(in: CGRect(x: 420, y: 600, width: 760, height: 760))
ctx.setFillColor(NSColor.white.withAlphaComponent(0.07).cgColor)
ctx.fillEllipse(in: CGRect(x: -180, y: -220, width: 640, height: 640))

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 560, weight: .bold),
    .foregroundColor: NSColor.white,
    .paragraphStyle: paragraph
]
let text = "¥" as NSString
let textSize = text.size(withAttributes: attrs)
text.draw(
    at: CGPoint(x: iconRect.midX - textSize.width / 2, y: iconRect.midY - textSize.height / 2 + 8),
    withAttributes: attrs
)

NSGraphicsContext.restoreGraphicsState()

let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: outputPath))
