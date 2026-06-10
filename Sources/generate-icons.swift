import AppKit
import Foundation

enum IconKind: String, CaseIterable {
    case sit = "SitIcon"
    case stand = "StandIcon"

    var backgroundTop: NSColor {
        switch self {
        case .sit:
            return NSColor(calibratedRed: 0.12, green: 0.47, blue: 0.88, alpha: 1.0)
        case .stand:
            return NSColor(calibratedRed: 0.02, green: 0.61, blue: 0.42, alpha: 1.0)
        }
    }

    var backgroundBottom: NSColor {
        switch self {
        case .sit:
            return NSColor(calibratedRed: 0.04, green: 0.18, blue: 0.36, alpha: 1.0)
        case .stand:
            return NSColor(calibratedRed: 0.02, green: 0.25, blue: 0.17, alpha: 1.0)
        }
    }
}

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
let sizes = [
    (points: 16, scale: 1),
    (points: 16, scale: 2),
    (points: 32, scale: 1),
    (points: 32, scale: 2),
    (points: 128, scale: 1),
    (points: 128, scale: 2),
    (points: 256, scale: 1),
    (points: 256, scale: 2),
    (points: 512, scale: 1),
    (points: 512, scale: 2)
]

for kind in IconKind.allCases {
    let iconset = outputDirectory.appendingPathComponent("\(kind.rawValue).iconset", isDirectory: true)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

    for size in sizes {
        let pixelSize = size.points * size.scale
        let image = drawIcon(kind: kind, pixelSize: pixelSize)
        let suffix = size.scale == 2 ? "@2x" : ""
        let filename = "icon_\(size.points)x\(size.points)\(suffix).png"
        try writePNG(image, to: iconset.appendingPathComponent(filename))
    }
}

func drawIcon(kind: IconKind, pixelSize: Int) -> NSImage {
    let size = NSSize(width: pixelSize, height: pixelSize)
    let image = NSImage(size: size)
    image.lockFocus()

    guard let context = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)

    let rect = CGRect(origin: .zero, size: CGSize(width: pixelSize, height: pixelSize))
    let radius = CGFloat(pixelSize) * 0.22
    let background = CGPath(roundedRect: rect.insetBy(dx: CGFloat(pixelSize) * 0.04, dy: CGFloat(pixelSize) * 0.04), cornerWidth: radius, cornerHeight: radius, transform: nil)

    context.saveGState()
    context.addPath(background)
    context.clip()

    let colors = [kind.backgroundTop.cgColor, kind.backgroundBottom.cgColor] as CFArray
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0])!
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.midX, y: rect.maxY),
        end: CGPoint(x: rect.midX, y: rect.minY),
        options: []
    )

    drawDesk(in: rect, context: context)

    switch kind {
    case .sit:
        drawSittingPerson(in: rect, context: context)
    case .stand:
        drawStandingPerson(in: rect, context: context)
    }

    context.restoreGState()

    context.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    context.setLineWidth(CGFloat(pixelSize) * 0.018)
    context.addPath(background)
    context.strokePath()

    image.unlockFocus()
    return image
}

func drawDesk(in rect: CGRect, context: CGContext) {
    let width = rect.width
    let stroke = width * 0.065
    let deskY = rect.height * 0.66
    let leftX = rect.width * 0.21
    let rightX = rect.width * 0.79

    context.setStrokeColor(NSColor.white.withAlphaComponent(0.94).cgColor)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(stroke)

    context.move(to: CGPoint(x: leftX, y: deskY))
    context.addLine(to: CGPoint(x: rightX, y: deskY))
    context.strokePath()

    context.setLineWidth(stroke * 0.72)
    context.move(to: CGPoint(x: rightX - width * 0.06, y: deskY))
    context.addLine(to: CGPoint(x: rightX - width * 0.06, y: rect.height * 0.28))
    context.strokePath()
}

func drawSittingPerson(in rect: CGRect, context: CGContext) {
    let width = rect.width
    let stroke = width * 0.07
    let personColor = NSColor.white.cgColor

    context.setStrokeColor(personColor)
    context.setFillColor(personColor)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(stroke)

    let headRadius = width * 0.07
    context.fillEllipse(in: CGRect(
        x: width * 0.34 - headRadius,
        y: rect.height * 0.56,
        width: headRadius * 2,
        height: headRadius * 2
    ))

    context.move(to: CGPoint(x: width * 0.34, y: rect.height * 0.54))
    context.addLine(to: CGPoint(x: width * 0.34, y: rect.height * 0.41))
    context.addLine(to: CGPoint(x: width * 0.50, y: rect.height * 0.41))
    context.strokePath()

    context.move(to: CGPoint(x: width * 0.50, y: rect.height * 0.41))
    context.addLine(to: CGPoint(x: width * 0.58, y: rect.height * 0.29))
    context.strokePath()

    context.setStrokeColor(NSColor.white.withAlphaComponent(0.76).cgColor)
    context.setLineWidth(stroke * 0.7)
    context.move(to: CGPoint(x: width * 0.22, y: rect.height * 0.36))
    context.addLine(to: CGPoint(x: width * 0.49, y: rect.height * 0.36))
    context.move(to: CGPoint(x: width * 0.25, y: rect.height * 0.36))
    context.addLine(to: CGPoint(x: width * 0.25, y: rect.height * 0.24))
    context.strokePath()
}

func drawStandingPerson(in rect: CGRect, context: CGContext) {
    let width = rect.width
    let stroke = width * 0.07
    let personColor = NSColor.white.cgColor

    context.setStrokeColor(personColor)
    context.setFillColor(personColor)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(stroke)

    let headRadius = width * 0.07
    context.fillEllipse(in: CGRect(
        x: width * 0.35 - headRadius,
        y: rect.height * 0.56,
        width: headRadius * 2,
        height: headRadius * 2
    ))

    context.move(to: CGPoint(x: width * 0.35, y: rect.height * 0.54))
    context.addLine(to: CGPoint(x: width * 0.35, y: rect.height * 0.36))
    context.strokePath()

    context.setLineWidth(stroke * 0.82)
    context.move(to: CGPoint(x: width * 0.35, y: rect.height * 0.47))
    context.addLine(to: CGPoint(x: width * 0.47, y: rect.height * 0.50))
    context.strokePath()

    context.move(to: CGPoint(x: width * 0.35, y: rect.height * 0.36))
    context.addLine(to: CGPoint(x: width * 0.27, y: rect.height * 0.23))
    context.move(to: CGPoint(x: width * 0.35, y: rect.height * 0.36))
    context.addLine(to: CGPoint(x: width * 0.44, y: rect.height * 0.23))
    context.strokePath()
}

func writePNG(_ image: NSImage, to url: URL) throws {
    guard
        let tiff = image.tiffRepresentation,
        let bitmap = NSBitmapImageRep(data: tiff),
        let data = bitmap.representation(using: .png, properties: [:])
    else {
        throw NSError(domain: "IconGeneration", code: 1)
    }

    try data.write(to: url, options: .atomic)
}
