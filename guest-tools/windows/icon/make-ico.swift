// Makes the Windows icon of MacMulator Tools from the macOS one, which build.sh compiles with actool from the icon of
// MacMulator with a wrench and a screwdriver (guest-tools/macos/icon/make-icon.swift): an .ico with a PNG image for each size that Windows
// asks for, from the taskbar (16) to the large icons of Explorer (256).
//
//   make-ico <AppIcon.icns> <output .ico>

import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let icon = NSImage(contentsOfFile: arguments[1]) else {
    FileHandle.standardError.write("usage: make-ico <AppIcon.icns> <output .ico>\n".data(using: .utf8)!)
    exit(2)
}

let sizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]

func png(_ size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    // The representation closest to the size, scaled: NSImage picks it
    icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

func littleEndian(_ value: some FixedWidthInteger) -> Data {
    withUnsafeBytes(of: value.littleEndian) { Data($0) }
}

// ICONDIR, then an ICONDIRENTRY for each image, then the images
let images = sizes.map(png)
var ico = Data()
ico += littleEndian(UInt16(0)) + littleEndian(UInt16(1)) + littleEndian(UInt16(images.count))
var offset = 6 + 16 * images.count
for (size, image) in zip(sizes, images) {
    // 0 stands for 256
    ico += Data([UInt8(size % 256), UInt8(size % 256), 0, 0])
    ico += littleEndian(UInt16(1)) + littleEndian(UInt16(32))
    ico += littleEndian(UInt32(image.count)) + littleEndian(UInt32(offset))
    offset += image.count
}

for image in images {
    ico += image
}

do {
    try ico.write(to: URL(fileURLWithPath: arguments[2]))
} catch {
    FileHandle.standardError.write("error: make-ico: \(error)\n".data(using: .utf8)!)
    exit(1)
}
