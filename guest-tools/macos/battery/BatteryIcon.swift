// Draws the battery like the one of the macOS menu bar: a faint outline, filled up to the level, with a bolt while it
// charges and a plug when it is connected and does not charge.

import AppKit

enum BatteryIcon {
    private static let size = NSSize(width: 27, height: 13)
    private static let lowPercent = 10

    static func image(for battery: HostBattery) -> NSImage {
        let isLow = battery.percent <= lowPercent && !battery.isOnAC
        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // In a layer of its own, the room around the bolt is cut out of the battery and not of the menu bar
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            drawBattery(percent: battery.percent, fill: isLow ? .systemRed : .labelColor)
            if battery.isOnAC {
                drawSymbol(battery.state == .notCharging ? "powerplug.fill" : "bolt.fill", in: context)
            }
            context.endTransparencyLayer()
            return true
        }
        // The menu bar gives a template image its own color, but would lose the red
        image.isTemplate = !isLow
        return image
    }

    private static let body = NSRect(x: 0.5, y: 0.5, width: 23, height: 12)

    private static func drawBattery(percent: Int, fill: NSColor) {
        let outline = NSBezierPath(roundedRect: body, xRadius: 3.8, yRadius: 3.8)
        outline.lineWidth = 1
        NSColor.labelColor.withAlphaComponent(0.4).set()
        outline.stroke()

        // The terminal is the right part of an ellipse
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 25, y: 0, width: 2, height: 13).clip()
        NSBezierPath(ovalIn: NSRect(x: 23.4, y: 4.4, width: 3, height: 4.2)).fill()
        NSGraphicsContext.restoreGraphicsState()

        let inside = body.insetBy(dx: 1.5, dy: 1.5)
        var level = inside
        level.size.width = max(inside.width * CGFloat(percent) / 100, percent > 0 ? 1.5 : 0)
        NSGraphicsContext.saveGraphicsState()
        level.clip()
        fill.set()
        NSBezierPath(roundedRect: inside, xRadius: 2.3, yRadius: 2.3).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawSymbol(_ name: String, in context: CGContext) {
        let configuration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let scale = min(1, size.height / symbol.size.height)
        let symbolSize = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
        let frame = NSRect(x: body.midX - symbolSize.width / 2, y: body.midY - symbolSize.height / 2, width: symbolSize.width, height: symbolSize.height)

        for step in 0 ..< 16 {
            let angle = CGFloat(step) * .pi / 8
            symbol.draw(in: frame.offsetBy(dx: cos(angle) * 1.3, dy: sin(angle) * 1.3), from: .zero, operation: .destinationOut, fraction: 1)
        }
        // A symbol is black: the color goes on its pixels only, in a layer of its own
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        symbol.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1)
        NSColor.labelColor.set()
        frame.insetBy(dx: -1, dy: -1).fill(using: .sourceIn)
        context.endTransparencyLayer()
    }
}
