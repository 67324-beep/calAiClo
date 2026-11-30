import Foundation
import SwiftData

enum Sex: String, CaseIterable, Identifiable, Codable {
    case male, female
    var id: String { rawValue }
    var label: String { self == .male ? "Homme" : "Femme" }
}

enum ActivityLevel: String, CaseIterable, Identifiable, Codable {
    case sedentary, light, moderate, active
    var id: String { rawValue }
    var factor: Double {
        switch self {
        case .sedentary: return 1.2
        case .light: return 1.375
        case .moderate: return 1.55
        case .active: return 1.725
        }
    }
    var label: String {
        switch self {
        case .sedentary: return "Sédentaire"
        case .light: return "Légèrement actif"
        case .moderate: return "Actif"
        case .active: return "Très actif"
        }
    }
    var detail: String {
        switch self {
        case .sedentary: return "Peu ou pas de sport"
        case .light: return "1 à 3 séances par semaine"
        case .moderate: return "3 à 5 séances par semaine"
        case .active: return "6 séances ou plus par semaine"
        }
    }
}

enum Goal: String, CaseIterable, Identifiable, Codable {
    case lose, maintain, gain
    var id: String { rawValue }
    var label: String {
        switch self {
        case .lose: return "Perdre du poids"
        case .maintain: return "Maintenir"
        case .gain: return "Prendre du poids"
        }
    }
    var icon: String {
        switch self {
        case .lose: return "arrow.down.right"
        case .maintain: return "equal"
        case .gain: return "arrow.up.right"
        }
    }
}

struct NutritionTargets: Equatable {
    var calories: Int
    var protein: Int
    var carbs: Int
    var fat: Int

    /// Mifflin–St Jeor BMR × activity factor, adjusted for the goal.
    /// Protein 1.8 g/kg, fat 27 % of energy, carbs = remainder.
    static func compute(sex: Sex, age: Int, heightCm: Double, weightKg: Double,
                        activity: ActivityLevel, goal: Goal) -> NutritionTargets {
        let bmr = 10 * weightKg + 6.25 * heightCm - 5 * Double(age) + (sex == .male ? 5 : -161)
        var kcal = bmr * activity.factor
        switch goal {
        case .lose: kcal -= 500
        case .maintain: break
        case .gain: kcal += 300
        }
        kcal = max(kcal, sex == .male ? 1500 : 1200)
        let protein = 1.8 * weightKg
        let fat = kcal * 0.27 / 9
        let carbs = max((kcal - protein * 4 - fat * 9) / 4, 0)
        return NutritionTargets(calories: Int(kcal.rounded()), protein: Int(protein.rounded()),
                                carbs: Int(carbs.rounded()), fat: Int(fat.rounded()))
    }
}

@Model
final class UserProfile {
    var sexRaw: String
    var birthDate: Date
    var heightCm: Double
    var weightKg: Double
    var activityRaw: String
    var goalRaw: String
    var targetCalories: Int
    var targetProtein: Int
    var targetCarbs: Int
    var targetFat: Int
    var createdAt: Date

    init(sex: Sex, birthDate: Date, heightCm: Double, weightKg: Double, activity: ActivityLevel, goal: Goal) {
        self.sexRaw = sex.rawValue
        self.birthDate = birthDate
        self.heightCm = heightCm
        self.weightKg = weightKg
        self.activityRaw = activity.rawValue
        self.goalRaw = goal.rawValue
        self.targetCalories = 0
        self.targetProtein = 0
        self.targetCarbs = 0
        self.targetFat = 0
        self.createdAt = .now
        recomputeTargets()
    }

    var sex: Sex {
        get { Sex(rawValue: sexRaw) ?? .male }
        set { sexRaw = newValue.rawValue }
    }
    var activity: ActivityLevel {
        get { ActivityLevel(rawValue: activityRaw) ?? .light }
        set { activityRaw = newValue.rawValue }
    }
    var goal: Goal {
        get { Goal(rawValue: goalRaw) ?? .maintain }
        set { goalRaw = newValue.rawValue }
    }
    var age: Int {
        Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 30
    }
    var targets: NutritionTargets {
        NutritionTargets(calories: targetCalories, protein: targetProtein, carbs: targetCarbs, fat: targetFat)
    }

    func recomputeTargets() {
        let t = NutritionTargets.compute(sex: sex, age: age, heightCm: heightCm, weightKg: weightKg,
                                         activity: activity, goal: goal)
        targetCalories = t.calories
        targetProtein = t.protein
        targetCarbs = t.carbs
        targetFat = t.fat
    }
}

enum MealSource: String, Codable {
    case photo, manual
}

@Model
final class Meal {
    var id: UUID
    var createdAt: Date
    var name: String
    @Attribute(.externalStorage) var photoData: Data?

    /// Values for one serving as entered/confirmed by the user.
    var calories: Double
    var weightGrams: Double
    var proteinGrams: Double
    var carbsGrams: Double
    var fatGrams: Double
    var servings: Double
    var sourceRaw: String

    /// The untouched photo estimate (audit trail: what the model said vs what was logged).
    var estimatedCalories: Double?
    var estimatedWeightGrams: Double?
    var estimatedProteinGrams: Double?
    var estimatedCarbsGrams: Double?
    var estimatedFatGrams: Double?
    var modelVersion: String?
    var inferenceMilliseconds: Double?
    /// Foods recognised by the vision model (JSON-encoded [FoodItem]); nil for CalorieK/manual.
    var estimateItemsData: Data?

    init(name: String, createdAt: Date = .now, photoData: Data? = nil,
         calories: Double, weightGrams: Double, proteinGrams: Double, carbsGrams: Double, fatGrams: Double,
         servings: Double = 1, source: MealSource, estimate: MealEstimate? = nil) {
        self.id = UUID()
        self.createdAt = createdAt
        self.name = name
        self.photoData = photoData
        self.calories = calories
        self.weightGrams = weightGrams
        self.proteinGrams = proteinGrams
        self.carbsGrams = carbsGrams
        self.fatGrams = fatGrams
        self.servings = servings
        self.sourceRaw = source.rawValue
        self.estimatedCalories = estimate?.calories
        self.estimatedWeightGrams = estimate?.weightGrams
        self.estimatedProteinGrams = estimate?.proteinGrams
        self.estimatedCarbsGrams = estimate?.carbsGrams
        self.estimatedFatGrams = estimate?.fatGrams
        self.modelVersion = estimate?.modelLabel
        self.inferenceMilliseconds = estimate?.milliseconds
        if let items = estimate?.items, !items.isEmpty {
            self.estimateItemsData = try? JSONEncoder().encode(items)
        }
    }

    var source: MealSource { MealSource(rawValue: sourceRaw) ?? .manual }
    var estimateItems: [FoodItem] {
        estimateItemsData.flatMap { try? JSONDecoder().decode([FoodItem].self, from: $0) } ?? []
    }
    var totalCalories: Double { calories * servings }
    var totalProtein: Double { proteinGrams * servings }
    var totalCarbs: Double { carbsGrams * servings }
    var totalFat: Double { fatGrams * servings }
    var wasEdited: Bool {
        guard let estimatedCalories else { return false }
        return abs(estimatedCalories - calories) > 0.5
            || abs((estimatedProteinGrams ?? 0) - proteinGrams) > 0.5
            || abs((estimatedCarbsGrams ?? 0) - carbsGrams) > 0.5
            || abs((estimatedFatGrams ?? 0) - fatGrams) > 0.5
    }
}

@Model
final class WeightEntry {
    var date: Date
    var weightKg: Double

    init(date: Date = .now, weightKg: Double) {
        self.date = date
        self.weightKg = weightKg
    }
}

struct DayTotals {
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0

    init(meals: [Meal]) {
        for m in meals {
            calories += m.totalCalories
            protein += m.totalProtein
            carbs += m.totalCarbs
            fat += m.totalFat
        }
    }
}
