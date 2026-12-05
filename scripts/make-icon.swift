#!/usr/bin/env swift
// Draws SoundBar's app icon and writes every size macOS needs into the
// asset catalog. Run from the repo root after changing the design:
//
//     swift scripts/make-icon.swift
//
// Design: white equalizer bars on an indigo → teal tile, following the macOS
// icon grid (824 pt tile with a 185 pt corner radius on a 1024 pt canvas,
// soft drop shadow). Drawn with plain Core Graphics, no SF Symbols (Apple's
// license doesn't allow them in app icons).

import AppKit

let outputDir = URL(fileURLWithPath: "SoundBar/Assets.xcassets/AppIcon.appiconset")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Renders the icon at `pixels` × `pixels`. Everything is laid out on a
/// 1024-unit canvas and scaled, so each size is drawn sharp (not downsampled).
func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)

    // Tile (Core Graphics origin is bottom-left).
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Drop shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    ctx.addPath(tilePath)
    ctx.setFillColor(color(0x3A2FB8))
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient fill: indigo (top-left) → teal (bottom-right).
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [color(0x5B3FD9), color(0x2F6FE0), color(0x16B3B0)] as CFArray,
                              locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: tile.minX, y: tile.maxY),
                           end: CGPoint(x: tile.maxX, y: tile.minY), options: [])

    // Soft light from the top: makes the tile feel less flat.
    let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(glow, start: CGPoint(x: 0, y: tile.maxY),
                           end: CGPoint(x: 0, y: tile.midY), options: [])

    // Equalizer bars, symmetric around the centre.
    let heights: [CGFloat] = [0.34, 0.62, 1.0, 0.70, 0.40]
    let barWidth: CGFloat = 78, gap: CGFloat = 46, maxHeight: CGFloat = 470
    let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
    var x = 512 - totalWidth / 2
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0x0B1A4A, 0.30))
    for h in heights {
        let height = maxHeight * h
        let bar = CGRect(x: x, y: 512 - height / 2, width: barWidth, height: height)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
        ctx.setFillColor(color(0xFFFFFF, 0.96))
        ctx.fillPath()
        x += barWidth + gap
    }
    ctx.restoreGState()

    return rep.representation(using: .png, properties: [:])!
}

// macOS needs 16, 32, 128, 256 and 512 pt, each at 1x and 2x.
var images: [[String: String]] = []
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = "icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"
        try render(pixels: points * factor).write(to: outputDir.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(factor)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: outputDir.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) icons to \(outputDir.path)")
