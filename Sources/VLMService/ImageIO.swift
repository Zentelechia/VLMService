import Foundation
import ImageIO
import CoreGraphics

enum ImageIOError: Error {
    case badBase64
    case imageSourceCreateFailed
    case cgImageCreateFailed
}

func decodeBase64ToCGImage(_ base64: String) throws -> CGImage {
    guard let data = Data(base64Encoded: base64) else { throw ImageIOError.badBase64 }
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { throw ImageIOError.imageSourceCreateFailed }
    guard let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw ImageIOError.cgImageCreateFailed }
    return cg
}
