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

    static func analyze(_ photo: Photo, correction: String? = nil, previous: MealEstimate? = nil) async throws -> MealEstimate {
        guard VisionSettings.hasAPIKey else {
            return try await onDevice(photo, reason: "Reconnaissance des aliments désactivée : ajoutez une clé Gemini gratuite dans Réglages → Analyse IA. Estimation CalorieK hors ligne, peu fiable hors plateaux de cantine.")
        }
        do {
            return try await GeminiVisionService.shared.analyze(jpeg: photo.jpeg, correction: correction, previous: previous)
        } catch let visionError as GeminiVisionService.VisionError where visionError.allowsOfflineFallback {
            do {
                return try await onDevice(photo, reason: "\(visionError.localizedDescription) Estimation CalorieK hors ligne à la place.")
            } catch {
                throw visionError   // the cloud error is the one the user can act on
            }
        }
    }

    private static func onDevice(_ photo: Photo, reason: String) async throws -> MealEstimate {
        let prediction: NutritionPrediction
        switch photo.original {
        case .image(let image): prediction = try await CalorieKService.shared.analyze(image: image)
        case .data(let data): prediction = try await CalorieKService.shared.analyze(imageData: data)
        }
        return MealEstimate(calorieK: prediction, fallbackReason: reason)
    }
}
