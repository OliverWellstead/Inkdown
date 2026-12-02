#!/usr/bin/env swift
import AppKit
import Foundation

// Renders the artwork behind the icons in an Inkdown disk-image installer
// window. There are two variants: the full app's green paper and Inkdown Lite's
// amber paper, matching scripts/make-icon.swift.
//
// Usage: make-dmg-background.swift <green|yellow> <output.png>
// The output is 1320×840 pixels for a 660×420 point window (2× for Retina).

func inkColor(_ hex: String, alpha: CGFloat = 1) -> NSColor {
    let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var value: UInt64 = 0
    Scanner(string: cleaned).scanHexInt64(&value)
    return NSColor(
        srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
        green: CGFloat((value >> 8) & 0xFF) / 255,
        blue: CGFloat(value & 0xFF) / 255,
        alpha: alpha
    )
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else {
    fputs("Usage: make-dmg-background.swift <green|yellow> <output.png>\n", stderr)
    exit(2)
}

let usesLitePalette = arguments[0] == "yellow"
let outputURL = URL(fileURLWithPath: arguments[1])

struct Palette {
    let gradientTop: String
    let gradientBottom: String
    let dot: String
    let swipe: String
    let underline: String
    let ink: String
    let border: String
}

let palette = usesLitePalette
    ? Palette(
        gradientTop: "#FFFDF4",
        gradientBottom: "#F3DEA0",
        dot: "#C9AE60",
        swipe: "#E8C54D",
        underline: "#A9780A",
        ink: "#2B2412",
        border: "#E5CF8C"
    )
    : Palette(
        gradientTop: "#FBFEF8",
        gradientBottom: "#D7E6CF",
        dot: "#9DB897",
        swipe: "#9DBB8C",
        underline: "#2F6B4F",
        ink: "#1F2A22",
        border: "#C3D5C0"
    )

let windowWidth: CGFloat = 660
let windowHeight: CGFloat = 420
let renderScale: CGFloat = 2

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
guard let context = CGContext(
    data: nil,
    width: Int(windowWidth * renderScale),
    height: Int(windowHeight * renderScale),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Couldn’t create the background bitmap\n", stderr)
    exit(1)
}

context.scaleBy(x: renderScale, y: renderScale)
let graphics = NSGraphicsContext(cgContext: context, flipped: false)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
graphics.shouldAntialias = true

let canvas = NSRect(x: 0, y: 0, width: windowWidth, height: windowHeight)

// Paper gradient, matching the app icon's tile.
NSGradient(colors: [
    inkColor(palette.gradientBottom),
    inkColor(palette.gradientTop),
])?.draw(in: canvas, angle: 90)

// A faint grid of ink dots.
inkColor(palette.dot, alpha: 0.20).setFill()
var dotY: CGFloat = 16
while dotY < windowHeight {
    var dotX: CGFloat = 16
    while dotX < windowWidth {
        NSBezierPath(ovalIn: NSRect(x: dotX - 1.1, y: dotY - 1.1, width: 2.2, height: 2.2)).fill()
        dotX += 26
    }
    dotY += 26
}

// Soft light behind the two icon spots so the Finder icons sit on the paper.
let iconCenters = [
    NSPoint(x: 170, y: windowHeight - 196),
    NSPoint(x: 490, y: windowHeight - 196),
]
for center in iconCenters {
    let radius: CGFloat = 92
    let glowRect = NSRect(
        x: center.x - radius,
        y: center.y - radius,
        width: radius * 2,
        height: radius * 2
    )
    let glow = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.40),
        NSColor.white.withAlphaComponent(0),
    ])
    glow?.draw(in: NSBezierPath(ovalIn: glowRect), relativeCenterPosition: .zero)
}

// A rounded paper edge, echoing the app icon.
let border = NSBezierPath(
    roundedRect: NSRect(x: 10, y: 10, width: windowWidth - 20, height: windowHeight - 20),
    xRadius: 18,
    yRadius: 18
)
inkColor(palette.border, alpha: 0.55).setStroke()
border.lineWidth = 1
border.stroke()

func serifFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
    let system = NSFont.systemFont(ofSize: size, weight: weight)
    guard let descriptor = system.fontDescriptor.withDesign(.serif),
          let serif = NSFont(descriptor: descriptor, size: size) else {
        return system
    }
    return serif
}

func textAttributes(font: NSFont, color: NSColor, tracking: CGFloat) -> [NSAttributedString.Key: Any] {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byClipping
    return [
        .font: font,
        .foregroundColor: color,
        .kern: tracking,
        .paragraphStyle: paragraph,
    ]
}

func measure(_ text: String, font: NSFont, tracking: CGFloat = 0) -> NSSize {
    (text as NSString).size(withAttributes: textAttributes(font: font, color: .black, tracking: tracking))
}

func draw(
    _ text: String,
    font: NSFont,
    color: NSColor,
    tracking: CGFloat = 0,
    at point: NSPoint
) {
    (text as NSString).draw(
        at: point,
        withAttributes: textAttributes(font: font, color: color, tracking: tracking)
    )
}

// Wordmark.
let titleFont = serifFont(size: 31, weight: .semibold)
let title = "Inkdown"
let titleAttributes = textAttributes(font: titleFont, color: inkColor(palette.ink), tracking: 0.4)
let titleSize = (title as NSString).size(withAttributes: titleAttributes)
let titlePoint = NSPoint(x: 40, y: windowHeight - 30 - titleSize.height)

(title as NSString).draw(at: titlePoint, withAttributes: titleAttributes)

// A hand-drawn underline beneath the wordmark, echoing the app icon.
let underline = NSBezierPath()
underline.move(to: NSPoint(x: 38, y: titlePoint.y - 2))
underline.curve(
    to: NSPoint(x: titlePoint.x + titleSize.width + 7, y: titlePoint.y - 6),
    controlPoint1: NSPoint(x: titlePoint.x + titleSize.width * 0.32, y: titlePoint.y - 11),
    controlPoint2: NSPoint(x: titlePoint.x + titleSize.width * 0.72, y: titlePoint.y)
)
underline.lineWidth = 3.2
underline.lineCapStyle = .round
inkColor(palette.underline, alpha: 0.52).setStroke()
underline.stroke()

// A small LITE pill next to the Lite wordmark.
if usesLitePalette {
    let pillText = "LITE"
    let pillFont = NSFont.systemFont(ofSize: 9, weight: .heavy)
    let pillSize = measure(pillText, font: pillFont, tracking: 1.6)
    let pillHeight: CGFloat = 20
    let pillRect = NSRect(
        x: titlePoint.x + titleSize.width + 12,
        y: titlePoint.y + (titleSize.height - pillHeight) / 2 + 1,
        width: pillSize.width + 17,
        height: pillHeight
    )
    let pill = NSBezierPath(roundedRect: pillRect, xRadius: pillHeight / 2, yRadius: pillHeight / 2)
    inkColor(palette.swipe, alpha: 0.42).setFill()
    pill.fill()
    inkColor(palette.underline, alpha: 0.55).setStroke()
    pill.lineWidth = 1
    pill.stroke()
    draw(
        pillText,
        font: pillFont,
        color: inkColor(palette.ink, alpha: 0.85),
        tracking: 1.6,
        at: NSPoint(
            x: pillRect.minX + 8.5,
            y: pillRect.midY - pillSize.height / 2 + 0.5
        )
    )
}

let subtitle = usesLitePalette ? "LIGHTWEIGHT MARKDOWN NOTEBOOK" : "NATIVE MATHEMATICAL WORKSPACE"
let subtitleFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
let subtitleSize = measure(subtitle, font: subtitleFont, tracking: 2.3)
draw(
    subtitle,
    font: subtitleFont,
    color: inkColor(palette.ink, alpha: 0.44),
    tracking: 2.3,
    at: NSPoint(x: 41, y: titlePoint.y - subtitleSize.height - 16)
)

// Hand-drawn install arrow pointing from the app icon to Applications.
let arrowStart = NSPoint(x: 256, y: 220)
let arrowEnd = NSPoint(x: 410, y: 222)
let arrowControl1 = NSPoint(x: 304, y: 244)
let arrowControl2 = NSPoint(x: 362, y: 244)
let arrow = NSBezierPath()
arrow.move(to: arrowStart)
arrow.curve(to: arrowEnd, controlPoint1: arrowControl1, controlPoint2: arrowControl2)
arrow.lineWidth = 2.6
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
inkColor(palette.underline, alpha: 0.72).setStroke()
arrow.stroke()

// Arrowhead, angled to follow the curve.
let angle = atan2(arrowEnd.y - arrowControl2.y, arrowEnd.x - arrowControl2.x)
let headLength: CGFloat = 14
let headSpread = CGFloat.pi / 7
let head = NSBezierPath()
head.move(to: NSPoint(
    x: arrowEnd.x - headLength * cos(angle - headSpread),
    y: arrowEnd.y - headLength * sin(angle - headSpread)
))
head.line(to: arrowEnd)
head.line(to: NSPoint(
    x: arrowEnd.x - headLength * cos(angle + headSpread),
    y: arrowEnd.y - headLength * sin(angle + headSpread)
))
head.lineWidth = 2.6
head.lineCapStyle = .round
head.lineJoinStyle = .round
head.stroke()

// Footer hint.
let hint = "Drag to your Applications folder"
let hintFont = NSFont.systemFont(ofSize: 11, weight: .medium)
let hintSize = measure(hint, font: hintFont, tracking: 0.1)
draw(
    hint,
    font: hintFont,
    color: inkColor(palette.ink, alpha: 0.50),
    tracking: 0.1,
    at: NSPoint(x: (windowWidth - hintSize.width) / 2, y: 31)
)

NSGraphicsContext.restoreGraphicsState()

guard let cgImage = context.makeImage() else {
    fputs("Couldn’t render the background\n", stderr)
    exit(1)
}

let bitmap = NSBitmapImageRep(cgImage: cgImage)
guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Couldn’t encode the background PNG\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try png.write(to: outputURL)
print(outputURL.path)
