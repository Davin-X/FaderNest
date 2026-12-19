import AppKit

enum MenuIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let frame = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 4.75, width: 18.5, height: 12.5), xRadius: 2.5, yRadius: 2.5)
            frame.lineWidth = 1.5
            frame.stroke()
            func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
                let radius = min(width, height) / 2
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height),
                             xRadius: radius, yRadius: radius).fill()
            }
            bar(10, 1, 2, 4)
            bar(6.5, 0.5, 9, 1.5)
            for i in 0..<2 {
                let x = CGFloat(8 + 6 * i)
                bar(x - 0.5, 7, 1, 8)
                bar(x - 2, CGFloat(11 - 3 * i), 4, 3)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "FaderNest"
        return image
    }()
}
