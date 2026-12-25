// Puts the filmed menus on the hero picture: film <hero without menu.png> <filmed images> <output folder> <pixels per point>
// Prints the arguments of img2webp: each image that differs from the one before, and how long it stays.
import AppKit

let arguments = CommandLine.arguments, scale = Double(arguments[4])!
let origin = CGPoint(x: 757, y: 45), radius = 23.0, size = CGSize(width: 1280, height: 764)
func load(_ url: URL) -> CGImage { NSBitmapImageRep(data: try! Data(contentsOf: url))!.cgImage! }

let background = load(URL(fileURLWithPath: arguments[1]))
let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: arguments[2]), includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
/// The time is in the name, in ms: 012-00401.png.
func time(_ url: URL) -> Int { Int(url.deletingPathExtension().lastPathComponent.split(separator: "-")[1])! }
var kept: [URL] = [], last = Data()
for file in files {
    let data = try Data(contentsOf: file)
    if data != last { kept.append(file); last = data }
}
let end = time(files.last!) + 33
DispatchQueue.concurrentPerform(iterations: kept.count) { index in
    let menu = load(kept[index])
    let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.scaleBy(x: scale, y: scale)
    context.draw(background, in: CGRect(origin: .zero, size: size))
    let height = Double(menu.height) * 380 / Double(menu.width)
    let frame = CGRect(x: origin.x, y: size.height - origin.y - height, width: 380, height: height)
    let shape = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
    // The shadow falls on the desktop only.
    context.saveGState()
    context.clip(to: CGRect(x: 614, y: 0, width: size.width - 614, height: size.height - 36))
    for (drop, blur, alpha) in [(26.0, 60.0, 0.6), (6, 18, 0.27)] {
        context.setShadow(offset: CGSize(width: 0, height: -drop * scale), blur: blur * scale, color: CGColor(gray: 0, alpha: alpha))
        context.setFillColor(CGColor(srgbRed: 17 / 255, green: 18 / 255, blue: 19 / 255, alpha: 1))
        context.addPath(shape); context.fillPath()
    }
    context.restoreGState()
    context.setStrokeColor(CGColor(gray: 1, alpha: 0.26)); context.setLineWidth(2)
    context.addPath(shape); context.strokePath()
    context.addPath(shape); context.clip()
    context.draw(menu, in: frame)
    try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: arguments[3]).appendingPathComponent(String(format: "%03d.png", index)))
}
for index in kept.indices {
    let next = index + 1 < kept.count ? time(kept[index + 1]) : end
    print("-d \(max(20, next - time(kept[index]))) \(arguments[3])/\(String(format: "%03d.png", index))")
}
