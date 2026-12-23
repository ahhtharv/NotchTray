import AppKit
import CoreGraphics
import Foundation

// Generates Resources/AppIcon.icns — a sleek macOS squircle depicting a black notch tray
// with crisp stacked cards glowing softly inside.

let fileManager = FileManager.default
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootDir = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputICNS = rootDir.appendingPathComponent("Resources/AppIcon.icns")
let iconsetDir = fileManager.temporaryDirectory.appendingPathComponent("NotchTray.iconset", isDirectory: true)

try? fileManager.removeItem(at: iconsetDir)
try fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
try fileManager.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)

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

    // macOS standard squircle padding inside 1024 canvas.
    let pad = s * 0.095
    let bodyRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let cornerRadius = bodyRect.width * 0.225
    let squircle = NSBezierPath(roundedRect: bodyRect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Subtle outer drop shadow (skipped on tiny sizes).
    if pixelSize >= 64 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.032, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        NSColor(calibratedWhite: 0.08, alpha: 1).setFill()
        squircle.fill()
        ctx.restoreGState()
    }

    // Clip to squircle for inner artwork.
    ctx.saveGState()
    squircle.addClip()

    // Background obsidian-to-deep-indigo gradient.
    let bgGradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.22, alpha: 1.0),
        NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.09, alpha: 1.0)
    ])!
    bgGradient.draw(in: bodyRect, angle: -90)

    // Soft blue radial glow under the notch.
    if let glow = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(calibratedRed: 0.22, green: 0.56, blue: 1.0, alpha: 0.34).cgColor,
            NSColor(calibratedRed: 0.22, green: 0.56, blue: 1.0, alpha: 0.0).cgColor
        ] as CFArray,
        locations: [0.0, 1.0]
    ) {
        let center = CGPoint(x: bodyRect.midX, y: bodyRect.midY + bodyRect.height * 0.06)
        ctx.drawRadialGradient(
            glow,
            startCenter: center, startRadius: 0,
            endCenter: center, endRadius: bodyRect.width * 0.46,
            options: []
        )
    }

    // Subtle bright top menu-bar strip to make the pitch-black notch silhouette pop.
    let menuBarH = bodyRect.height * 0.115
    let menuBarRect = CGRect(x: bodyRect.minX, y: bodyRect.maxY - menuBarH, width: bodyRect.width, height: menuBarH)
    let menuGrad = NSGradient(colors: [
        NSColor(calibratedWhite: 1.0, alpha: 0.16),
        NSColor(calibratedWhite: 1.0, alpha: 0.05)
    ])!
    menuGrad.draw(in: menuBarRect, angle: -90)

    // Pitch-black MacBook notch extension curving seamlessly from the top edge.
    let notchW = bodyRect.width * 0.72
    let notchH = bodyRect.height * 0.66
    let notchLeft = bodyRect.midX - notchW / 2
    let notchRight = bodyRect.midX + notchW / 2
    let notchTop = bodyRect.maxY + 2
    let notchBottom = bodyRect.maxY - notchH
    let earR = bodyRect.width * 0.065
    let bottomR = bodyRect.width * 0.11

    let notchPath = NSBezierPath()
    notchPath.move(to: CGPoint(x: notchLeft - earR, y: notchTop))
    notchPath.line(to: CGPoint(x: notchRight + earR, y: notchTop))
    notchPath.curve(
        to: CGPoint(x: notchRight, y: notchTop - earR),
        controlPoint1: CGPoint(x: notchRight, y: notchTop),
        controlPoint2: CGPoint(x: notchRight, y: notchTop - earR * 0.35)
    )
    notchPath.line(to: CGPoint(x: notchRight, y: notchBottom + bottomR))
    notchPath.curve(
        to: CGPoint(x: notchRight - bottomR, y: notchBottom),
        controlPoint1: CGPoint(x: notchRight, y: notchBottom + bottomR * 0.35),
        controlPoint2: CGPoint(x: notchRight - bottomR * 0.35, y: notchBottom)
    )
    notchPath.line(to: CGPoint(x: notchLeft + bottomR, y: notchBottom))
    notchPath.curve(
        to: CGPoint(x: notchLeft, y: notchBottom + bottomR),
        controlPoint1: CGPoint(x: notchLeft + bottomR * 0.35, y: notchBottom),
        controlPoint2: CGPoint(x: notchLeft, y: notchBottom + bottomR * 0.35)
    )
    notchPath.line(to: CGPoint(x: notchLeft, y: notchTop - earR))
    notchPath.curve(
        to: CGPoint(x: notchLeft - earR, y: notchTop),
        controlPoint1: CGPoint(x: notchLeft, y: notchTop - earR * 0.35),
        controlPoint2: CGPoint(x: notchLeft, y: notchTop)
    )
    notchPath.close()

    NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.03, alpha: 1.0).setFill()
    notchPath.fill()

    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    notchPath.lineWidth = max(1, s * 0.004)
    notchPath.stroke()

    // Crisp camera pill indicator inside the top bezel area.
    let camR = bodyRect.width * 0.024
    let camRect = CGRect(x: bodyRect.midX - camR, y: bodyRect.maxY - menuBarH * 0.62 - camR, width: camR * 2, height: camR * 2)
    NSColor(calibratedRed: 0.16, green: 0.22, blue: 0.32, alpha: 0.9).setFill()
    NSBezierPath(ovalIn: camRect).fill()

    // Fanned stack of 3 crisp file cards inside the notch pocket.
    let cardCenter = CGPoint(x: bodyRect.midX, y: notchBottom + notchH * 0.44)
    let cardW = bodyRect.width * 0.26
    let cardH = bodyRect.height * 0.31
    let cardR = bodyRect.width * 0.038

    let cards: [(angle: CGFloat, dx: CGFloat, dy: CGFloat, c1: NSColor, c2: NSColor)] = [
        (13, -cardW * 0.34, -cardH * 0.06,
         NSColor(calibratedRed: 0.25, green: 0.60, blue: 1.0, alpha: 0.92),
         NSColor(calibratedRed: 0.12, green: 0.39, blue: 0.88, alpha: 0.92)),
        (-10, cardW * 0.32, -cardH * 0.04,
         NSColor(calibratedRed: 0.40, green: 0.78, blue: 0.98, alpha: 0.94),
         NSColor(calibratedRed: 0.18, green: 0.54, blue: 0.92, alpha: 0.94)),
        (0, 0, cardH * 0.04,
         NSColor(calibratedWhite: 0.99, alpha: 1.0),
         NSColor(calibratedRed: 0.88, green: 0.93, blue: 0.99, alpha: 1.0))
    ]

    for (idx, spec) in cards.enumerated() {
        ctx.saveGState()
        ctx.translateBy(x: cardCenter.x + spec.dx, y: cardCenter.y + spec.dy)
        ctx.rotate(by: spec.angle * .pi / 180)

        let r = CGRect(x: -cardW / 2, y: -cardH / 2, width: cardW, height: cardH)
        let p = NSBezierPath(roundedRect: r, xRadius: cardR, yRadius: cardR)

        if pixelSize >= 64 {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.022, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            NSColor.white.setFill()
            p.fill()
            ctx.restoreGState()
        }

        NSGradient(colors: [spec.c1, spec.c2])!.draw(in: p, angle: -90)

        // Subtle document lines on the front card.
        if idx == 2 && pixelSize >= 64 {
            let lineColor = NSColor(calibratedRed: 0.22, green: 0.48, blue: 0.88, alpha: 0.65)
            lineColor.setFill()
            let lx = r.minX + cardW * 0.20
            let lineH = max(2, cardH * 0.068)
            for (li, wf) in [0.60, 0.46, 0.54].enumerated() {
                let ly = r.midY + cardH * (0.14 - CGFloat(li) * 0.16)
                NSBezierPath(
                    roundedRect: CGRect(x: lx, y: ly, width: cardW * CGFloat(wf), height: lineH),
                    xRadius: lineH / 2, yRadius: lineH / 2
                ).fill()
            }
        }
        ctx.restoreGState()
    }

    // Inner subtle tray bottom lip bar.
    let lipW = notchW * 0.44
    let lipH = max(2, s * 0.016)
    let lipRect = CGRect(x: bodyRect.midX - lipW / 2, y: notchBottom + bodyRect.height * 0.055, width: lipW, height: lipH)
    NSColor(calibratedWhite: 1.0, alpha: 0.30).setFill()
    NSBezierPath(roundedRect: lipRect, xRadius: lipH / 2, yRadius: lipH / 2).fill()

    ctx.restoreGState()

    // Crisp inner hairline rim around the squircle.
    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    squircle.lineWidth = max(1, s * 0.004)
    squircle.stroke()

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
