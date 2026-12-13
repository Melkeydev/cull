// Draws Cull's logo and writes Support/AppIcon.icns and Support/logo.png.
// Run from the repository root: swift scripts/make-icon.swift
//
// The mark is an app tile, lit like an ember, breaking into dust along its trailing edge: what
// Cull shows happening to an app nobody opens.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func mix(_ a: Int, _ b: Int, _ amount: CGFloat, alpha: CGFloat) -> CGColor {
    func channel(_ shift: Int) -> CGFloat {
        let from = CGFloat(a >> shift & 0xFF), to = CGFloat(b >> shift & 0xFF)
        return (from + (to - from) * amount) / 255
    }
    return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: alpha)
}

/// The logo, `pixels` on a side. `isIcon` adds the dark tile macOS app icons sit on; without it
/// the mark is drawn alone on a clear background.
func draw(pixels: Int, isIcon: Bool) -> CGImage {
    let size = CGFloat(pixels)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Top-left origin, like the screen.
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: 1, y: -1)

    // macOS icons leave a margin around a rounded tile.
    let body = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 100 / 1024, dy: size * 100 / 1024)
    let tile = CGPath(roundedRect: body, cornerWidth: body.width * 0.225, cornerHeight: body.width * 0.225, transform: nil)
    if isIcon {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -size * 0.012), blur: size * 0.03, color: color(0x000000, 0.45))
        context.addPath(tile)
        context.setFillColor(color(0x120D1A))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(tile)
        context.clip()
        let night = CGGradient(colorsSpace: space, colors: [color(0x2A1D3A), color(0x0C0911)] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(night, start: CGPoint(x: 0, y: body.minY), end: CGPoint(x: 0, y: body.maxY), options: [])
        let warmth = CGGradient(colorsSpace: space, colors: [color(0xFF6A3D, 0.34), color(0xFF6A3D, 0)] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(
            warmth, startCenter: body.origin, startRadius: 0, endCenter: body.origin, endRadius: body.width * 0.95, options: [])
    }

    // The app: a smaller tile, left of centre, so its dust has somewhere to go.
    let side = body.width * (isIcon ? 0.47 : 0.56)
    let app = CGRect(
        x: body.minX + body.width * (isIcon ? 0.175 : 0.06), y: body.midY - side / 2, width: side, height: side)
    let shape = CGPath(roundedRect: app, cornerWidth: side * 0.235, cornerHeight: side * 0.235, transform: nil)
    let count = pixels <= 64 ? 6 : 13
    let cell = side / CGFloat(count)
    var random = Seeded(state: 0xC0FFEE)

    let standing = CGMutablePath()
    var specks: [(rect: CGRect, color: CGColor)] = []
    for row in 0..<count {
        for column in 0..<count {
            let home = CGRect(x: app.minX + CGFloat(column) * cell, y: app.minY + CGFloat(row) * cell, width: cell, height: cell)
            let across = (CGFloat(column) + 0.5) / CGFloat(count), down = (CGFloat(row) + 0.5) / CGFloat(count)
            // The trailing edge lets go first, the top a little before the bottom.
            let order = 1 - (0.8 * across + 0.2 * (1 - down)) + .random(in: -0.13...0.13, using: &random)
            let drift = CGFloat.random(in: 0.55...1.45, using: &random)
            let lift = CGFloat.random(in: -0.5...0.22, using: &random)
            let loose = 0.37 - order
            guard loose > 0 else {
                standing.addRect(home.insetBy(dx: -0.4, dy: -0.4))
                continue
            }
            guard shape.contains(CGPoint(x: home.midX, y: home.midY)) else { continue }
            // Loose dust shrinks, fades and runs hotter the further it gets.
            let fade = max(0, 1 - loose / 0.6)
            let speck = cell * (0.26 + 0.58 * fade)
            specks.append((
                CGRect(
                    x: home.midX + side * (0.07 + 1.15 * pow(loose, 1.25)) * drift - speck / 2,
                    y: home.midY + side * loose * lift - speck / 2, width: speck, height: speck),
                mix(0xFF8A4C, 0xF0406A, min(1, loose * 1.9), alpha: 0.18 + 0.82 * fade)))
        }
    }

    // The glow the app gives off.
    let glow = CGGradient(colorsSpace: space, colors: [color(0xFF6A3D, isIcon ? 0.42 : 0), color(0xFF6A3D, 0)] as CFArray, locations: [0, 1])!
    let heart = CGPoint(x: app.minX + side * 0.42, y: app.midY)
    context.drawRadialGradient(glow, startCenter: heart, startRadius: 0, endCenter: heart, endRadius: side * 1.05, options: [])

    context.saveGState()
    context.addPath(standing)
    context.clip()
    context.addPath(shape)
    context.clip()
    let ember = CGGradient(colorsSpace: space, colors: [color(0xFFD27A), color(0xFF7A45), color(0xF0507A)] as CFArray, locations: [0, 0.62, 1])!
    context.drawLinearGradient(
        ember, start: CGPoint(x: app.minX, y: app.minY), end: CGPoint(x: app.maxX + side * 0.2, y: app.maxY), options: [.drawsAfterEndLocation])
    // A soft light across the top, as on a real app tile.
    let sheen = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.28), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(sheen, start: CGPoint(x: 0, y: app.minY), end: CGPoint(x: 0, y: app.midY), options: [])
    context.restoreGState()

    for speck in specks {
        context.setFillColor(speck.color)
        context.addPath(CGPath(
            roundedRect: speck.rect, cornerWidth: speck.rect.width * 0.22, cornerHeight: speck.rect.width * 0.22, transform: nil))
        context.fillPath()
    }
    if isIcon {
        context.restoreGState()
        // A hairline of light on the tile's edge.
        context.addPath(tile)
        context.setStrokeColor(color(0xFFFFFF, 0.1))
        context.setLineWidth(max(1, size / 512))
        context.strokePath()
    }
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

let support = URL(filePath: "Support")
let iconset = FileManager.default.temporaryDirectory.appending(path: "Cull-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    write(draw(pixels: points, isIcon: true), to: iconset.appending(path: "icon_\(points)x\(points).png"))
    write(draw(pixels: points * 2, isIcon: true), to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", support.appending(path: "AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)

write(draw(pixels: 1024, isIcon: true), to: support.appending(path: "logo.png"))
write(draw(pixels: 1024, isIcon: false), to: support.appending(path: "logo-mark.png"))
print("Wrote Support/AppIcon.icns, Support/logo.png and Support/logo-mark.png")
