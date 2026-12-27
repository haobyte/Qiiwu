// Build macOS icon representations directly from the approved artwork.
import AppKit
import ImageIO

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = root.appendingPathComponent("design/Qiiwu-house-v1.png")
let folder = root.appendingPathComponent("build.noindex/Qiiwu.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
guard let image = CGImageSourceCreateWithURL(source as CFURL, nil) else {
    fatalError("Missing icon master at \(source.path)")
}

for side in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = side * scale
        let inset = (side / 12) * scale
        let artworkSize = pixels - inset * 2
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: artworkSize
        ]
        guard let art = CGImageSourceCreateThumbnailAtIndex(image, 0, options as CFDictionary),
              let bitmap = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { fatalError("Cannot create icon at \(pixels) px") }
        bitmap.interpolationQuality = .high
        bitmap.draw(art, in: CGRect(x: inset, y: inset, width: artworkSize, height: artworkSize))
        let rep = NSBitmapImageRep(cgImage: bitmap.makeImage()!)
        let file = "icon_\(side)x\(side)" + (scale == 1 ? "" : "@2x") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
    }
}
