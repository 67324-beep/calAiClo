import CoreML
import Foundation
import ImageIO
import UIKit

/// App-facing CalorieK service. Loads the bundled Core ML model once, runs every analysis off the
/// main thread (actor), and returns a structured `NutritionPrediction`. No network is involved.
actor CalorieKService {
    static let shared = CalorieKService()

    enum Status: Equatable, Sendable {
        case notLoaded
        case ready(modelVersion: String, loadMilliseconds: Double)
        case failed(String)
    }

    private var engine: CalorieKEngine?
    private var engineUnits: MLComputeUnits?
    private(set) var status: Status = .notLoaded
    private(set) var metadata: [String: String] = [:]
    var computeUnits: MLComputeUnits = .all

    // MARK: - Loading

    /// Loads the model if needed (throws `CalorieKError` with a user-readable message).
    func prepare() throws {
        _ = try load()
    }

    private func load() throws -> CalorieKEngine {
        if let engine, engineUnits == computeUnits { return engine }
        do {
            let url = try CalorieKModelLocator.compiledModelURL()
            let t0 = DispatchTime.now()
            let e = try CalorieKEngine(compiledModelURL: url, computeUnits: computeUnits)
            let loadMs = CalorieKEngine.ms(t0, DispatchTime.now())
            engine = e
            engineUnits = computeUnits
            metadata = e.metadata
            status = .ready(modelVersion: e.modelVersion, loadMilliseconds: loadMs)
            return e
        } catch let error as CalorieKError {
            status = .failed(error.localizedDescription)
            throw error
        } catch {
            status = .failed(error.localizedDescription)
            throw CalorieKError.modelLoadFailed(error.localizedDescription)
        }
    }

    /// Loads the model at launch so the first analysis does not pay the (ANE) compile cost.
    func warmUp() {
        _ = try? load()
    }

    func unload() {
        engine = nil
        engineUnits = nil
        status = .notLoaded
    }

    func setComputeUnits(_ units: MLComputeUnits) {
        computeUnits = units
        unload()
    }

    // MARK: - Analysis

    /// Photo from the camera (UIImage keeps its orientation separately from the pixels).
    func analyze(image: UIImage) throws -> NutritionPrediction {
        let engine = try load()
        guard let cg = image.cgImage else { throw CalorieKError.invalidImage("UIImage sans CGImage") }
        return try autoreleasepool {
            try engine.predict(cgImage: cg, orientation: CGImagePropertyOrientation(image.imageOrientation))
        }
    }

    /// Encoded photo from the library (JPEG / HEIC / PNG), decoded with its EXIF orientation.
    func analyze(imageData: Data) throws -> NutritionPrediction {
        let engine = try load()
        return try autoreleasepool {
            let (cg, orientation) = try CalorieKEngine.decode(data: imageData)
            return try engine.predict(cgImage: cg, orientation: orientation)
        }
    }

    // MARK: - Benchmark (PRD phase 5 / 7)

    struct BenchmarkResult: Sendable {
        var computeUnits: String
        var coldLoadMs: Double
        var firstPredictionMs: Double
        var inferenceMedianMs: Double
        var inferenceP90Ms: Double
        var preprocess12MPMs: Double
        var runs: Int
        var memoryBeforeLoadMB: Double
        var memoryAfterLoadMB: Double
        var memoryAfterRunsMB: Double
        var modelVersion: String
        var device: String
        var osVersion: String

        var report: String {
            """
            CalorieK benchmark — \(device), iOS \(osVersion)
            modèle \(modelVersion) · compute units \(computeUnits)
            chargement à froid : \(f(coldLoadMs)) ms
            1re prédiction : \(f(firstPredictionMs)) ms
            inférence (\(runs) runs) : médiane \(f(inferenceMedianMs)) ms · p90 \(f(inferenceP90Ms)) ms
            prétraitement photo 12 MP : \(f(preprocess12MPMs)) ms
            mémoire (phys_footprint) : avant \(f(memoryBeforeLoadMB)) Mo · après chargement \(f(memoryAfterLoadMB)) Mo · après runs \(f(memoryAfterRunsMB)) Mo
            """
        }
        private func f(_ v: Double) -> String { String(format: "%.1f", v) }
    }

    func benchmark(runs: Int = 30) throws -> BenchmarkResult {
        unload()
        let memBefore = MemoryProbe.footprintMB()
        let t0 = DispatchTime.now()
        let engine = try load()
        let coldLoad = CalorieKEngine.ms(t0, DispatchTime.now())
        let memLoaded = MemoryProbe.footprintMB()

        // Synthetic 12 MP frame (4032×3024): timing does not depend on content.
        let photo = try Self.syntheticPhoto(width: 4032, height: 3024)
        let p0 = DispatchTime.now()
        let rgbx = try CalorieKEngine.preprocess(cgImage: photo, orientation: .right)
        let preprocessMs = CalorieKEngine.ms(p0, DispatchTime.now())
        let buffer = try CalorieKEngine.makePixelBuffer(rgbx: rgbx)

        let f0 = DispatchTime.now()
        _ = try engine.predictRaw(pixelBuffer: buffer)
        let first = CalorieKEngine.ms(f0, DispatchTime.now())

        var times: [Double] = []
        for _ in 0..<max(runs, 1) {
            try autoreleasepool {
                let s = DispatchTime.now()
                _ = try engine.predictRaw(pixelBuffer: buffer)
                times.append(CalorieKEngine.ms(s, DispatchTime.now()))
            }
        }
        times.sort()
        let median = times[times.count / 2]
        let p90 = times[min(times.count - 1, Int(Double(times.count) * 0.9))]

        return BenchmarkResult(
            computeUnits: computeUnits.label,
            coldLoadMs: coldLoad, firstPredictionMs: first,
            inferenceMedianMs: median, inferenceP90Ms: p90,
            preprocess12MPMs: preprocessMs, runs: times.count,
            memoryBeforeLoadMB: memBefore, memoryAfterLoadMB: memLoaded,
            memoryAfterRunsMB: MemoryProbe.footprintMB(),
            modelVersion: engine.modelVersion,
            device: DeviceInfo.modelIdentifier,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString)
    }

    private static func syntheticPhoto(width: Int, height: Int) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw CalorieKError.invalidImage("contexte de benchmark")
        }
        let colors = [CGColor(srgbRed: 0.9, green: 0.6, blue: 0.3, alpha: 1), CGColor(srgbRed: 0.2, green: 0.5, blue: 0.2, alpha: 1)]
        if let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        }
        guard let image = ctx.makeImage() else { throw CalorieKError.invalidImage("image de benchmark") }
        return image
    }
}

/// Where the compiled model lives. Option A (default): bundled, Xcode compiles
/// `CalorieK.mlpackage` → `CalorieK.mlmodelc`. Option B: a copy downloaded once to Application Support.
enum CalorieKModelLocator {
    static let name = "CalorieK"

    static var downloadedModelURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Models/\(name).mlmodelc", isDirectory: true)
    }

    static func compiledModelURL() throws -> URL {
        if let bundled = Bundle.main.url(forResource: name, withExtension: "mlmodelc") {
            return bundled
        }
        if FileManager.default.fileExists(atPath: downloadedModelURL.path) {
            return downloadedModelURL
        }
        throw CalorieKError.modelNotFound
    }
}

enum MemoryProbe {
    /// Same number Xcode's memory gauge and jetsam use.
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}

enum DeviceInfo {
    /// e.g. "iPhone14,3" for iPhone 13 Pro Max.
    static var modelIdentifier: String {
        var sys = utsname()
        uname(&sys)
        return withUnsafeBytes(of: &sys.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }
}

extension MLComputeUnits {
    var label: String {
        switch self {
        case .cpuOnly: return "CPU"
        case .cpuAndGPU: return "CPU + GPU"
        case .cpuAndNeuralEngine: return "CPU + Neural Engine"
        case .all: return "Tous (CPU/GPU/ANE)"
        @unknown default: return "?"
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
