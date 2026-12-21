// usage: swift layer-png.swift out.png "FaderNest" "01 / 04" "headline" "sub"  (1080x1920 transparent text layer)
import AppKit
let a = CommandLine.arguments
let W = 1080, H = 1920
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
func draw(_ t: String, _ size: CGFloat, _ weight: NSFont.Weight, _ c: NSColor, x: CGFloat, top: CGFloat, align: NSTextAlignment = .left, line: CGFloat = 1.1) {
  let p = NSMutableParagraphStyle(); p.alignment = align; p.lineHeightMultiple = line
  let s = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c, .paragraphStyle: p, .kern: size > 60 ? -size * 0.02 : 0])
  let r = s.boundingRect(with: NSSize(width: 960, height: 600), options: [.usesLineFragmentOrigin])
  s.draw(in: NSRect(x: align == .right ? x - 960 : x, y: CGFloat(H) - top - r.height, width: 960, height: r.height + 4))
}
draw(a[2], 64, .bold, .white, x: 215, top: 82)
draw(a[3], 38, .medium, NSColor(white: 1, alpha: 0.5), x: 1010, top: 100, align: .right)
draw(a[4], 104, .heavy, .white, x: 72, top: 235, line: 1.02)
draw(a[5], 46, .regular, NSColor(red: 0.62, green: 0.78, blue: 0.84, alpha: 1), x: 76, top: 520, line: 1.25)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
