#if canImport(AppKit)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Empty when ImageIO cannot encode the picture.
public func encodeJPEG(_ image: CGImage, quality: Double) -> Data {
    let data = NSMutableData()
    guard let to = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return Data() }
    CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    return CGImageDestinationFinalize(to) ? data as Data : Data()
}
#endif
