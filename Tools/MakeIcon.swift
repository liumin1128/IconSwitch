import AppKit

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((rgb >> 16) & 255)/255, green: CGFloat((rgb >> 8) & 255)/255,
            blue: CGFloat(rgb & 255)/255, alpha: alpha)
}

func art(size: Int) throws -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                    bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = g
    defer { NSGraphicsContext.restoreGraphicsState() }
    let c = g.cgContext
    c.scaleBy(x: CGFloat(size)/1024, y: CGFloat(size)/1024)
    func tile(cx: CGFloat, cy: CGFloat, radius: CGFloat, side: CGFloat, angle: CGFloat, start: Int, end: Int, shadow: Int, alpha: CGFloat) {
        c.saveGState()
        c.translateBy(x: cx, y: cy)
        c.rotate(by: angle * .pi/180)
        let shape = NSBezierPath(roundedRect: NSRect(x: -side/2, y: -side/2, width: side, height: side), xRadius: radius, yRadius: radius)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -CGFloat(size)*0.017), blur: CGFloat(size)*0.034, color: color(shadow, alpha).cgColor)
        color(end).setFill()
        shape.fill()
        c.restoreGState()
        NSGradient(starting: color(start), ending: color(end))!.draw(in: shape, angle: -62)
        shape.lineWidth = 6
        color(0xffffff,0.55).setStroke()
        shape.stroke()
        c.restoreGState()
    }
    tile(cx: 512, cy: 512, radius: 190, side: 822, angle: 0, start: 0xa290ff, end: 0x4430ca, shadow: 0x160a44, alpha: 0.34)
    tile(cx: 437, cy: 550, radius: 94, side: 414, angle: 14, start: 0xf2fdff, end: 0x70d7ff, shadow: 0x0f2276, alpha: 0.34)
    tile(cx: 579, cy: 473, radius: 100, side: 434, angle: -10, start: 0xffffff, end: 0xebeaff, shadow: 0x26148e, alpha: 0.48)
    let star = NSBezierPath()
    star.move(to: NSPoint(x: 579, y: 624))
    star.curve(to: NSPoint(x: 730, y: 473), controlPoint1: NSPoint(x: 601, y: 515), controlPoint2: NSPoint(x: 621, y: 495))
    star.curve(to: NSPoint(x: 579, y: 322), controlPoint1: NSPoint(x: 621, y: 451), controlPoint2: NSPoint(x: 601, y: 431))
    star.curve(to: NSPoint(x: 428, y: 473), controlPoint1: NSPoint(x: 557, y: 431), controlPoint2: NSPoint(x: 537, y: 451))
    star.curve(to: NSPoint(x: 579, y: 624), controlPoint1: NSPoint(x: 537, y: 495), controlPoint2: NSPoint(x: 557, y: 515))
    star.close()
    star.lineJoinStyle = .round
    star.lineWidth = 13
    color(0x7450f4).setStroke()
    star.stroke()
    NSGradient(starting: color(0x5645e8), ending: color(0x995bfc))!.draw(in: star, angle: -45)
    return bitmap.representation(using: .png, properties: [:])!
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try art(size: size*scale).write(to: directory.appendingPathComponent(name))
    }
}
