import Foundation

/// One food recognised on the plate, with its own portion and macros.
struct FoodItem: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var portion: String
    var grams: Double
    var calories: Double
    var proteinGrams: Double
    var carbsGrams: Double
    var fatGrams: Double

    private enum CodingKeys: String, CodingKey {
        case name, portion, grams, calories, proteinGrams, carbsGrams, fatGrams
    }
}

/// What the editor receives after a photo analysis, whichever engine produced it.
/// Always an estimate: the editor shows where it came from and lets the user correct every value.
struct MealEstimate: Equatable, Sendable {
    enum Engine: Equatable, Sendable {
        /// Vision language model (food recognition + per-ingredient portions).
        case vision(model: String)
        /// On-device CalorieK regressor (5 numbers, no food names). Used offline or without an API key.
        case calorieK(NutritionPrediction)
    }

    enum Confidence: String, Codable, Sendable {
        case low, medium, high

        var label: String {
            switch self {
            case .low: return "faible"
            case .medium: return "moyenne"
            case .high: return "élevée"
            }
        }
    }

    var engine: Engine
    var mealName: String?
    var items: [FoodItem]
    var calories: Double
    var weightGrams: Double
    var proteinGrams: Double
    var carbsGrams: Double
    var fatGrams: Double
    var confidence: Confidence?
    var notes: String?
    /// Why the vision model was not used (e.g. offline), shown to the user.
    var fallbackReason: String?
    var milliseconds: Double
    /// CalorieK's own prediction for the same photo, run in parallel with the vision model.
    var calorieKOpinion: NutritionPrediction?

    var rawValues: [Double] { [calories, weightGrams, proteinGrams, carbsGrams, fatGrams] }

    var modelLabel: String {
        switch engine {
        case .vision(let model): return model
        case .calorieK(let p): return "CalorieK \(p.modelVersion)"
        }
    }

    /// Totals are always the sum of the items, so the list and the numbers never disagree.
    init(engine: Engine, mealName: String?, items: [FoodItem], confidence: Confidence?, notes: String?, milliseconds: Double) {
        self.engine = engine
        self.mealName = mealName
        self.items = items
        self.calories = items.reduce(0) { $0 + $1.calories }
        self.weightGrams = items.reduce(0) { $0 + $1.grams }
        self.proteinGrams = items.reduce(0) { $0 + $1.proteinGrams }
        self.carbsGrams = items.reduce(0) { $0 + $1.carbsGrams }
        self.fatGrams = items.reduce(0) { $0 + $1.fatGrams }
        self.confidence = confidence
        self.notes = notes
        self.milliseconds = milliseconds
    }

    init(calorieK p: NutritionPrediction, fallbackReason: String?) {
        engine = .calorieK(p)
        mealName = nil
        items = []
        calories = p.calories
        weightGrams = p.weightGrams
        proteinGrams = p.proteinGrams
        carbsGrams = p.carbsGrams
        fatGrams = p.fatGrams
        confidence = nil
        notes = nil
        self.fallbackReason = fallbackReason
        milliseconds = p.preprocessingMilliseconds + p.inferenceMilliseconds
    }
}
