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

/// What the editor receives after a photo analysis by the vision model.
/// Always an estimate: the editor says so and lets the user correct every value.
struct MealEstimate: Equatable, Sendable {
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

    /// Gemini model id that produced the estimate.
    var model: String
    var mealName: String?
    var items: [FoodItem]
    var calories: Double
    var weightGrams: Double
    var proteinGrams: Double
    var carbsGrams: Double
    var fatGrams: Double
    var confidence: Confidence?
    var notes: String?
    var milliseconds: Double

    var rawValues: [Double] { [calories, weightGrams, proteinGrams, carbsGrams, fatGrams] }
    var modelLabel: String { model }

    /// Totals are always the sum of the items, so the list and the numbers never disagree.
    init(model: String, mealName: String?, items: [FoodItem], confidence: Confidence?, notes: String?, milliseconds: Double) {
        self.model = model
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
}
