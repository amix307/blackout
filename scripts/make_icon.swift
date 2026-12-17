#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Generates Support/AppIcon.icns and Support/VolumeIcon.icns from vector drawing code.
// Run from the repository root: `swift scripts/make_icon.swift`.
// Optional first argument: path for a 1024x1024 PNG preview.

let fileManager = FileManager.default
let root = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
let supportDir = root.appendingPathComponent("Support", isDirectory: true)
let colorSpace = CGColorSpaceCreateDeviceRGB()

func rgba(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    let red = CGFloat((hex >> 16) & 0xFF) / 255
    let green = CGFloat((hex >> 8) & 0xFF) / 255
    let blue = CGFloat(hex & 0xFF) / 255
    return CGColor(colorSpace: colorSpace, components: [red, green, blue, alpha])!
}

func makeGradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locations)!
}

/// Draws the icon in a 1024x1024 coordinate space with the origin at the bottom left.
func drawIcon(in context: CGContext) {
    let canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    context.clear(canvas)
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.interpolationQuality = .high

    // macOS icon tile: 824x824 rounded square centred on a 1024x1024 canvas.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    // Drop shadow under the tile.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -16), blur: 28, color: rgba(0x000000, 0.38))
    context.addPath(tilePath)
    context.setFillColor(rgba(0x0A0F28))
    context.fillPath()
    context.restoreGState()

    // Tile background.
    context.saveGState()
    context.addPath(tilePath)
    context.clip()

    let background = makeGradient(
        [rgba(0x2C49AE), rgba(0x1A2766), rgba(0x090E24)],
        [0.0, 0.45, 1.0]
    )
    context.drawLinearGradient(
        background,
        start: CGPoint(x: 190, y: 900),
        end: CGPoint(x: 850, y: 130),
        options: []
    )

    let cyanGlow = makeGradient([rgba(0x5FD8FF, 0.55), rgba(0x5FD8FF, 0.0)], [0.0, 1.0])
    context.drawRadialGradient(
        cyanGlow,
        startCenter: CGPoint(x: 300, y: 850), startRadius: 0,
        endCenter: CGPoint(x: 300, y: 850), endRadius: 520,
        options: []
    )

    let violetGlow = makeGradient([rgba(0x8B5CF6, 0.45), rgba(0x8B5CF6, 0.0)], [0.0, 1.0])
    context.drawRadialGradient(
        violetGlow,
        startCenter: CGPoint(x: 800, y: 200), startRadius: 0,
        endCenter: CGPoint(x: 800, y: 200), endRadius: 480,
        options: []
    )

    let sheen = makeGradient([rgba(0xFFFFFF, 0.17), rgba(0xFFFFFF, 0.0)], [0.0, 1.0])
    context.drawLinearGradient(
        sheen,
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 650),
        options: []
    )

    // MARK: Monitor stand

    let metalTop = rgba(0xF8FAFF)
    let metalBottom = rgba(0xAFBFE4)
    let metalGradient = makeGradient([metalTop, metalBottom], [0.0, 1.0])

    // Base
    let baseRect = CGRect(x: 350, y: 205, width: 324, height: 48)
    let basePath = CGPath(roundedRect: baseRect, cornerWidth: 22, cornerHeight: 22, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: rgba(0x000000, 0.30))
    context.addPath(basePath)
    context.setFillColor(metalBottom)
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(basePath)
    context.clip()
    context.drawLinearGradient(
        metalGradient,
        start: CGPoint(x: 512, y: baseRect.maxY),
        end: CGPoint(x: 512, y: baseRect.minY),
        options: []
    )
    context.restoreGState()

    // Neck
    let neckRect = CGRect(x: 462, y: 232, width: 100, height: 96)
    let neckPath = CGPath(roundedRect: neckRect, cornerWidth: 20, cornerHeight: 20, transform: nil)
    context.saveGState()
    context.addPath(neckPath)
    context.clip()
    context.drawLinearGradient(
        metalGradient,
        start: CGPoint(x: 512, y: neckRect.maxY),
        end: CGPoint(x: 512, y: neckRect.minY),
        options: []
    )
    context.restoreGState()

    // MARK: Monitor body

    let bodyRect = CGRect(x: 194, y: 316, width: 636, height: 436)
    let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: 54, cornerHeight: 54, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: rgba(0x000000, 0.42))
    context.addPath(bodyPath)
    context.setFillColor(metalBottom)
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    let bodyGradient = makeGradient(
        [rgba(0xFFFFFF), rgba(0xDEE7F9), rgba(0xACBCE1)],
        [0.0, 0.45, 1.0]
    )
    context.drawLinearGradient(
        bodyGradient,
        start: CGPoint(x: 512, y: bodyRect.maxY),
        end: CGPoint(x: 512, y: bodyRect.minY),
        options: []
    )
    context.restoreGState()

    // Screen
    let screenRect = bodyRect.insetBy(dx: 32, dy: 32)
    let screenPath = CGPath(roundedRect: screenRect, cornerWidth: 28, cornerHeight: 28, transform: nil)
    context.saveGState()
    context.addPath(screenPath)
    context.clip()

    let screenGradient = makeGradient(
        [rgba(0x050915), rgba(0x0D1630), rgba(0x17274D)],
        [0.0, 0.55, 1.0]
    )
    context.drawLinearGradient(
        screenGradient,
        start: CGPoint(x: 512, y: screenRect.maxY),
        end: CGPoint(x: 512, y: screenRect.minY),
        options: []
    )

    // Glass reflection in the upper-left corner of the screen.
    let reflection = CGMutablePath()
    reflection.move(to: CGPoint(x: screenRect.minX, y: screenRect.maxY))
    reflection.addLine(to: CGPoint(x: screenRect.minX + 250, y: screenRect.maxY))
    reflection.addLine(to: CGPoint(x: screenRect.minX, y: screenRect.maxY - 245))
    reflection.closeSubpath()
    context.addPath(reflection)
    context.setFillColor(rgba(0xFFFFFF, 0.065))
    context.fillPath()

    // Faint inner edge highlight.
    context.addPath(screenPath)
    context.setStrokeColor(rgba(0x9FC4FF, 0.16))
    context.setLineWidth(4)
    context.strokePath()
    context.restoreGState()

    // MARK: Power glyph

    let center = CGPoint(x: screenRect.midX, y: screenRect.midY)
    let ringRadius: CGFloat = 86
    let gap = CGFloat(39) * .pi / 180
    let ring = CGMutablePath()
    ring.addArc(
        center: center,
        radius: ringRadius,
        startAngle: .pi / 2 + gap,
        endAngle: .pi / 2 - gap + 2 * .pi,
        clockwise: false
    )

    let barStart = CGPoint(x: center.x, y: center.y + ringRadius + 28)
    let barEnd = CGPoint(x: center.x, y: center.y + 20)

    // Glow pass.
    context.saveGState()
    context.setShadow(offset: .zero, blur: 26, color: rgba(0x64EBFF, 0.95))
    context.setStrokeColor(rgba(0x7DF3DD))
    context.setLineWidth(40)
    context.setLineCap(.round)
    context.addPath(ring)
    context.strokePath()
    context.move(to: barStart)
    context.addLine(to: barEnd)
    context.strokePath()
    context.restoreGState()

    // Crisp glyph pass.
    context.saveGState()
    context.setLineCap(.round)
    context.setLineWidth(40)
    context.setStrokeColor(rgba(0x8FF7DF))
    context.addPath(ring)
    context.strokePath()
    context.setStrokeColor(rgba(0xA9FBEA))
    context.move(to: barStart)
    context.addLine(to: barEnd)
    context.strokePath()
    context.restoreGState()

    // Inner rim on the tile.
    context.saveGState()
    context.addPath(tilePath)
    context.setStrokeColor(rgba(0xFFFFFF, 0.16))
    context.setLineWidth(3)
    context.strokePath()
    context.restoreGState()
}

func renderPNG(pixels: Int, to url: URL) {
    guard let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Cannot create bitmap context")
    }
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    drawIcon(in: context)
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Cannot create PNG destination")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Cannot write \(url.path)")
    }
}

// MARK: - Icon set

let iconset = fileManager.temporaryDirectory.appendingPathComponent("Blackout-\(UUID().uuidString).iconset", isDirectory: true)
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: iconset) }

let entries: [(String, Int)] = [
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

for (name, pixels) in entries {
    renderPNG(pixels: pixels, to: iconset.appendingPathComponent(name))
}

func run(_ tool: String, _ arguments: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    try! process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        fatalError("\(tool) failed with status \(process.terminationStatus)")
    }
}

let appIcon = supportDir.appendingPathComponent("AppIcon.icns")
let volumeIcon = supportDir.appendingPathComponent("VolumeIcon.icns")
run("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", appIcon.path])
if fileManager.fileExists(atPath: volumeIcon.path) {
    try fileManager.removeItem(at: volumeIcon)
}
try fileManager.copyItem(at: appIcon, to: volumeIcon)

func drawDmgBackground(in context: CGContext) {
    let width: CGFloat = 660
    let height: CGFloat = 420
    context.clear(CGRect(x: 0, y: 0, width: width, height: height))
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.interpolationQuality = .high

    let background = makeGradient(
        [rgba(0x263C90), rgba(0x131C48), rgba(0x080C1E)],
        [0.0, 0.5, 1.0]
    )
    context.drawLinearGradient(
        background,
        start: CGPoint(x: 0, y: height),
        end: CGPoint(x: width, y: 0),
        options: []
    )

    let cyanGlow = makeGradient([rgba(0x5FD8FF, 0.34), rgba(0x5FD8FF, 0.0)], [0.0, 1.0])
    context.drawRadialGradient(
        cyanGlow,
        startCenter: CGPoint(x: 90, y: height - 60), startRadius: 0,
        endCenter: CGPoint(x: 90, y: height - 60), endRadius: 360,
        options: []
    )

    let violetGlow = makeGradient([rgba(0x8B5CF6, 0.32), rgba(0x8B5CF6, 0.0)], [0.0, 1.0])
    context.drawRadialGradient(
        violetGlow,
        startCenter: CGPoint(x: width - 80, y: 60), startRadius: 0,
        endCenter: CGPoint(x: width - 80, y: 60), endRadius: 340,
        options: []
    )

    // Arrow between the app icon and the Applications shortcut.
    let arrowY = height - 190
    context.saveGState()
    context.setShadow(offset: .zero, blur: 12, color: rgba(0x64EBFF, 0.55))
    context.setStrokeColor(rgba(0x8FF7DF, 0.95))
    context.setLineWidth(6)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: CGPoint(x: 286, y: arrowY))
    context.addLine(to: CGPoint(x: 386, y: arrowY))
    context.strokePath()
    context.move(to: CGPoint(x: 366, y: arrowY + 21))
    context.addLine(to: CGPoint(x: 388, y: arrowY))
    context.addLine(to: CGPoint(x: 366, y: arrowY - 21))
    context.strokePath()
    context.restoreGState()

    // Labels.
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)

    let title = NSAttributedString(string: "Blackout", attributes: [
        .font: NSFont.systemFont(ofSize: 27, weight: .semibold),
        .foregroundColor: NSColor(calibratedRed: 1, green: 1, blue: 1, alpha: 0.92),
        .kern: 0.4
    ])
    let titleSize = title.size()
    title.draw(at: NSPoint(x: (width - titleSize.width) / 2, y: height - 42 - titleSize.height))

    let caption = NSAttributedString(string: "Drag Blackout to Applications", attributes: [
        .font: NSFont.systemFont(ofSize: 15, weight: .medium),
        .foregroundColor: NSColor(calibratedRed: 0.82, green: 0.88, blue: 1.0, alpha: 0.78)
    ])
    let captionSize = caption.size()
    caption.draw(at: NSPoint(x: (width - captionSize.width) / 2, y: 40))

    NSGraphicsContext.restoreGraphicsState()
}

func renderBackground(to url: URL) {
    guard let context = CGContext(
        data: nil,
        width: 660,
        height: 420,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Cannot create bitmap context")
    }
    drawDmgBackground(in: context)
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Cannot create PNG destination")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Cannot write \(url.path)")
    }
}

if CommandLine.arguments.count > 1 {
    let preview = URL(fileURLWithPath: CommandLine.arguments[1])
    renderPNG(pixels: 1024, to: preview)
    print("Preview: \(preview.path)")
}
print("Generated \(appIcon.path)")
print("Generated \(volumeIcon.path)")

let iconPNG = supportDir.appendingPathComponent("AppIcon-1024.png")
renderPNG(pixels: 1024, to: iconPNG)
print("Generated \(iconPNG.path)")

let backgroundPNG = supportDir.appendingPathComponent("DmgBackground.png")
renderBackground(to: backgroundPNG)
print("Generated \(backgroundPNG.path)")
