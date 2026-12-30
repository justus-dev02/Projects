// Puts a Mac window screenshot on a plain 2880 × 1800 background (used by screenshots.sh).
// The corners are clipped, because the screen behind the window shows through there.
import AppKit

let path = CommandLine.arguments[1]
guard let image = NSBitmapImageRep(data: try Data(contentsOf: URL(filePath: path)))?.cgImage,
      let context = CGContext(
          data: nil, width: 2880, height: 1800, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      ) else { fatalError("cannot read \(path)") }
let scale = min(2640 / Double(image.width), 1680 / Double(image.height))
let size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
let frame = CGRect(x: (2880 - size.width) / 2, y: (1800 - size.height) / 2, width: size.width, height: size.height)
let window = CGPath(roundedRect: frame.insetBy(dx: 1, dy: 1), cornerWidth: 56 * scale, cornerHeight: 56 * scale, transform: nil)
context.setFillColor(CGColor(srgbRed: 0.87, green: 0.89, blue: 0.96, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: 2880, height: 1800))
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -16), blur: 60, color: CGColor(gray: 0, alpha: 0.3))
context.addPath(window)
context.fillPath()
context.restoreGState()
context.addPath(window)
context.clip()
context.interpolationQuality = .high
context.draw(image, in: frame)
let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: URL(filePath: path))
