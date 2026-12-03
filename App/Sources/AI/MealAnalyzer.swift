import Foundation
import UIKit

/// Photo → upright JPEG (≤ 1024 px) → Gemini vision analysis.
/// "No food on the photo" and missing keys are errors: the app never invents numbers.
enum MealAnalyzer {
    static func prepareJPEG(_ input: LoggingRequest.PhotoInput) -> Data? {
        switch input {
        case .camera(let image):
            return GeminiVisionService.prepareJPEG(image)
        case .library(let data):
            guard let image = UIImage(data: data) else { return nil }
            return GeminiVisionService.prepareJPEG(image)
        }
    }

    static func analyze(jpeg: Data, correction: String? = nil, previous: MealEstimate? = nil) async throws -> MealEstimate {
        try await GeminiVisionService.shared.analyze(jpeg: jpeg, correction: correction, previous: previous)
    }
}
