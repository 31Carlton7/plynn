import AppKit
import UniformTypeIdentifiers

// Draws Plynn's app icon and every size derived from it.
//
//   swift scripts/make-icon.swift
//
// Writes scripts/AppIcon.icns, the site's icon, favicons and touch icon, and
// docs/assets/icon.png. The mark is the menu bar glyph's three bars as solids:
// a violet front, a lighter top and a deep indigo side, on a dark indigo ground.

func rgb(_ v: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
            blue: CGFloat(v & 0xff) / 255, alpha: 1)
}

let groundTop = rgb(0x1D1B33), groundBottom = rgb(0x0E0D19)
let front = rgb(0x8B76FF), top = rgb(0xBDAEFF), side = rgb(0x4A31D4)

/// The macOS icon outline on the 1024 grid: an 824 pt body whose corners are
/// superellipse quadrants 270 pt long with exponent 2.6, the same shape as
/// the system's own icons.
func squircle(in r: CGRect) -> CGPath {
    let extent = 270 * r.width / 824, n: CGFloat = 2.6
    let corners = [(r.maxX - extent, r.minY + extent, 1.0, -1.0), (r.maxX - extent, r.maxY - extent, 1.0, 1.0),
                   (r.minX + extent, r.maxY - extent, -1.0, 1.0), (r.minX + extent, r.minY + extent, -1.0, -1.0)]
    let path = CGMutablePath()
    for (k, (cx, cy, sx, sy)) in corners.enumerated() {
        for i in 0...90 {
            let f = CGFloat(i) / 90 * .pi / 2
            let t = k % 2 == 0 ? .pi / 2 - f : f
            let point = CGPoint(x: cx + sx * extent * pow(cos(t), 2 / n),
                                y: cy + sy * extent * pow(sin(t), 2 / n))
            k == 0 && i == 0 ? path.move(to: point) : path.addLine(to: point)
        }
    }
    path.closeSubpath()
    return path
}

/// Three capsule bars seen face on, each extruded back along `depthAxis`.
/// Sizes are in bar widths; the whole mark is scaled to fit `size` points.
/// `flat` drops the depth, which turns to mud below 64 px.
func drawBars(_ ctx: CGContext, center: CGPoint, size: CGFloat, flat: Bool) {
    let width: CGFloat = 1.05, gap: CGFloat = 0.78, depth: CGFloat = flat ? 0 : 0.68
    let heights: [CGFloat] = [1.85, 3.2, 1.85]
    let depthAxis = CGVector(dx: cos(CGFloat.pi / 6) * depth, dy: -sin(CGFloat.pi / 6) * depth)

    let tallest = heights.max()!
    let markWidth = 3 * width + 2 * gap + depthAxis.dx, markHeight = tallest - depthAxis.dy
    let scale = size / max(markWidth, markHeight)
    ctx.saveGState()
    ctx.translateBy(x: center.x - markWidth * scale / 2, y: center.y - markHeight * scale / 2 - depthAxis.dy * scale)
    ctx.scaleBy(x: scale, y: scale)

    for (i, h) in heights.enumerated() {
        let bar = CGRect(x: CGFloat(i) * (width + gap), y: (tallest - h) / 2, width: width, height: h)
        let radius = width / 2
        if !flat {
            // Centres of the capsule's two round ends, and the same points at the back.
            let a = CGPoint(x: bar.midX, y: bar.minY + radius), b = CGPoint(x: bar.midX, y: bar.maxY - radius)
            let a2 = CGPoint(x: a.x + depthAxis.dx, y: a.y + depthAxis.dy)
            let b2 = CGPoint(x: b.x + depthAxis.dx, y: b.y + depthAxis.dy)

            // The swept solid is the parallelogram through those centres, widened by the radius.
            let solid = CGMutablePath()
            solid.addLines(between: [a, a2, b2, b])
            solid.closeSubpath()
            ctx.setLineWidth(width)
            ctx.setLineJoin(.round)
            ctx.setFillColor(side)
            ctx.setStrokeColor(side)
            ctx.addPath(solid)
            ctx.drawPath(using: .fillStroke)

            // Everything above the depth line through the top end faces up.
            ctx.saveGState()
            let far: CGFloat = 100
            let up = CGMutablePath()
            up.addLines(between: [CGPoint(x: a.x - depthAxis.dx * far, y: a.y - depthAxis.dy * far),
                                  CGPoint(x: a.x + depthAxis.dx * far, y: a.y + depthAxis.dy * far),
                                  CGPoint(x: a.x + depthAxis.dx * far, y: -far),
                                  CGPoint(x: a.x - depthAxis.dx * far, y: -far)])
            ctx.addPath(up)
            ctx.clip()
            ctx.setFillColor(top)
            ctx.setStrokeColor(top)
            ctx.addPath(solid)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }

        ctx.setFillColor(front)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
    }
    ctx.restoreGState()
}

enum Style {
    case appIcon    // the 1024 icon grid: 100 pt margin and a soft drop shadow
    case favicon    // the outline edge to edge
    case square     // full bleed, for iOS to round itself
}

/// Renders the icon at `px` pixels, drawn on a 1024 pt canvas with y down.
func render(_ style: Style, px: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(px))
    ctx.scaleBy(x: CGFloat(px) / 1024, y: -CGFloat(px) / 1024)

    let body = style == .appIcon ? CGRect(x: 100, y: 100, width: 824, height: 824) : CGRect(x: 0, y: 0, width: 1024, height: 1024)
    let outline = style == .square ? CGPath(rect: body, transform: nil) : squircle(in: body)
    if style == .appIcon {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 12 * CGFloat(px) / 1024), blur: 24 * CGFloat(px) / 1024,
                      color: CGColor(gray: 0, alpha: 0.4))
        ctx.addPath(outline)
        ctx.setFillColor(groundBottom)
        ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.addPath(outline)
    ctx.clip()
    let ground = CGGradient(colorsSpace: nil, colors: [groundTop, groundBottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(ground, start: CGPoint(x: body.midX, y: body.minY), end: CGPoint(x: body.midX, y: body.maxY), options: [])
    let flat = px < 64
    drawBars(ctx, center: CGPoint(x: body.midX, y: body.midY), size: body.width * (flat ? 0.8 : 0.7), flat: flat)
    return ctx.makeImage()!
}

func png(_ image: CGImage) -> Data {
    NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

func write(_ image: CGImage, to path: String) {
    try! png(image).write(to: URL(fileURLWithPath: path))
}

/// A .ico holding PNG frames, which every browser since IE 11 reads.
func ico(_ images: [CGImage]) -> Data {
    var out = Data()
    func u16(_ v: Int) { out.append(contentsOf: [UInt8(v & 0xff), UInt8(v >> 8)]) }
    func u32(_ v: Int) { u16(v & 0xffff); u16(v >> 16) }
    let frames = images.map(png)
    u16(0); u16(1); u16(images.count)
    var offset = 6 + 16 * images.count
    for (image, frame) in zip(images, frames) {
        out.append(UInt8(image.width % 256)); out.append(UInt8(image.height % 256))
        out.append(0); out.append(0); u16(1); u16(32)
        u32(frame.count); u32(offset)
        offset += frame.count
    }
    frames.forEach { out.append($0) }
    return out
}

let fm = FileManager.default
let iconset = NSTemporaryDirectory() + "AppIcon.iconset"
try? fm.removeItem(atPath: iconset)
try! fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)

for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
        write(render(.appIcon, px: pt * scale), to: "\(iconset)/\(name)")
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset, "-o", "scripts/AppIcon.icns"]
try! iconutil.run()
iconutil.waitUntilExit()

let full = render(.appIcon, px: 1024)
write(full, to: "site/assets/icon.png")
write(full, to: "docs/assets/icon.png")

write(render(.favicon, px: 16), to: "site/assets/favicon-16.png")
write(render(.favicon, px: 32), to: "site/assets/favicon-32.png")
try! ico([16, 32, 48].map { render(.favicon, px: $0) }).write(to: URL(fileURLWithPath: "site/favicon.ico"))
write(render(.square, px: 180), to: "site/assets/apple-touch-icon.png")
print("icons written")
