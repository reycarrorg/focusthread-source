#!/usr/bin/env swift

import AppKit
import Foundation

let destination = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Resources/App/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

struct IconSize {
    let points: Int
    let scale: Int

    var pixels: Int { points * scale }
    var filename: String { "AppIcon-\(points)@\(scale)x.png" }
}
let sizes = [
    IconSize(points: 16, scale: 1), IconSize(points: 16, scale: 2),
    IconSize(points: 32, scale: 1), IconSize(points: 32, scale: 2),
    IconSize(points: 128, scale: 1), IconSize(points: 128, scale: 2),
    IconSize(points: 256, scale: 1), IconSize(points: 256, scale: 2),
    IconSize(points: 512, scale: 1), IconSize(points: 512, scale: 2)
]

func drawIcon(pixels: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }

    bitmap.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

    let canvas = NSRect(x: 0, y: 0, width: pixels, height: pixels)
    NSColor.clear.setFill()
    canvas.fill()

    let inset = CGFloat(pixels) * 0.035
    let tile = canvas.insetBy(dx: inset, dy: inset)
    let background = NSBezierPath(roundedRect: tile, xRadius: CGFloat(pixels) * 0.225, yRadius: CGFloat(pixels) * 0.225)
    background.addClip()
    let gradient = NSGradient(colorsAndLocations:
        (NSColor(calibratedRed: 0.12, green: 0.10, blue: 0.42, alpha: 1), 0),
        (NSColor(calibratedRed: 0.25, green: 0.18, blue: 0.78, alpha: 1), 0.52),
        (NSColor(calibratedRed: 0.55, green: 0.24, blue: 0.68, alpha: 1), 1)
    )!
    gradient.draw(in: tile, angle: 55)

    let glowRect = NSRect(
        x: CGFloat(pixels) * 0.18,
        y: CGFloat(pixels) * 0.22,
        width: CGFloat(pixels) * 0.72,
        height: CGFloat(pixels) * 0.72
    )
    NSColor(calibratedRed: 0.40, green: 0.68, blue: 1, alpha: 0.16).setFill()
    NSBezierPath(ovalIn: glowRect).fill()

    let thread = NSBezierPath()
    thread.move(to: NSPoint(x: CGFloat(pixels) * 0.24, y: CGFloat(pixels) * 0.50))
    thread.curve(
        to: NSPoint(x: CGFloat(pixels) * 0.69, y: CGFloat(pixels) * 0.67),
        controlPoint1: NSPoint(x: CGFloat(pixels) * 0.23, y: CGFloat(pixels) * 0.77),
        controlPoint2: NSPoint(x: CGFloat(pixels) * 0.57, y: CGFloat(pixels) * 0.80)
    )
    thread.curve(
        to: NSPoint(x: CGFloat(pixels) * 0.61, y: CGFloat(pixels) * 0.34),
        controlPoint1: NSPoint(x: CGFloat(pixels) * 0.85, y: CGFloat(pixels) * 0.54),
        controlPoint2: NSPoint(x: CGFloat(pixels) * 0.76, y: CGFloat(pixels) * 0.31)
    )
    thread.curve(
        to: NSPoint(x: CGFloat(pixels) * 0.39, y: CGFloat(pixels) * 0.41),
        controlPoint1: NSPoint(x: CGFloat(pixels) * 0.52, y: CGFloat(pixels) * 0.36),
        controlPoint2: NSPoint(x: CGFloat(pixels) * 0.45, y: CGFloat(pixels) * 0.34)
    )
    thread.lineWidth = max(2, CGFloat(pixels) * 0.065)
    thread.lineCapStyle = .round
    thread.lineJoinStyle = .round
    NSColor(calibratedWhite: 1, alpha: 0.94).setStroke()
    thread.stroke()

    let dotDiameter = CGFloat(pixels) * 0.125
    let dot = NSRect(
        x: CGFloat(pixels) * 0.645,
        y: CGFloat(pixels) * 0.605,
        width: dotDiameter,
        height: dotDiameter
    )
    NSColor(calibratedRed: 1, green: 0.55, blue: 0.33, alpha: 1).setFill()
    NSBezierPath(ovalIn: dot).fill()

    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

for size in sizes {
    let data = try drawIcon(pixels: size.pixels)
    try data.write(to: destination.appendingPathComponent(size.filename), options: .atomic)
}
