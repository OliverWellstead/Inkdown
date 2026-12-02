#!/usr/bin/env swift
import AppKit
import Foundation

func hexColor(_ hex: String) -> NSColor {
    let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var value: UInt64 = 0
    Scanner(string: cleaned).scanHexInt64(&value)
    return NSColor(
        srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
        green: CGFloat((value >> 8) & 0xFF) / 255,
        blue: CGFloat(value & 0xFF) / 255,
        alpha: 1
    )
}

let arguments = Array(CommandLine.arguments.dropFirst())
let output = arguments.first ?? "build/icon-1024.png"
let usesYellowTheme = arguments.dropFirst().first == "yellow"

struct IconPalette {
    let tileFill: String
    let gradientTop: String
    let gradientBottom: String
    let tileStroke: String
    let dot: String
    let swipe: String
    let underline: String
    let hash: String
}

let palette = usesYellowTheme
    ? IconPalette(
        tileFill: "#FFF8DF",
        gradientTop: "#FFFDF4",
        gradientBottom: "#F6E4AE",
        tileStroke: "#E5CF8C",
        dot: "#D8C07A",
        swipe: "#E8C54D",
        underline: "#B8860B",
        hash: "#2B2412"
    )
    : IconPalette(
        tileFill: "#EDF4E8",
        gradientTop: "#FBFEF8",
        gradientBottom: "#DCEAD6",
        tileStroke: "#C3D5C0",
        dot: "#AFC4AB",
        swipe: "#9DBB8C",
        underline: "#2F6B4F",
        hash: "#1F2A22"
    )

let canvas = NSSize(width: 1024, height: 1024)
let image = NSImage(size: canvas)

image.lockFocus()
NSGraphicsContext.current?.shouldAntialias = true

// Transparent margin around a paper tile.
let tileRect = NSRect(x: 62, y: 62, width: 900, height: 900)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 205, yRadius: 205)

let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -10)
NSGraphicsContext.saveGraphicsState()
shadow.set()
hexColor(palette.tileFill).setFill()
tile.fill()
NSGraphicsContext.restoreGraphicsState()

let background = NSGradient(colors: [
    hexColor(palette.gradientTop),
    hexColor(palette.gradientBottom),
])!
background.draw(in: tile, angle: -68)

hexColor(palette.tileStroke).withAlphaComponent(0.9).setStroke()
tile.lineWidth = 2.5
tile.stroke()

NSGraphicsContext.saveGraphicsState()
tile.addClip()

// A faint grid of ink dots.
hexColor(palette.dot).withAlphaComponent(0.24).setFill()
var gridY: CGFloat = 120
while gridY < 930 {
    var gridX: CGFloat = 120
    while gridX < 930 {
        NSBezierPath(ovalIn: NSRect(x: gridX, y: gridY, width: 3.4, height: 3.4)).fill()
        gridX += 46
    }
    gridY += 46
}

// A highlighter swipe behind the ink mark.
let swipe = NSBezierPath(roundedRect: NSRect(x: 190, y: 396, width: 644, height: 166), xRadius: 80, yRadius: 80)
hexColor(palette.swipe).withAlphaComponent(0.34).setFill()
swipe.fill()

// A hand-drawn underline.
let underline = NSBezierPath()
underline.move(to: NSPoint(x: 238, y: 340))
underline.curve(
    to: NSPoint(x: 804, y: 302),
    controlPoint1: NSPoint(x: 405, y: 244),
    controlPoint2: NSPoint(x: 624, y: 390)
)
underline.lineWidth = 46
underline.lineCapStyle = .round
hexColor(palette.underline).setStroke()
underline.stroke()

// A bold, hand-drawn hash mark instead of a font glyph, so it stays legible at 16 px.
hexColor(palette.hash).withAlphaComponent(0.94).setStroke()
let hashStrokes: [(NSPoint, NSPoint)] = [
    (NSPoint(x: 425, y: 674), NSPoint(x: 397, y: 404)),
    (NSPoint(x: 614, y: 674), NSPoint(x: 586, y: 404)),
    (NSPoint(x: 336, y: 596), NSPoint(x: 702, y: 579)),
    (NSPoint(x: 322, y: 492), NSPoint(x: 688, y: 475)),
]
for (start, end) in hashStrokes {
    let stroke = NSBezierPath()
    stroke.move(to: start)
    stroke.line(to: end)
    stroke.lineWidth = 47
    stroke.lineCapStyle = .round
    stroke.stroke()
}

NSGraphicsContext.restoreGraphicsState()
image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Couldn’t render the icon\n", stderr)
    exit(1)
}

let url = URL(fileURLWithPath: output)
try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
try png.write(to: url)
print(url.path)
