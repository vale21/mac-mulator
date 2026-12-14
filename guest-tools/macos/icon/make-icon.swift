// Makes the icon of MacMulator Tools.app from the one of MacMulator, so that it follows it: build.sh runs it on the
// Icon Composer file of the flavor (Resources/Originals/Icon/icon/MacMulator*.icon), then compiles the result with
// actool, like Xcode does for MacMulator.
//
//   make-icon <MacMulator.icon> <output .icon>
//
// The output is a copy with a vertical wrench on the right frame of the screen: a group of its own in icon.json, so
// that Icon Composer's lighting and shadow apply to it as to the rest, over the artwork and under the badges. The wrench is drawn here, not an SF Symbol, which may not be used in
// app icons.

import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write("usage: make-icon <MacMulator.icon> <output .icon>\n".data(using: .utf8)!)
    exit(2)
}

let source = URL(fileURLWithPath: arguments[1])
let output = URL(fileURLWithPath: arguments[2])

let canvas: CGFloat = 1024

/// A combination wrench standing up: an open jaw at the top, a ring at the bottom, joined by the handle
func wrenchPath() -> CGPath {
    let center = canvas / 2
    let handle = CGPath(roundedRect: CGRect(x: center - 66, y: 230, width: 132, height: 540), cornerWidth: 50, cornerHeight: 50,
                        transform: nil)
    let jaw = CGPath(ellipseIn: CGRect(x: center - 180, y: 620, width: 360, height: 360), transform: nil)
    let opening = CGPath(rect: CGRect(x: center - 72, y: 800, width: 144, height: 220), transform: nil)
    let mouth = CGPath(ellipseIn: CGRect(x: center - 72, y: 728, width: 144, height: 144), transform: nil)
    let ring = CGPath(ellipseIn: CGRect(x: center - 150, y: 40, width: 300, height: 300), transform: nil)
    let hole = CGPath(ellipseIn: CGRect(x: center - 78, y: 112, width: 156, height: 156), transform: nil)
    return handle.union(jaw).union(ring).subtracting(opening).subtracting(mouth).subtracting(hole)
}

func wrenchImage() -> Data {
    let pixels = Int(canvas)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    let cg = context.cgContext
    let path = wrenchPath()
    // Steel: light at the top, darker at the bottom, with a darker edge
    cg.saveGState()
    cg.addPath(path)
    cg.clip()
    let colors = [NSColor(white: 0.92, alpha: 1).cgColor, NSColor(white: 0.58, alpha: 1).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvas), end: CGPoint(x: 0, y: 0), options: [])
    cg.restoreGState()
    cg.addPath(path)
    cg.setStrokeColor(NSColor(white: 0.22, alpha: 1).cgColor)
    cg.setLineWidth(14)
    cg.setLineJoin(.round)
    cg.strokePath()
    context.flushGraphics()
    return bitmap.representation(using: .png, properties: [:])!
}

do {
    let files = FileManager.default
    if files.fileExists(atPath: output.path) {
        try files.removeItem(at: output)
    }
    try files.copyItem(at: source, to: output)
    try wrenchImage().write(to: output.appendingPathComponent("Assets/wrench.png"))

    let json = output.appendingPathComponent("icon.json")
    guard var icon = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any],
          var groups = icon["groups"] as? [[String: Any]]
    else { throw CocoaError(.fileReadCorruptFile) }
    let wrench: [String: Any] = [
        "layers": [["image-name": "wrench.png", "name": "wrench"]],
        "lighting": "combined",
        "shadow": ["kind": "neutral", "opacity": 0.5],
        "specular": true,
        "position": ["scale": 0.95, "translation-in-points": [300, -40]],
    ]
    // Over the artwork, the last group, and under the badges of the flavor, such as "EE"
    groups.insert(wrench, at: max(groups.count - 1, 0))
    icon["groups"] = groups
    try JSONSerialization.data(withJSONObject: icon, options: [.prettyPrinted, .sortedKeys]).write(to: json)
} catch {
    FileHandle.standardError.write("error: make-icon: \(error)\n".data(using: .utf8)!)
    exit(1)
}
