// Draws the app icon: Rohv's road, "B7" (chosen 1 Dec 2026 on the design canvas, page v9): four straight legs with
// round ends, narrowing as they climb, their turns on two lines that meet at the yellow summit dot, each leg raised
// by half the difference in width so the tops meet at every turn. On graphite. The app draws the same mark in
// Kova.swift (RohvMark); keep the two in step. (Until 1 Dec the app was Kova and the icon was "the climb" in dots;
// see git history.)
// usage: swift scripts/make_icon.swift <out.png>
//   e.g. swift scripts/make_icon.swift ios/RideApp/RideApp/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let out = URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL
let size = 1024.0

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

// The road, in a 1024 square drawn top-down. Turns sit on the lines from (170, 880) and (860, 880) to the summit
// at (512, 200), at heights 880, 760, 640, 520 and 400, alternating left and right.
let widths: [Double] = [112, 90, 72, 56]
func turn(_ i: Int) -> CGPoint {
    let y = 880.0 - 120.0 * Double(i)
    let x0 = i % 2 == 0 ? 170.0 : 860.0
    return CGPoint(x: x0 + (512 - x0) * (880 - y) / 680, y: y)
}
var legs: [(CGPoint, CGPoint, Double)] = []
for i in 0..<4 {
    var a = turn(i)
    if i > 0 { a.y -= (widths[i - 1] - widths[i]) / 2 }   // raised so the tops meet
    legs.append((a, turn(i + 1), widths[i]))
}

let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

// Graphite ground, full bleed (iOS rounds the corners itself).
ctx.setFillColor(rgb(0x141113))
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

ctx.setStrokeColor(rgb(0xFBF8F8))
ctx.setLineCap(.round)
for (a, b, w) in legs {
    ctx.setLineWidth(w)
    ctx.move(to: a)
    ctx.addLine(to: b)
    ctx.strokePath()
}
ctx.setFillColor(rgb(0xF2C230))
ctx.fillEllipse(in: CGRect(x: 512 - 66, y: 262 - 66, width: 132, height: 132))

let dest = CGImageDestinationCreateWithURL(out, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
