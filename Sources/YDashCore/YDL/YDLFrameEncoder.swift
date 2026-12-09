import Foundation
#if canImport(CoreGraphics) && canImport(CoreImage) && canImport(ImageIO)
import CoreGraphics
import CoreImage
import CoreVideo
import ImageIO
import UniformTypeIdentifiers

/// Low-memory frame scaler, rotator, and JPEG encoder optimized for iOS Broadcast Upload Extensions (<50MB RAM).
public final class YDLFrameEncoder {
    private let ciContext: CIContext

    public init() {
        self.ciContext = CIContext(options: [
            .cacheIntermediates: false,
            .priorityRequestLow: false,
            .useSoftwareRenderer: false
        ])
    }

    /// Converts a ReplayKit CVPixelBuffer directly into target-sized JPEG bytes.
    public func encodePixelBuffer(
        _ pixelBuffer: CVPixelBuffer,
        targetWidth: Int,
        targetHeight: Int,
        fillMode: YDLFillMode,
        rotation: YDLRotation,
        quality: Double
    ) -> Data? {
        autoreleasepool {
            var image = CIImage(cvPixelBuffer: pixelBuffer)
            image = applyRotation(image, rotation: rotation)
            guard let cgImage = render(ciImage: image, targetWidth: targetWidth, targetHeight: targetHeight, fillMode: fillMode) else {
                return nil
            }
            return encodeJPEG(cgImage: cgImage, quality: quality)
        }
    }

    /// Converts a CGImage (from Photos, Camera, or Custom Dashboard) into target-sized JPEG bytes.
    public func encodeCGImage(
        _ cgImage: CGImage,
        targetWidth: Int,
        targetHeight: Int,
        fillMode: YDLFillMode,
        rotation: YDLRotation = .deg0,
        quality: Double = 0.72
    ) -> Data? {
        autoreleasepool {
            var image = CIImage(cgImage: cgImage)
            image = applyRotation(image, rotation: rotation)
            guard let rendered = render(ciImage: image, targetWidth: targetWidth, targetHeight: targetHeight, fillMode: fillMode) else {
                return nil
            }
            return encodeJPEG(cgImage: rendered, quality: quality)
        }
    }

    /// Encodes a wallpaper image as JPEG constrained to maxBytes (Yadea dashboards require <= 128 KiB).
    public func encodeWallpaperJPEG(
        _ cgImage: CGImage,
        targetWidth: Int,
        targetHeight: Int,
        fillMode: YDLFillMode = .aspectFill,
        maxBytes: Int = 128 * 1024
    ) -> Data? {
        autoreleasepool {
            let ci = CIImage(cgImage: cgImage)
            guard let rendered = render(ciImage: ci, targetWidth: targetWidth, targetHeight: targetHeight, fillMode: fillMode) else {
                return nil
            }
            let qualities: [Double] = [0.88, 0.80, 0.72, 0.64, 0.56, 0.48, 0.40, 0.32, 0.24]
            for q in qualities {
                if let data = encodeJPEG(cgImage: rendered, quality: q), data.count <= maxBytes {
                    return data
                }
            }
            return encodeJPEG(cgImage: rendered, quality: 0.20)
        }
    }

    private func applyRotation(_ image: CIImage, rotation: YDLRotation) -> CIImage {
        let transformed: CIImage
        switch rotation {
        case .deg0:
            return image
        case .deg90:
            transformed = image.oriented(.right)
        case .deg180:
            transformed = image.oriented(.down)
        case .deg270:
            transformed = image.oriented(.left)
        }
        return transformed.transformed(by: CGAffineTransform(
            translationX: -transformed.extent.origin.x,
            y: -transformed.extent.origin.y
        ))
    }

    private func render(
        ciImage: CIImage,
        targetWidth: Int,
        targetHeight: Int,
        fillMode: YDLFillMode
    ) -> CGImage? {
        let srcW = ciImage.extent.width
        let srcH = ciImage.extent.height
        guard srcW > 0, srcH > 0, targetWidth > 0, targetHeight > 0 else { return nil }

        let dstW = CGFloat(targetWidth)
        let dstH = CGFloat(targetHeight)

        let scaleX: CGFloat
        let scaleY: CGFloat
        switch fillMode {
        case .aspectFit:
            let s = min(dstW / srcW, dstH / srcH)
            scaleX = s; scaleY = s
        case .aspectFill:
            let s = max(dstW / srcW, dstH / srcH)
            scaleX = s; scaleY = s
        case .stretch:
            scaleX = dstW / srcW; scaleY = dstH / srcH
        }

        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        let offsetX = (dstW - scaled.extent.width) * 0.5 - scaled.extent.origin.x
        let offsetY = (dstH - scaled.extent.height) * 0.5 - scaled.extent.origin.y
        let positioned = scaled.transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))

        let canvasRect = CGRect(x: 0, y: 0, width: dstW, height: dstH)
        let blackBG = CIImage(color: .black).cropped(to: canvasRect)
        let composited = positioned.composited(over: blackBG).cropped(to: canvasRect)

        return ciContext.createCGImage(composited, from: canvasRect)
    }

    private func encodeJPEG(cgImage: CGImage, quality: Double) -> Data? {
        let mutableData = NSMutableData()
        let typeIdentifier: CFString
        if #available(iOS 14.0, macOS 11.0, *) {
            typeIdentifier = UTType.jpeg.identifier as CFString
        } else {
            typeIdentifier = "public.jpeg" as CFString
        }
        guard let dest = CGImageDestinationCreateWithData(mutableData, typeIdentifier, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: min(max(quality, 0.1), 1.0)
        ]
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }
}
#endif
