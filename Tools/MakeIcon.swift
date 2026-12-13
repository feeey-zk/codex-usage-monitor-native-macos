// swift Tools/MakeIcon.swift /path/to/a/new/AppIcon.iconset
import AppKit
import SwiftUI

private let space = CGColorSpace(name: CGColorSpace.sRGB)!

private func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let components = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: components + [alpha])!
}

private func render(_ pixels: Int) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    let small = pixels <= 32
    let tile = RoundedRectangle(cornerRadius: 184, style: .continuous)
        .path(in: CGRect(x: 100, y: 100, width: 824, height: 824)).cgPath
    let vertical = (CGPoint(x: 512, y: 930), CGPoint(x: 512, y: 94))
    func fill(_ path: CGPath, _ color: CGColor) {
        context.addPath(path)
        context.setFillColor(color)
        context.fillPath()
    }
    func shade(_ path: CGPath, _ colors: [CGColor], _ axis: (CGPoint, CGPoint)) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        let ramp = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        context.drawLinearGradient(ramp, start: axis.0, end: axis.1,
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }
    func glow(x: CGFloat, y: CGFloat, radius: CGFloat, color: Int, opacity: CGFloat) {
        let colors = [rgb(color, opacity), rgb(color, 0)]
        let ramp = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        let center = CGPoint(x: x, y: y)
        context.drawRadialGradient(ramp, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: radius, options: [])
    }
    func stroke(_ path: CGPath, _ width: CGFloat) -> CGPath {
        path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
    }

    // The icon is drawn in a 1024-point, bottom-left-origin space.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 24 * scale,
                      color: rgb(0x031426, 0.32))
    fill(tile, rgb(0x0C2240))
    context.restoreGState()
    shade(tile, [rgb(0x254C78), rgb(0x0C2440), rgb(0x06142E)], vertical)
    context.saveGState()
    context.addPath(tile)
    context.clip()
    glow(x: 130, y: 925, radius: 615, color: 0x58E6F1, opacity: 0.45)
    glow(x: 945, y: 90, radius: 515, color: 0x3676FF, opacity: 0.57)
    glow(x: 390, y: 62, radius: 308, color: 0x0CAAEF, opacity: 0.23)
    if !small {
        shade(stroke(tile, 25), [rgb(0xD9FFFF, 0.34), rgb(0x6889B6, 0.04), rgb(0x84C5FF, 0.2)], vertical)
        shade(stroke(tile, 6), [rgb(0xEFFFFF, 0.86), rgb(0xACCFFF, 0.08), rgb(0x76CFFF, 0.38)], vertical)
    }
    context.restoreGState()

    let radius: CGFloat = small ? 297 : 288
    let weight: CGFloat = small ? 78 : 65
    let circle = CGPath(ellipseIn: CGRect(x: 512 - radius, y: 512 - radius, width: radius * 2, height: radius * 2), transform: nil)
    fill(stroke(circle, weight - 4), rgb(0xBAE6FF, 0.16))
    let arc = CGMutablePath()
    arc.addArc(center: CGPoint(x: 512, y: 512), radius: radius,
               startAngle: .pi / 2, endAngle: .pi * 2.12, clockwise: false)
    let band = stroke(arc, weight)
    let diagonal = (CGPoint(x: 361, y: 800), CGPoint(x: 674, y: 240))
    context.saveGState()
    context.setShadow(offset: .zero, blur: 38 * scale, color: rgb(0x34CEFF, 0.45))
    fill(band, rgb(0x39BDEA))
    context.restoreGState()
    shade(band, [rgb(0x83FFDA), rgb(0x38E3F6), rgb(0x52A6FF)], diagonal)
    if !small {
        shade(stroke(band, 3), [rgb(0xFFFFFF, 0.65), rgb(0xDAFFFF, 0.16)], diagonal)
    }

    let prompt = CGMutablePath()
    prompt.move(to: CGPoint(x: 374, y: 600))
    prompt.addLine(to: CGPoint(x: 469, y: 512))
    prompt.addLine(to: CGPoint(x: 374, y: 424))
    prompt.move(to: CGPoint(x: 542, y: 424))
    prompt.addLine(to: CGPoint(x: 662, y: 424))
    fill(stroke(prompt, small ? 64 : 53), rgb(0xF5FDFF))
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2, CommandLine.arguments[1].hasSuffix(".iconset") else {
    fputs("Usage: swift Tools/MakeIcon.swift /path/to/new/AppIcon.iconset\n", stderr)
    exit(64)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
do {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
    for points in [16, 32, 128, 256, 512] {
        for factor in [1, 2] {
            let suffix = factor == 2 ? "@2x" : ""
            let name = "icon_\(points)x\(points)\(suffix).png"
            try render(points * factor).write(to: output.appendingPathComponent(name), options: .withoutOverwriting)
        }
    }
} catch {
    fputs("Could not create icon set: \(error.localizedDescription)\n", stderr)
    exit(1)
}
