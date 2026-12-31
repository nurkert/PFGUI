// Draws the app icon as a 1024×1024 PNG. Usage: swift Scripts/make-icon.swift <output.png>
import AppKit

let size = 1024.0
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// The standard macOS icon shape: a rounded square with some margin around it.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: tile, xRadius: 186, yRadius: 186)
NSGradient(
    starting: NSColor(red: 0.20, green: 0.56, blue: 1.00, alpha: 1),
    ending: NSColor(red: 0.10, green: 0.25, blue: 0.75, alpha: 1))!
    .draw(in: shape, angle: -90)

let configuration = NSImage.SymbolConfiguration(pointSize: 440, weight: .medium)
    .applying(.init(paletteColors: [.white]))
let symbol = NSImage(systemSymbolName: "shield.lefthalf.filled", accessibilityDescription: nil)!
    .withSymbolConfiguration(configuration)!
symbol.draw(in: NSRect(
    x: (size - symbol.size.width) / 2, y: (size - symbol.size.height) / 2,
    width: symbol.size.width, height: symbol.size.height))

NSGraphicsContext.current?.flushGraphics()
try rep.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
