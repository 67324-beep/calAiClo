import Foundation
import UIKit

/// Chooses the engine for a photo:
/// 1. Gemini vision (food names + per-item portions) when an API key is saved;
/// 2. on-device CalorieK when there is no key or the network/service fails — the editor says so.
/// "No food on the photo" is never papered over with a CalorieK number.
enum MealAnalyzer {
    struct Photo: Sendable {
        let jpeg: Data          // upright, ≤ 1024 px, for the vision model
        let original: Original  // full resolution, for CalorieK's exact preprocessing

        enum Original: @unchecked Sendable {
            case image(UIImage)
            case data(Data)
        }
    }

    static func preparePhoto(_ input: LoggingRequest.PhotoInput) -> Photo? {
        switch input {
        case .camera(let image):
            guard let jpeg = GeminiVisionService.prepareJPEG(image) else { return nil }
            return Photo(jpeg: jpeg, original: .image(image))
        case .library(let data):
            guard let image = UIImage(data: data), let jpeg = GeminiVisionService.prepareJPEG(image) else { return nil }
            return Photo(jpeg: jpeg, original: .data(data))
        }
    }

    /// Runs Gemini (cloud) and CalorieK (on-device) at the same time on the same photo.
    /// Gemini's result is the main estimate and carries CalorieK's numbers as a second opinion;
    /// if Gemini is unavailable, CalorieK's result is used on its own with the reason shown.
    static func analyze(_ photo: Photo) async throws -> MealEstimate {
        guard VisionSettings.hasAPIKey else {
            let prediction = try await calorieK(photo)
            return MealEstimate(calorieK: prediction, fallbackReason: "Reconnaissance des aliments désactivée : ajoutez une clé Gemini gratuite dans Réglages → Analyse IA. Estimation CalorieK seule, peu fiable hors plateaux de cantine.")
        }

        async let cloudResult = capture { try await GeminiVisionService.shared.analyze(jpeg: photo.jpeg) }
        async let localResult = capture { try await calorieK(photo) }
        let (cloud, local) = await (cloudResult, localResult)

        switch cloud {
        case .success(var estimate):
            estimate.calorieKOpinion = try? local.get()
            return estimate
        case .failure(let error):
            guard let visionError = error as? GeminiVisionService.VisionError, visionError.allowsOfflineFallback else {
                throw error   // e.g. no food on the photo: never replaced by a CalorieK number
            }
            guard case .success(let prediction) = local else { throw visionError }
            return MealEstimate(calorieK: prediction, fallbackReason: "\(visionError.localizedDescription) Estimation CalorieK seule à la place.")
        }
    }

    private static func calorieK(_ photo: Photo) async throws -> NutritionPrediction {
        switch photo.original {
        case .image(let image): return try await CalorieKService.shared.analyze(image: image)
        case .data(let data): return try await CalorieKService.shared.analyze(imageData: data)
        }
    }

    private static func capture<T>(_ body: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await body()) } catch { return .failure(error) }
    }
}
