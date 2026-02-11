import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum ImageResizeError: Error {
    case cannotCreateSource
    case cannotCreateImage
    case cannotCreateContext
    case cannotCreateDestination
    case cannotFinalizeDestination
}

func forceResizeTo512PNG(inputURL: URL) throws -> URL {
    let data = try Data(contentsOf: inputURL)
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else {
        throw ImageResizeError.cannotCreateSource
    }
    guard let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        throw ImageResizeError.cannotCreateImage
    }

    let size = 512
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw ImageResizeError.cannotCreateContext
    }

    ctx.interpolationQuality = .high
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))

    guard let outCG = ctx.makeImage() else {
        throw ImageResizeError.cannotCreateImage
    }

    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("vlm_\(UUID().uuidString).png")

    guard let dest = CGImageDestinationCreateWithURL(
        tmp as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw ImageResizeError.cannotCreateDestination
    }

    CGImageDestinationAddImage(dest, outCG, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw ImageResizeError.cannotFinalizeDestination
    }

    return tmp
}

