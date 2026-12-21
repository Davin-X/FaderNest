// usage: swift text-png.swift "text" size hexcolor out.png  (transparent PNG, bold system font)
import AppKit
let a = CommandLine.arguments
let h = UInt32(a[3], radix: 16)!
let color = NSColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
let s = NSAttributedString(string: a[1], attributes: [.font: NSFont.systemFont(ofSize: CGFloat(Double(a[2])!), weight: .bold), .foregroundColor: color])
let sz = s.size(); let img = NSImage(size: NSSize(width: ceil(sz.width) + 8, height: ceil(sz.height) + 8))
img.lockFocus(); s.draw(at: NSPoint(x: 4, y: 4)); img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[4]))
