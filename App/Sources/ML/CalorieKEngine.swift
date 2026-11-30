import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import ImageIO

/// Platform-neutral CalorieK runner (no UIKit): image decoding, exact SigLIP preprocessing,
/// Core ML prediction. Used by `CalorieKService` in the app and by the macOS parity tool.
///
/// Pipeline (identical to the model card's Python):
///   decoded RGB (upright, sRGB) → PIL-bilinear resize to 224×224, no crop → BGRA pixel buffer
///   → Core ML model (normalisation x/127.5 − 1 is baked into the model's image input)
///   → nutrition[1,5] = [kcal, g, protein g, carbs g, fat g]
final class CalorieKEngine {
    static let inputSize = 224
    static let inputName = "image"
    static let outputName = "nutrition"
    /// Refuse absurd inputs before allocating (≈ 100 MP).
    static let maxInputPixels = 100_000_000

    let model: MLModel
    let modelVersion: String
    let calorieInterval90: Double
    let metadata: [String: String]

    init(compiledModelURL: URL, computeUnits: MLComputeUnits = .all) throws {
        let config = MLModelConfiguration()
        config.computeUnits = computeUnits
        do {
            model = try MLModel(contentsOf: compiledModelURL, configuration: config)
        } catch {
            throw CalorieKError.modelLoadFailed(error.localizedDescription)
        }
        let description = model.modelDescription
        let meta = description.metadata[MLModelMetadataKey.creatorDefinedKey] as? [String: String] ?? [:]
        metadata = meta
        modelVersion = (description.metadata[MLModelMetadataKey.versionString] as? String) ?? "unknown"
        calorieInterval90 = meta["interval_90_radius_kcal"].flatMap(Double.init) ?? NutritionPrediction.defaultInterval90Kcal
        try Self.validate(description, metadata: meta)
    }

    /// Fails loudly if the bundled model is not the CalorieK export we expect.
    private static func validate(_ d: MLModelDescription, metadata: [String: String]) throws {
        guard let input = d.inputDescriptionsByName[inputName], input.type == .image,
              let c = input.imageConstraint, c.pixelsWide == inputSize, c.pixelsHigh == inputSize else {
            throw CalorieKError.incompatibleModel("entrée '\(inputName)' 224×224 introuvable")
        }
        guard let output = d.outputDescriptionsByName[outputName], output.type == .multiArray else {
            throw CalorieKError.incompatibleModel("sortie '\(outputName)' introuvable")
        }
        if let shape = output.multiArrayConstraint?.shape, !shape.isEmpty {
            let count = shape.reduce(1) { $0 * $1.intValue }
            guard count == 5 else { throw CalorieKError.incompatibleModel("sortie de taille \(count), 5 attendu") }
        }
        if let order = metadata["outputs_order"],
           order != NutritionPrediction.outputOrder.joined(separator: ",") {
            throw CalorieKError.incompatibleModel("ordre des sorties inattendu : \(order)")
        }
    }

    // MARK: - Full pipeline

    func predict(cgImage: CGImage, orientation: CGImagePropertyOrientation) throws -> NutritionPrediction {
        let t0 = DispatchTime.now()
        let rgbx = try Self.preprocess(cgImage: cgImage, orientation: orientation)
        let buffer = try Self.makePixelBuffer(rgbx: rgbx)
        let t1 = DispatchTime.now()
        let raw = try predictRaw(pixelBuffer: buffer)
        let t2 = DispatchTime.now()
        return try NutritionPrediction(rawOutput: raw,
                                       calorieInterval90: calorieInterval90,
                                       modelVersion: modelVersion,
                                       preprocessingMilliseconds: Self.ms(t0, t1),
                                       inferenceMilliseconds: Self.ms(t1, t2))
    }

    func predictRaw(pixelBuffer: CVPixelBuffer) throws -> [Float] {
        let output: MLFeatureProvider
        do {
            let input = try MLDictionaryFeatureProvider(dictionary: [Self.inputName: MLFeatureValue(pixelBuffer: pixelBuffer)])
            output = try model.prediction(from: input)
        } catch {
            throw CalorieKError.predictionFailed(error.localizedDescription)
        }
        guard let array = output.featureValue(for: Self.outputName)?.multiArrayValue, array.count == 5 else {
            throw CalorieKError.invalidOutput("tableau 'nutrition' manquant ou mal dimensionné")
        }
        return (0..<5).map { array[$0].floatValue }
    }

    // MARK: - Preprocessing

    /// Decoded, upright, sRGB RGBX pixels → 224×224 RGBX with Pillow's bilinear filter.
    static func preprocess(cgImage: CGImage, orientation: CGImagePropertyOrientation) throws -> [UInt8] {
        let (pixels, w, h) = try uprightRGBX(cgImage: cgImage, orientation: orientation)
        return PILBilinearResizer.resize(pixels: pixels, width: w, height: h,
                                         outWidth: inputSize, outHeight: inputSize)
    }

    /// Draws the image upright into an sRGB, 8-bit RGBX buffer.
    /// Rotations/flips are pixel-exact (no interpolation); sRGB sources are copied unchanged,
    /// other colour spaces (e.g. Display P3 photos) are converted to sRGB, the space of the training data.
    static func uprightRGBX(cgImage: CGImage, orientation: CGImagePropertyOrientation) throws -> ([UInt8], Int, Int) {
        let w = cgImage.width, h = cgImage.height
        guard w > 0, h > 0 else { throw CalorieKError.invalidImage("dimensions nulles") }
        guard w * h <= maxInputPixels else { throw CalorieKError.invalidImage("image trop grande (\(w)×\(h))") }

        let swaps: Bool
        switch orientation {
        case .left, .leftMirrored, .right, .rightMirrored: swaps = true
        default: swaps = false
        }
        let outW = swaps ? h : w
        let outH = swaps ? w : h

        var pixels = [UInt8](repeating: 255, count: outW * outH * 4)
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw CalorieKError.invalidImage("espace couleur sRGB indisponible")
        }
        let ok: Bool = pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: outW, height: outH,
                                      bitsPerComponent: 8, bytesPerRow: outW * 4, space: srgb,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                                        | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.setBlendMode(.copy)
            ctx.concatenate(transform(for: orientation, width: CGFloat(outW), height: CGFloat(outH)))
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { throw CalorieKError.invalidImage("contexte graphique indisponible") }
        return (pixels, outW, outH)
    }

    /// Affine transform that draws a raw (sensor-oriented) image upright in a context of the output size.
    private static func transform(for o: CGImagePropertyOrientation, width: CGFloat, height: CGFloat) -> CGAffineTransform {
        var t = CGAffineTransform.identity
        switch o {
        case .down, .downMirrored:
            t = t.translatedBy(x: width, y: height).rotated(by: .pi)
        case .left, .leftMirrored:
            t = t.translatedBy(x: width, y: 0).rotated(by: .pi / 2)
        case .right, .rightMirrored:
            t = t.translatedBy(x: 0, y: height).rotated(by: -.pi / 2)
        default:
            break
        }
        switch o {
        case .upMirrored, .downMirrored:
            t = t.translatedBy(x: width, y: 0).scaledBy(x: -1, y: 1)
        case .leftMirrored, .rightMirrored:
            t = t.translatedBy(x: height, y: 0).scaledBy(x: -1, y: 1)
        default:
            break
        }
        return t
    }

    /// RGBX 224×224 → 32BGRA CVPixelBuffer (the layout Core ML image inputs expect).
    static func makePixelBuffer(rgbx: [UInt8]) throws -> CVPixelBuffer {
        let size = inputSize
        precondition(rgbx.count == size * size * 4)
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any](),
                                      kCVPixelBufferCGImageCompatibilityKey: true]
        let status = CVPixelBufferCreate(kCFAllocatorDefault, size, size, kCVPixelFormatType_32BGRA,
                                         attrs as CFDictionary, &pb)
        guard status == kCVReturnSuccess, let buffer = pb else {
            throw CalorieKError.invalidImage("CVPixelBufferCreate \(status)")
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else {
            throw CalorieKError.invalidImage("tampon pixel inaccessible")
        }
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let dst = base.assumingMemoryBound(to: UInt8.self)
        rgbx.withUnsafeBufferPointer { src in
            for y in 0..<size {
                let row = dst + y * rowBytes
                for x in 0..<size {
                    let s = (y * size + x) * 4
                    let d = x * 4
                    row[d] = src[s + 2]      // B
                    row[d + 1] = src[s + 1]  // G
                    row[d + 2] = src[s]      // R
                    row[d + 3] = 255         // A
                }
            }
        }
        return buffer
    }

    /// Decodes encoded image data (JPEG/HEIC/PNG) with its EXIF orientation.
    static func decode(data: Data) throws -> (CGImage, CGImagePropertyOrientation) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
            throw CalorieKError.invalidImage("format non reconnu")
        }
        var orientation = CGImagePropertyOrientation.up
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let raw = props[kCGImagePropertyOrientation] as? UInt32,
           let o = CGImagePropertyOrientation(rawValue: raw) {
            orientation = o
        }
        return (image, orientation)
    }

    static func ms(_ a: DispatchTime, _ b: DispatchTime) -> Double {
        Double(b.uptimeNanoseconds - a.uptimeNanoseconds) / 1_000_000
    }
}
