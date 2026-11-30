import Foundation

/// The five values returned by CalorieK, in the model's own units. This is an *estimate*:
/// the model card reports a 90 % conformal interval of ±118.95 kcal on Nutrition5k.
struct NutritionPrediction: Equatable, Codable, Sendable {
    /// Order of the Core ML output `nutrition[1, 5]` (config.json "tasks"). Never reorder.
    static let outputOrder = ["calories_kcal", "mass_g", "protein_g", "carbohydrate_g", "fat_g"]
    static let defaultInterval90Kcal = 118.95

    var calories: Double
    var weightGrams: Double
    var proteinGrams: Double
    var carbsGrams: Double
    var fatGrams: Double

    /// Half-width of the 90 % calorie interval from calibration.json (or the model metadata).
    var calorieInterval90: Double
    var modelVersion: String
    var preprocessingMilliseconds: Double
    var inferenceMilliseconds: Double

    /// Maps the raw model output to named fields. The only place the output order is interpreted.
    init(rawOutput: [Float],
         calorieInterval90: Double = NutritionPrediction.defaultInterval90Kcal,
         modelVersion: String,
         preprocessingMilliseconds: Double,
         inferenceMilliseconds: Double) throws {
        guard rawOutput.count == Self.outputOrder.count else {
            throw CalorieKError.invalidOutput("expected 5 values, got \(rawOutput.count)")
        }
        guard rawOutput.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw CalorieKError.invalidOutput("non-finite or negative value: \(rawOutput)")
        }
        calories = Double(rawOutput[0])
        weightGrams = Double(rawOutput[1])
        proteinGrams = Double(rawOutput[2])
        carbsGrams = Double(rawOutput[3])
        fatGrams = Double(rawOutput[4])
        self.calorieInterval90 = calorieInterval90
        self.modelVersion = modelVersion
        self.preprocessingMilliseconds = preprocessingMilliseconds
        self.inferenceMilliseconds = inferenceMilliseconds
    }

    var rawValues: [Double] { [calories, weightGrams, proteinGrams, carbsGrams, fatGrams] }
}

enum CalorieKError: LocalizedError, Equatable {
    case modelNotFound
    case modelLoadFailed(String)
    case incompatibleModel(String)
    case invalidImage(String)
    case predictionFailed(String)
    case invalidOutput(String)

    var errorDescription: String? {
        switch self {
        case .modelNotFound:
            return "Le modèle CalorieK n'est pas installé dans l'application. Reconstruisez l'app avec le fichier CalorieK.mlpackage (voir docs/MODEL.md)."
        case .modelLoadFailed(let d): return "Impossible de charger le modèle CalorieK : \(d)"
        case .incompatibleModel(let d): return "Le modèle installé n'a pas le format attendu : \(d)"
        case .invalidImage(let d): return "Image illisible : \(d)"
        case .predictionFailed(let d): return "L'analyse a échoué : \(d)"
        case .invalidOutput(let d): return "Le modèle a renvoyé une sortie invalide : \(d)"
        }
    }
}
