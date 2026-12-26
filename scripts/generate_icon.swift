import AppKit
import CoreGraphics
import Foundation

// Generates Resources/AppIcon.icns — Hybrid C ("Brushed MacBook Aluminum"):
// cool silver-aluminum squircle, seamless pitch-black MacBook notch with curved
// concave ears, soft blue pocket glow, and three cascading titanium cards with
// a single centered Mac-blue accent bar.

let fileManager = FileManager.default
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootDir = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputICNS = rootDir.appendingPathComponent("Resources/AppIcon.icns")
let iconsetDir = fileManager.temporaryDirectory.appendingPathComponent("NotchDrawer.iconset", isDirectory: true)

try? fileManager.removeItem(at: iconsetDir)
try fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
try fileManager.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)

let k: CGFloat = 0.55228475

func makeSquircle(in rect: CGRect, radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func makeNotchPath(bodyRect: CGRect, widthRatio: CGFloat, heightRatio: CGFloat, earRatio: CGFloat, bottomRatio: CGFloat) -> NSBezierPath {
    let w = bodyRect.width * widthRatio
    let h = bodyRect.height * heightRatio
    let left = bodyRect.midX - w / 2
    let right = bodyRect.midX + w / 2
    let top = bodyRect.maxY + max(2, bodyRect.height * 0.01)
    let bottom = bodyRect.maxY - h
    let ear = bodyRect.width * earRatio
    let br = bodyRect.width * bottomRatio

    let p = NSBezierPath()
    p.move(to: CGPoint(x: left - ear, y: top))
    p.line(to: CGPoint(x: right + ear, y: top))
    p.curve(
        to: CGPoint(x: right, y: top - ear),
        controlPoint1: CGPoint(x: right + ear * (1 - k), y: top),
        controlPoint2: CGPoint(x: right, y: top - ear * (1 - k))
    )
    p.line(to: CGPoint(x: right, y: bottom + br))
    p.curve(
        to: CGPoint(x: right - br, y: bottom),
        controlPoint1: CGPoint(x: right, y: bottom + br * (1 - k)),
        controlPoint2: CGPoint(x: right - br * (1 - k), y: bottom)
    )
    p.line(to: CGPoint(x: left + br, y: bottom))
    p.curve(
        to: CGPoint(x: left, y: bottom + br),
        controlPoint1: CGPoint(x: left + br * (1 - k), y: bottom),
        controlPoint2: CGPoint(x: left, y: bottom + br * (1 - k))
    )
    p.line(to: CGPoint(x: left, y: top - ear))
    p.curve(
        to: CGPoint(x: left - ear, y: top),
        controlPoint1: CGPoint(x: left, y: top - ear * (1 - k)),
        controlPoint2: CGPoint(x: left - ear * (1 - k), y: top)
    )
    p.close()
    return p
}

func strokeRim(rect: CGRect, radius: CGFloat, color: NSColor, width: CGFloat) {
    let rim = makeSquircle(in: rect.insetBy(dx: width / 2, dy: width / 2), radius: max(1, radius - width / 2))
    color.setStroke()
    rim.lineWidth = width
    rim.stroke()
}

func drawIcon(pixelSize: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    let s = CGFloat(pixelSize)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS standard squircle padding inside the canvas.
    let pad = s * 0.095
    let r = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let cornerR = r.width * 0.225
    let squircle = makeSquircle(in: r, radius: cornerR)

    // Soft outer macOS drop shadow (skipped on tiny sizes).
    if pixelSize >= 64 {
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.014),
            blur: s * 0.030,
            color: NSColor.black.withAlphaComponent(0.28).cgColor
        )
        NSColor.black.setFill()
        squircle.fill()
        ctx.restoreGState()
    }

    ctx.saveGState()
    squircle.addClip()

    // Brushed MacBook silver-aluminum background gradient.
    NSGradient(colors: [
        NSColor(srgbRed: 0.925, green: 0.941, blue: 0.965, alpha: 1.0),
        NSColor(srgbRed: 0.812, green: 0.843, blue: 0.898, alpha: 1.0)
    ])!.draw(in: r, angle: -90)

    // Subtle lower-center studio lift for anodized aluminum depth.
    if let lift = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor.white.withAlphaComponent(0.36).cgColor,
            NSColor.white.withAlphaComponent(0.0).cgColor
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        let center = CGPoint(x: r.midX, y: r.minY + r.height * 0.18)
        ctx.drawRadialGradient(
            lift,
            startCenter: center, startRadius: 0,
            endCenter: center, endRadius: r.width * 0.56,
            options: []
        )
    }

    // Outer dark hairline and inner white specular rim drawn UNDER the notch
    // so the top notch opening stays completely seamless.
    let outerW = max(0.75, s * 0.00293)
    let innerW = max(0.6, s * 0.00234)
    strokeRim(rect: r, radius: cornerR, color: NSColor(white: 0.0, alpha: 0.13), width: outerW)
    strokeRim(rect: r.insetBy(dx: outerW, dy: outerW), radius: cornerR - outerW, color: NSColor(white: 1.0, alpha: 0.76), width: innerW)

    // Pitch-black MacBook notch with smooth concave ears.
    let notchH: CGFloat = 0.61
    let notch = makeNotchPath(bodyRect: r, widthRatio: 0.72, heightRatio: notchH, earRatio: 0.085, bottomRatio: 0.145)
    if pixelSize >= 64 {
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.018),
            blur: s * 0.040,
            color: NSColor(srgbRed: 0.08, green: 0.10, blue: 0.16, alpha: 0.28).cgColor
        )
        NSColor(srgbRed: 0.025, green: 0.028, blue: 0.036, alpha: 1.0).setFill()
        notch.fill()
        ctx.restoreGState()
    } else {
        NSColor(srgbRed: 0.025, green: 0.028, blue: 0.036, alpha: 1.0).setFill()
        notch.fill()
    }

    // Clip inside notch for the matte cavity gradient, ambient glow, and cards.
    ctx.saveGState()
    notch.addClip()

    NSGradient(colors: [
        NSColor(srgbRed: 0.015, green: 0.017, blue: 0.023, alpha: 1.0),
        NSColor(srgbRed: 0.045, green: 0.052, blue: 0.068, alpha: 1.0)
    ])!.draw(in: notch.bounds, angle: -90)

    let nb = r.maxY - r.height * notchH

    // Subtle soft blue ambient pocket glow behind the cards.
    if let glow = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(srgbRed: 0.24, green: 0.56, blue: 1.0, alpha: 0.19).cgColor,
            NSColor(srgbRed: 0.24, green: 0.56, blue: 1.0, alpha: 0.0).cgColor
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        let center = CGPoint(x: r.midX, y: nb + r.height * 0.22)
        ctx.drawRadialGradient(
            glow,
            startCenter: center, startRadius: 0,
            endCenter: center, endRadius: r.width * 0.42,
            options: []
        )
    }

    // Three cascading titanium cards with centered Mac-blue accent bar on front.
    let specs: [(w: CGFloat, h: CGFloat, y: CGFloat, cTop: NSColor, cBot: NSColor, accent: Bool)] = [
        (0.40, 0.25, nb + r.height * 0.245,
         NSColor(srgbRed: 0.29, green: 0.32, blue: 0.38, alpha: 1.0),
         NSColor(srgbRed: 0.18, green: 0.20, blue: 0.25, alpha: 1.0), false),
        (0.48, 0.255, nb + r.height * 0.160,
         NSColor(srgbRed: 0.66, green: 0.71, blue: 0.79, alpha: 1.0),
         NSColor(srgbRed: 0.49, green: 0.54, blue: 0.62, alpha: 1.0), false),
        (0.56, 0.265, nb + r.height * 0.072,
         NSColor(srgbRed: 0.99, green: 0.995, blue: 1.0, alpha: 1.0),
         NSColor(srgbRed: 0.875, green: 0.905, blue: 0.95, alpha: 1.0), true)
    ]

    for sp in specs {
        let cw = r.width * sp.w
        let ch = r.height * sp.h
        let rect = CGRect(x: r.midX - cw / 2, y: sp.y, width: cw, height: ch)
        let path = NSBezierPath(roundedRect: rect, xRadius: r.width * 0.044, yRadius: r.width * 0.044)

        if pixelSize >= 64 {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -s * 0.009),
                blur: s * 0.022,
                color: NSColor.black.withAlphaComponent(0.55).cgColor
            )
            NSColor.black.setFill()
            path.fill()
            ctx.restoreGState()
        }

        NSGradient(colors: [sp.cTop, sp.cBot])!.draw(in: path, angle: -90)

        if sp.accent && pixelSize >= 32 {
            let aw = cw * 0.32
            let ah = max(1.2, r.height * 0.0155)
            let aRect = CGRect(x: r.midX - aw / 2, y: rect.maxY - r.height * 0.056, width: aw, height: ah)
            NSColor(srgbRed: 0.149, green: 0.502, blue: 0.988, alpha: 1.0).setFill()
            NSBezierPath(roundedRect: aRect, xRadius: ah / 2, yRadius: ah / 2).fill()
        }
    }

    ctx.restoreGState()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(name: String, size: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    let data = drawIcon(pixelSize: spec.size)
    try data.write(to: iconsetDir.appendingPathComponent(spec.name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", "-o", outputICNS.path, iconsetDir.path]
try proc.run()
proc.waitUntilExit()
try? fileManager.removeItem(at: iconsetDir)

guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated icon: \(outputICNS.path)")
