// Makes the icon of MacMulator Tools.app from the one of MacMulator, so that it follows it: build.sh runs it on the
// standard Icon Composer file (Resources/Originals/Icon/icon/MacMulator.icon) in both flavors, then compiles the result
// with actool, like Xcode does for MacMulator. The build of the Windows tools does the same.
//
//   make-icon <MacMulator.icon> <output .icon>
//
// The output is a copy with a vertical wrench on the right frame of the screen and a screwdriver next to it: a group of
// its own in icon.json, so that Icon Composer's lighting and shadow apply to it as to the rest, over the artwork and
// under the badges. The tools are drawn here, not SF Symbols, which may not be used in app icons.

import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write("usage: make-icon <MacMulator.icon> <output .icon>\n".data(using: .utf8)!)
    exit(2)
}

let source = URL(fileURLWithPath: arguments[1])
let output = URL(fileURLWithPath: arguments[2])

let canvas: CGFloat = 1024

/// The wrench on the right of the image, the screwdriver on its left
let wrenchCenter: CGFloat = 640
let screwdriverCenter: CGFloat = 390

/// A combination wrench standing up: an open jaw at the top, a ring at the bottom, joined by the handle
func wrenchPath() -> CGPath {
    let center = wrenchCenter
    let handle = CGPath(roundedRect: CGRect(x: center - 66, y: 230, width: 132, height: 540), cornerWidth: 50, cornerHeight: 50,
                        transform: nil)
    let jaw = CGPath(ellipseIn: CGRect(x: center - 180, y: 620, width: 360, height: 360), transform: nil)
    let opening = CGPath(rect: CGRect(x: center - 72, y: 800, width: 144, height: 220), transform: nil)
    let mouth = CGPath(ellipseIn: CGRect(x: center - 72, y: 728, width: 144, height: 144), transform: nil)
    let ring = CGPath(ellipseIn: CGRect(x: center - 150, y: 40, width: 300, height: 300), transform: nil)
    let hole = CGPath(ellipseIn: CGRect(x: center - 78, y: 112, width: 156, height: 156), transform: nil)
    return handle.union(jaw).union(ring).subtracting(opening).subtracting(mouth).subtracting(hole)
}

/// A flat screwdriver standing up: the blade at the top, the shaft, and the handle at the bottom
func screwdriverShaftPath() -> CGPath {
    let center = screwdriverCenter
    let shaft = CGMutablePath()
    shaft.move(to: CGPoint(x: center - 30, y: 400))
    shaft.addLine(to: CGPoint(x: center - 30, y: 860))
    shaft.addLine(to: CGPoint(x: center - 44, y: 930))
    shaft.addLine(to: CGPoint(x: center - 44, y: 960))
    shaft.addLine(to: CGPoint(x: center + 44, y: 960))
    shaft.addLine(to: CGPoint(x: center + 44, y: 930))
    shaft.addLine(to: CGPoint(x: center + 30, y: 860))
    shaft.addLine(to: CGPoint(x: center + 30, y: 400))
    shaft.closeSubpath()
    return shaft
}

func screwdriverHandlePath() -> CGPath {
    let center = screwdriverCenter
    let grip = CGPath(roundedRect: CGRect(x: center - 85, y: 60, width: 170, height: 340), cornerWidth: 70, cornerHeight: 70,
                      transform: nil)
    let collar = CGPath(roundedRect: CGRect(x: center - 60, y: 370, width: 120, height: 70), cornerWidth: 24, cornerHeight: 24,
                        transform: nil)
    return grip.union(collar)
}

func fill(_ path: CGPath, top: NSColor, bottom: NSColor, in cg: CGContext) {
    cg.saveGState()
    cg.addPath(path)
    cg.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray,
                              locations: [0, 1])!
    cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvas), end: CGPoint(x: 0, y: 0), options: [])
    cg.restoreGState()
    cg.addPath(path)
    cg.setStrokeColor(NSColor(white: 0.22, alpha: 1).cgColor)
    cg.setLineWidth(14)
    cg.setLineJoin(.round)
    cg.strokePath()
}

func toolsImage() -> Data {
    let pixels = Int(canvas)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    let cg = context.cgContext
    // Steel, light at the top and darker at the bottom, and a red handle, with darker edges
    let steelTop = NSColor(white: 0.92, alpha: 1), steelBottom = NSColor(white: 0.58, alpha: 1)
    fill(screwdriverShaftPath(), top: steelTop, bottom: steelBottom, in: cg)
    fill(screwdriverHandlePath(), top: NSColor(red: 0.93, green: 0.30, blue: 0.24, alpha: 1),
         bottom: NSColor(red: 0.62, green: 0.12, blue: 0.10, alpha: 1), in: cg)
    // The grooves of the grip
    cg.setStrokeColor(NSColor(white: 0, alpha: 0.3).cgColor)
    cg.setLineWidth(12)
    cg.setLineCap(.round)
    for offset: CGFloat in [-40, 0, 40] {
        cg.move(to: CGPoint(x: screwdriverCenter + offset, y: 110))
        cg.addLine(to: CGPoint(x: screwdriverCenter + offset, y: 340))
    }
    cg.strokePath()
    fill(wrenchPath(), top: steelTop, bottom: steelBottom, in: cg)
    context.flushGraphics()
    return bitmap.representation(using: .png, properties: [:])!
}

do {
    let files = FileManager.default
    if files.fileExists(atPath: output.path) {
        try files.removeItem(at: output)
    }
    try files.copyItem(at: source, to: output)
    try toolsImage().write(to: output.appendingPathComponent("Assets/tools.png"))

    let json = output.appendingPathComponent("icon.json")
    guard var icon = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any],
          var groups = icon["groups"] as? [[String: Any]]
    else { throw CocoaError(.fileReadCorruptFile) }
    let tools: [String: Any] = [
        "layers": [["image-name": "tools.png", "name": "tools"]],
        "lighting": "combined",
        "shadow": ["kind": "neutral", "opacity": 0.5],
        "specular": true,
        "position": ["scale": 0.8, "translation-in-points": [150, 0]],
    ]
    // Over the artwork, the last group, and under the badges of the icon, if any
    groups.insert(tools, at: max(groups.count - 1, 0))
    icon["groups"] = groups
    try JSONSerialization.data(withJSONObject: icon, options: [.prettyPrinted, .sortedKeys]).write(to: json)
} catch {
    FileHandle.standardError.write("error: make-icon: \(error)\n".data(using: .utf8)!)
    exit(1)
}
