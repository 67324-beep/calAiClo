import Foundation
import UIKit

/// Photo → upright JPEG (≤ 1024 px) → Gemini vision analysis, or a typed description → Gemini.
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

    /// From a photo (`jpeg`) or, without one, from the meal the user typed (`description`).
    static func analyze(jpeg: Data? = nil, description: String? = nil, correction: String? = nil,
                        previous: MealEstimate? = nil) async throws -> MealEstimate {
        try await GeminiVisionService.shared.analyze(jpeg: jpeg, description: description,
                                                     correction: correction, previous: previous)
    }
}
