// Draws the app icon: a gold grail with a git branch on an indigo tile.
// Writes each size of the icon to the asset catalog of the app:
//   swift scripts/make-icon.swift
import AppKit

let folder = "Sources/GitGrail/Assets.xcassets/AppIcon.appiconset"
let image = NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
    let indigo = NSColor(red: 0.17, green: 0.12, blue: 0.36, alpha: 1)

    // The tile of a macOS icon: 824 points of the 1024, with a soft shadow below.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 28
    shadow.set()
    indigo.setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(red: 0.33, green: 0.20, blue: 0.62, alpha: 1), ending: indigo)!.draw(in: tile, angle: -90)

    // The grail: a cup, a stem with a knot, and a foot.
    let cup = NSBezierPath()
    cup.move(to: NSPoint(x: 302, y: 770))
    cup.line(to: NSPoint(x: 722, y: 770))
    cup.curve(to: NSPoint(x: 542, y: 478), controlPoint1: NSPoint(x: 722, y: 600), controlPoint2: NSPoint(x: 630, y: 490))
    cup.line(to: NSPoint(x: 482, y: 478))
    cup.curve(to: NSPoint(x: 302, y: 770), controlPoint1: NSPoint(x: 394, y: 490), controlPoint2: NSPoint(x: 302, y: 600))
    cup.close()
    let grail = NSBezierPath()
    grail.append(cup)
    grail.append(NSBezierPath(rect: NSRect(x: 488, y: 320, width: 48, height: 158)))
    grail.append(NSBezierPath(ovalIn: NSRect(x: 456, y: 382, width: 112, height: 46)))
    let foot = NSBezierPath()
    foot.move(to: NSPoint(x: 392, y: 262))
    foot.line(to: NSPoint(x: 632, y: 262))
    foot.line(to: NSPoint(x: 544, y: 336))
    foot.line(to: NSPoint(x: 480, y: 336))
    foot.close()
    grail.append(foot)
    grail.append(NSBezierPath(ovalIn: NSRect(x: 384, y: 232, width: 256, height: 60)))
    let gold = NSGradient(colors: [
        NSColor(red: 1.00, green: 0.89, blue: 0.56, alpha: 1),
        NSColor(red: 0.90, green: 0.66, blue: 0.18, alpha: 1),
        NSColor(red: 0.70, green: 0.45, blue: 0.10, alpha: 1),
    ])!
    grail.windingRule = .nonZero
    gold.draw(in: grail, angle: -60)
    NSColor(red: 1.00, green: 0.95, blue: 0.75, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 302, y: 752, width: 420, height: 36)).fill()  // the rim

    // The git branch on the cup: two commits on one line, and a branch that leaves it.
    indigo.setStroke()
    indigo.setFill()
    let branch = NSBezierPath()
    branch.lineWidth = 22
    branch.lineCapStyle = .round
    branch.move(to: NSPoint(x: 512, y: 580))
    branch.line(to: NSPoint(x: 512, y: 700))
    branch.move(to: NSPoint(x: 618, y: 700))
    branch.curve(to: NSPoint(x: 512, y: 610), controlPoint1: NSPoint(x: 618, y: 640), controlPoint2: NSPoint(x: 520, y: 650))
    branch.stroke()
    for (x, y) in [(512.0, 700.0), (512.0, 580.0), (618.0, 700.0)] {
        NSBezierPath(ovalIn: NSRect(x: x - 28, y: y - 28, width: 56, height: 56)).fill()
    }
    return true
}
for pixels in [16, 32, 64, 128, 256, 512, 1024] {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/icon_\(pixels).png"))
}
