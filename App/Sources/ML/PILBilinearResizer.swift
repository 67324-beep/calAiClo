import Foundation

/// Port of Pillow's `Image.resize(size, resample=Image.BILINEAR)` for 8-bit, 4-channel (RGBX) images.
///
/// CalorieK was trained and is evaluated with `SiglipImageProcessor`, which resizes to 224×224 with
/// PIL BILINEAR (an antialiased triangle filter, no crop). Core Image / vImage scalers use different
/// kernels, so this reimplements Pillow's `libImaging/Resample.c` (precompute_coeffs,
/// normalize_coeffs_8bpc, horizontal then vertical 8-bit passes with 22-bit fixed point) to get the
/// same pixels as the Python reference. `tools/parity/main.swift` checks it against Pillow's output.
///
/// Platform-neutral (Foundation only) so it compiles for iOS and for the macOS parity tool.
enum PILBilinearResizer {
    private static let precisionBits = 32 - 8 - 2

    struct Coefficients {
        let kernelSize: Int
        let bounds: [(min: Int, count: Int)]
        let weights: [Int]   // outSize * kernelSize, fixed point
    }

    static func coefficients(inSize: Int, outSize: Int) -> Coefficients {
        let scale = Double(inSize) / Double(outSize)
        let filterScale = max(scale, 1.0)
        let support = 1.0 * filterScale                      // bilinear filter support = 1.0
        let kernelSize = Int(ceil(support)) * 2 + 1
        let ss = 1.0 / filterScale

        var bounds: [(min: Int, count: Int)] = []
        bounds.reserveCapacity(outSize)
        var weights = [Int](repeating: 0, count: outSize * kernelSize)
        var k = [Double](repeating: 0, count: kernelSize)

        for xx in 0..<outSize {
            let center = (Double(xx) + 0.5) * scale
            var ww = 0.0
            var xmin = Int(center - support + 0.5)           // C (int) cast truncates toward zero, like Swift
            if xmin < 0 { xmin = 0 }
            var xmax = Int(center + support + 0.5)
            if xmax > inSize { xmax = inSize }
            xmax -= xmin
            for x in 0..<kernelSize { k[x] = 0 }
            for x in 0..<xmax {
                let w = triangle((Double(x + xmin) - center + 0.5) * ss)
                k[x] = w
                ww += w
            }
            for x in 0..<xmax where ww != 0 { k[x] /= ww }
            for x in 0..<kernelSize {
                let pre = k[x] * Double(1 << precisionBits)
                weights[xx * kernelSize + x] = pre < 0 ? Int(-0.5 + pre) : Int(0.5 + pre)
            }
            bounds.append((xmin, xmax))
        }
        return Coefficients(kernelSize: kernelSize, bounds: bounds, weights: weights)
    }

    @inline(__always) private static func triangle(_ x: Double) -> Double {
        let a = abs(x)
        return a < 1.0 ? 1.0 - a : 0.0
    }

    @inline(__always) private static func clip8(_ v: Int) -> UInt8 {
        if v >= ((1 << precisionBits) << 8) { return 255 }
        if v <= 0 { return 0 }
        return UInt8(truncatingIfNeeded: v >> precisionBits)
    }

    /// - Parameters:
    ///   - pixels: RGBX bytes, `width * height * 4`, rows tightly packed.
    /// - Returns: RGBX bytes of `outWidth * outHeight * 4` (X channel set to 255).
    static func resize(pixels: [UInt8], width: Int, height: Int, outWidth: Int, outHeight: Int) -> [UInt8] {
        precondition(pixels.count >= width * height * 4)
        let needHorizontal = width != outWidth
        let needVertical = height != outHeight
        guard needHorizontal || needVertical else { return pixels }

        // Pillow (ImagingResampleInner): if the height shrinks more than twice as much as the width,
        // the vertical pass runs first. The order changes rounding, so it is mirrored exactly.
        let horizontalFirst = !((height - outHeight) > 0 && (height - outHeight) > (width - outWidth) * 2)

        if horizontalFirst {
            guard needHorizontal else {
                return verticalPass(pixels, width: width, coeffs: coefficients(inSize: height, outSize: outHeight), rowOffset: 0)
            }
            let hor = coefficients(inSize: width, outSize: outWidth)
            guard needVertical else {
                return horizontalPass(pixels, width: width, rows: height, rowOffset: 0, outWidth: outWidth, coeffs: hor)
            }
            let vert = coefficients(inSize: height, outSize: outHeight)
            let firstRow = vert.bounds.first!.min
            let lastRow = vert.bounds.last!.min + vert.bounds.last!.count
            let temp = horizontalPass(pixels, width: width, rows: lastRow - firstRow, rowOffset: firstRow,
                                      outWidth: outWidth, coeffs: hor)
            return verticalPass(temp, width: outWidth, coeffs: vert, rowOffset: firstRow)
        } else {
            let vert = coefficients(inSize: height, outSize: outHeight)
            let temp = verticalPass(pixels, width: width, coeffs: vert, rowOffset: 0)
            guard needHorizontal else { return temp }
            return horizontalPass(temp, width: width, rows: outHeight, rowOffset: 0,
                                  outWidth: outWidth, coeffs: coefficients(inSize: width, outSize: outWidth))
        }
    }

    /// Resamples `rows` rows starting at `rowOffset` from `width` to `outWidth` columns.
    private static func horizontalPass(_ pixels: [UInt8], width: Int, rows: Int, rowOffset: Int,
                                       outWidth: Int, coeffs hor: Coefficients) -> [UInt8] {
        let half = 1 << (precisionBits - 1)
        var out = [UInt8](repeating: 255, count: outWidth * rows * 4)
        pixels.withUnsafeBufferPointer { src in
            hor.weights.withUnsafeBufferPointer { kk in
                out.withUnsafeMutableBufferPointer { dst in
                  parallelRows(rows) { range in
                    for yy in range {
                        let inRow = (yy + rowOffset) * width * 4
                        let outRow = yy * outWidth * 4
                        for xx in 0..<outWidth {
                            let (xmin, count) = hor.bounds[xx]
                            let kBase = xx * hor.kernelSize
                            var s0 = half, s1 = half, s2 = half
                            for x in 0..<count {
                                let w = kk[kBase + x]
                                let p = inRow + (x + xmin) * 4
                                s0 += Int(src[p]) * w
                                s1 += Int(src[p + 1]) * w
                                s2 += Int(src[p + 2]) * w
                            }
                            let o = outRow + xx * 4
                            dst[o] = clip8(s0); dst[o + 1] = clip8(s1); dst[o + 2] = clip8(s2); dst[o + 3] = 255
                        }
                    }
                  }
                }
            }
        }
        return out
    }

    /// Resamples rows with `vert` (whose bounds are in source rows; `rowOffset` = first row present in `pixels`).
    private static func verticalPass(_ pixels: [UInt8], width: Int, coeffs vert: Coefficients, rowOffset: Int) -> [UInt8] {
        let half = 1 << (precisionBits - 1)
        let outHeight = vert.bounds.count
        var out = [UInt8](repeating: 255, count: width * outHeight * 4)
        pixels.withUnsafeBufferPointer { src in
            vert.weights.withUnsafeBufferPointer { kk in
                out.withUnsafeMutableBufferPointer { dst in
                  parallelRows(outHeight) { range in
                    for yy in range {
                        let (ymin, count) = vert.bounds[yy]
                        let kBase = yy * vert.kernelSize
                        for xx in 0..<width {
                            var s0 = half, s1 = half, s2 = half
                            for y in 0..<count {
                                let w = kk[kBase + y]
                                let p = ((y + ymin - rowOffset) * width + xx) * 4
                                s0 += Int(src[p]) * w
                                s1 += Int(src[p + 1]) * w
                                s2 += Int(src[p + 2]) * w
                            }
                            let o = (yy * width + xx) * 4
                            dst[o] = clip8(s0); dst[o + 1] = clip8(s1); dst[o + 2] = clip8(s2); dst[o + 3] = 255
                        }
                    }
                  }
                }
            }
        }
        return out
    }

    /// Splits `count` output rows into contiguous chunks processed on all cores.
    /// Every output row depends only on read-only inputs and is written by exactly one chunk,
    /// so the result is identical to the sequential loop (bit-exact, deterministic).
    private static func parallelRows(_ count: Int, _ body: (Range<Int>) -> Void) {
        guard count > 0 else { return }
        let chunks = min(count, max(1, ProcessInfo.processInfo.activeProcessorCount * 4))
        DispatchQueue.concurrentPerform(iterations: chunks) { c in
            body((count * c / chunks)..<(count * (c + 1) / chunks))
        }
    }
}
