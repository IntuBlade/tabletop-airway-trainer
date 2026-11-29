// Draws the Airway Practice app icon: the view down the airway, in the app's teal.
// Usage: swift Tools/draw_app_icon.swift [output.png]
// The default output is the asset catalog's 1024 px icon.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let side = 1024
let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "App/Assets.xcassets/AppIcon.appiconset/app-icon.png"

func teal(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor {
    CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [red, green, blue, 1])!
}

// The app's action colour sits in the middle of this ramp.
let groundLight = teal(0.03, 0.47, 0.44)
let groundDeep = teal(0.00, 0.25, 0.24)
let throatRim = teal(0.00, 0.23, 0.22)
let throatDeep = teal(0.00, 0.15, 0.15)
let opening = teal(0.00, 0.09, 0.09)
let epiglottis = teal(0.45, 0.80, 0.75)
let cords = teal(0.88, 0.97, 0.95)

// An opaque canvas, because an app icon carries no transparency.
let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Measure from the top-left corner, as the app's own airway drawing does.
context.translateBy(x: 0, y: CGFloat(side))
context.scaleBy(x: 1, y: -1)

let ground = CGGradient(colorsSpace: nil, colors: [groundLight, groundDeep] as CFArray, locations: [0, 1])!
context.drawRadialGradient(ground, startCenter: CGPoint(x: 512, y: 400), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 512), endRadius: 760, options: .drawsAfterEndLocation)

// The epiglottis shows as a pale crescent over the top of the throat.
context.setFillColor(epiglottis)
context.fillEllipse(in: CGRect(x: 212, y: 150, width: 600, height: 640))

// The throat falls away behind the landmarks.
let throatBounds = CGRect(x: 232, y: 270, width: 560, height: 620)
let depth = CGGradient(colorsSpace: nil, colors: [throatDeep, throatRim] as CFArray, locations: [0, 1])!
context.saveGState()
context.addEllipse(in: throatBounds)
context.clip()
context.drawRadialGradient(depth, startCenter: CGPoint(x: 512, y: 620), startRadius: 60,
                           endCenter: CGPoint(x: 512, y: 580), endRadius: 330, options: .drawsAfterEndLocation)
context.restoreGState()

// The two vocal cords meet at the anterior commissure and part toward the bottom.
let apex = CGPoint(x: 512, y: 388)
func cord(_ direction: CGFloat) -> (end: CGPoint, control1: CGPoint, control2: CGPoint) {
    (CGPoint(x: 512 + direction * 150, y: 742),
     CGPoint(x: 512 + direction * 70, y: 500),
     CGPoint(x: 512 + direction * 150, y: 620))
}
let left = cord(-1)
let right = cord(1)

// The glottic opening is the dark space between the cords.
context.move(to: apex)
context.addCurve(to: left.end, control1: left.control1, control2: left.control2)
context.addCurve(to: right.end, control1: CGPoint(x: 410, y: 800), control2: CGPoint(x: 614, y: 800))
context.addCurve(to: apex, control1: right.control2, control2: right.control1)
context.setFillColor(opening)
context.fillPath()

context.setStrokeColor(cords)
context.setLineWidth(48)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: left.end)
context.addCurve(to: apex, control1: left.control2, control2: left.control1)
context.addCurve(to: right.end, control1: right.control1, control2: right.control2)
context.strokePath()

let image = context.makeImage()!
let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outputPath) as CFURL,
                                                  UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(outputPath)") }
print("Wrote \(outputPath)")
