// Draws the app icon as a 1024×1024 PNG. Usage: swift Scripts/make-icon.swift <output.png>
//
// A wall of white bricks on a warm gradient: a firewall, literally.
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
NSGradient(colors: [
    NSColor(red: 1.00, green: 0.62, blue: 0.16, alpha: 1),
    NSColor(red: 0.98, green: 0.33, blue: 0.20, alpha: 1),
    NSColor(red: 0.78, green: 0.12, blue: 0.30, alpha: 1),
])!.draw(in: shape, angle: -70)

// A soft highlight across the top, like light falling on glass.
NSGraphicsContext.saveGraphicsState()
shape.addClip()
NSGradient(starting: NSColor(white: 1, alpha: 0.28), ending: NSColor(white: 1, alpha: 0))!
    .draw(in: NSRect(x: 100, y: 512, width: 824, height: 412), angle: -90)
NSGraphicsContext.restoreGraphicsState()

// Three rows of bricks, the middle one offset by half a brick.
let wallWidth = 540.0, brickHeight = 108.0, gap = 30.0
let fullBrick = (wallWidth - gap) / 2
let halfBrick = (wallWidth - fullBrick - 2 * gap) / 2
let left = (size - wallWidth) / 2
let bottom = (size - (3 * brickHeight + 2 * gap)) / 2
let rows: [[Double]] = [[fullBrick, fullBrick], [halfBrick, fullBrick, halfBrick], [fullBrick, fullBrick]]

let shadow = NSShadow()
shadow.shadowColor = NSColor(red: 0.45, green: 0.05, blue: 0.10, alpha: 0.35)
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.shadowBlurRadius = 24
shadow.set()

NSColor.white.setFill()
for (index, row) in rows.enumerated() {
    var x = left
    let y = bottom + Double(index) * (brickHeight + gap)
    for width in row {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: brickHeight), xRadius: 30, yRadius: 30).fill()
        x += width + gap
    }
}

NSGraphicsContext.current?.flushGraphics()
try rep.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
