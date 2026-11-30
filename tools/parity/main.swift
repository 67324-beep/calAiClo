// End-to-end parity check of the *app's* Swift pipeline against the PyTorch reference (macOS).
//
// Compiled together with the app's platform-neutral ML files:
//   swiftc -O -o build/parity tools/parity/main.swift \
//     App/Sources/ML/CalorieKEngine.swift App/Sources/ML/PILBilinearResizer.swift App/Sources/ML/NutritionPrediction.swift
//   build/parity ml/build/parity ml/build/CalorieK_fp16.mlpackage [max_abs_kcal]
//
// For every reference image written by ml/convert_caloriek.py it:
//   1. decodes the PNG with ImageIO and runs CalorieKEngine.preprocess (Swift port of PIL bilinear)
//   2. compares those 224×224 pixels with Pillow's (parity/resized/*.png)
//   3. runs the Core ML model through CalorieKEngine and compares the 5 outputs with PyTorch
import CoreML
import Foundation
import ImageIO

struct Reference: Decodable {
    struct Item: Decodable { let name: String; let torch: [Double] }
    let images: [Item]
    let outputs_order: [String]
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(2)
}

let args = CommandLine.arguments
guard args.count >= 3 else { fail("usage: parity <parity_dir> <model.mlpackage> [max_abs_kcal=10]") }
let parityDir = URL(fileURLWithPath: args[1])
let packageURL = URL(fileURLWithPath: args[2])
let maxKcal = args.count > 3 ? Double(args[3]) ?? 10 : 10

let reference: Reference
do {
    reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: parityDir.appendingPathComponent("reference.json")))
} catch { fail("cannot read reference.json: \(error)") }
guard reference.outputs_order == NutritionPrediction.outputOrder else { fail("output order mismatch: \(reference.outputs_order)") }

func loadCGImage(_ url: URL) -> CGImage {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fail("cannot decode \(url.path)") }
    return img
}

let compiledURL: URL
do { compiledURL = try MLModel.compileModel(at: packageURL) } catch { fail("compile failed: \(error)") }

var lines = ["# Swift pipeline parity (app code path)", "",
             "model: `\(packageURL.lastPathComponent)` · host: \(ProcessInfo.processInfo.operatingSystemVersionString)", "",
             "| image | resize: px ≠ Pillow (max Δ) | compute | Swift/Core ML [kcal, g, P, C, F] | PyTorch | max \\|Δ\\| per output |",
             "| --- | --- | --- | --- | --- | --- |"]
var worstKcal = 0.0
var worstResize = 0

for units in [(MLComputeUnits.cpuOnly, "cpu"), (MLComputeUnits.all, "all")] {
    let engine: CalorieKEngine
    do { engine = try CalorieKEngine(compiledModelURL: compiledURL, computeUnits: units.0) } catch { fail("load failed: \(error)") }
    for item in reference.images {
        let image = loadCGImage(parityDir.appendingPathComponent("images").appendingPathComponent(item.name))
        let resizedRef = loadCGImage(parityDir.appendingPathComponent("resized").appendingPathComponent(item.name))
        do {
            let ours = try CalorieKEngine.preprocess(cgImage: image, orientation: .up)
            let (pil, _, _) = try CalorieKEngine.uprightRGBX(cgImage: resizedRef, orientation: .up)
            var differing = 0, maxDelta = 0
            for i in stride(from: 0, to: ours.count, by: 4) {
                let d = (0..<3).map { abs(Int(ours[i + $0]) - Int(pil[i + $0])) }.max()!
                if d > 0 { differing += 1; maxDelta = max(maxDelta, d) }
            }
            worstResize = max(worstResize, maxDelta)

            let p = try engine.predict(cgImage: image, orientation: .up)
            let deltas = zip(p.rawValues, item.torch).map { abs($0 - $1) }
            worstKcal = max(worstKcal, deltas[0])
            func r(_ v: [Double]) -> String { "[" + v.map { String(format: "%.1f", $0) }.joined(separator: ", ") + "]" }
            lines.append("| \(item.name) | \(differing) (\(maxDelta)) | \(units.1) | \(r(p.rawValues)) | \(r(item.torch)) | \(r(deltas)) |")
        } catch {
            fail("\(item.name): \(error.localizedDescription)")
        }
    }
}

lines += ["", "- worst resize difference vs Pillow: \(worstResize) (0 = bit-exact)",
          "- worst |Δ kcal| vs PyTorch: \(String(format: "%.3f", worstKcal)) (limit \(maxKcal))"]
let report = lines.joined(separator: "\n") + "\n"
try? report.write(to: parityDir.appendingPathComponent("SWIFT_PARITY.md"), atomically: true, encoding: .utf8)
print(report)
exit(worstKcal <= maxKcal ? 0 : 1)
