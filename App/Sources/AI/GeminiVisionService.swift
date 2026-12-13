import Foundation
import UIKit

/// Recognises the foods on a photo and estimates each portion with a Google Gemini vision model
/// (generateContent REST API, user's own key — the free tier is enough for personal use).
/// Returns a `MealEstimate` whose totals are the sum of the recognised items.
///
/// The photo leaves the device only when the user has saved a key in Settings.
actor GeminiVisionService {
    static let shared = GeminiVisionService()

    static let baseURL = "https://generativelanguage.googleapis.com/v1beta/models/"
    /// 1024 px long side ≈ 2 image tiles (258 tokens each): enough detail for portions, cheap quota.
    static let maxImageSide: CGFloat = 1024

    enum VisionError: LocalizedError, Equatable {
        case noAPIKey
        case invalidImage
        case offline(String)
        case invalidKey
        case quotaExhausted
        case http(Int, String)
        case blocked(String)
        case truncated
        case invalidResponse(String)
        case noFood(String)

        var errorDescription: String? {
            switch self {
            case .noAPIKey: return "Aucune clé Gemini enregistrée (Réglages → Analyse IA)."
            case .invalidImage: return "La photo n'a pas pu être préparée."
            case .offline(let d): return "Pas de connexion : \(d)"
            case .invalidKey: return "Clé Gemini refusée. Vérifiez-la dans Réglages → Analyse IA."
            case .quotaExhausted: return "Quota gratuit Gemini épuisé pour aujourd'hui sur tous les modèles (il se recharge à 9 h, heure de Paris)."
            case .http(let code, let message): return "Erreur Gemini (\(code)) : \(message)"
            case .blocked(let reason): return "Gemini a refusé d'analyser cette photo (\(reason))."
            case .truncated: return "Réponse incomplète du modèle."
            case .invalidResponse(let d): return "Réponse illisible du modèle : \(d)"
            case .noFood(let d): return d.isEmpty ? "Aucun aliment détecté sur la photo." : "Aucun aliment détecté : \(d)"
            }
        }

        /// Network/service problems where the on-device model is a sensible fallback.
        var allowsOfflineFallback: Bool {
            switch self {
            case .noFood, .invalidImage: return false
            default: return true
            }
        }
    }

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// Set when the server rejects `responseJsonSchema`; later calls put the schema in the prompt instead.
    private var schemaFieldUnsupported = false

    // MARK: - Public

    /// Analyses a meal from a photo (`jpeg`) or, without a photo, from what the user typed (`description`,
    /// e.g. "une assiette de pâtes carbonara").
    /// - Parameter correction: optional free text from the user ("c'était 2 œufs, sans huile") together
    ///   with the previous estimate, to redo the analysis.
    func analyze(jpeg: Data? = nil, description: String? = nil, correction: String? = nil,
                 previous: MealEstimate? = nil) async throws -> MealEstimate {
        guard let key = VisionSettings.apiKey, !key.isEmpty else { throw VisionError.noAPIKey }
        let description = description?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard jpeg != nil || !(description ?? "").isEmpty else { throw VisionError.invalidImage }
        let deep = VisionSettings.deepAnalysis
        let t0 = DispatchTime.now()
        var lastError: VisionError = .quotaExhausted
        for model in VisionSettings.model.fallbackChain {
            do {
                let data = try await generate(jpeg: jpeg, description: description, model: model, deep: deep,
                                              correction: correction,
                                              previous: previous, key: key)
                let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1_000_000
                return try Self.parse(data, model: model, milliseconds: ms)
            } catch VisionError.quotaExhausted {
                lastError = .quotaExhausted   // each model has its own free quota: try the next one
                continue
            }
        }
        throw lastError
    }

    /// Upright JPEG, long side ≤ 1024 px. `UIImage.draw` applies the EXIF/UIImage orientation.
    static func prepareJPEG(_ image: UIImage) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxImageSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.jpegData(compressionQuality: 0.85)
    }

    // MARK: - HTTP

    private func generate(jpeg: Data?, description: String?, model: VisionModel, deep: Bool, correction: String?,
                          previous: MealEstimate?, key: String) async throws -> Data {
        do {
            let body = try Self.requestBody(jpeg: jpeg, description: description, model: model, deep: deep, correction: correction,
                                            previous: previous, schemaInConfig: !schemaFieldUnsupported)
            return try await send(body: body, model: model, key: key)
        } catch VisionError.http(400, let message) where !schemaFieldUnsupported && message.localizedCaseInsensitiveContains("schema") {
            schemaFieldUnsupported = true
            let body = try Self.requestBody(jpeg: jpeg, description: description, model: model, deep: deep, correction: correction,
                                            previous: previous, schemaInConfig: false)
            return try await send(body: body, model: model, key: key)
        }
    }

    private func send(body: Data, model: VisionModel, key: String) async throws -> Data {
        guard let url = URL(string: Self.baseURL + model.rawValue + ":generateContent") else {
            throw VisionError.invalidResponse("URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")

        var attempt = 0
        while true {
            attempt += 1
            let result: (Data, URLResponse)
            do {
                result = try await session.data(for: request)
            } catch let error as URLError {
                if attempt < 3, [.timedOut, .networkConnectionLost].contains(error.code) { continue }
                throw VisionError.offline(error.localizedDescription)
            } catch {
                throw VisionError.offline(error.localizedDescription)
            }
            let (data, response) = result
            guard let http = response as? HTTPURLResponse else { throw VisionError.invalidResponse("pas de réponse HTTP") }
            if http.statusCode == 200 { return data }

            let (status, message) = Self.apiError(data)
            if status == "RESOURCE_EXHAUSTED" || http.statusCode == 429 {
                // Per-minute limits clear quickly; a daily quota does not — move to the next model.
                if attempt < 2, !message.localizedCaseInsensitiveContains("per day") {
                    try await Task.sleep(nanoseconds: 4_000_000_000)
                    continue
                }
                throw VisionError.quotaExhausted
            }
            if message.localizedCaseInsensitiveContains("api key") || http.statusCode == 401 || http.statusCode == 403 {
                throw VisionError.invalidKey
            }
            if (http.statusCode == 500 || http.statusCode == 503) && attempt < 3 {
                try await Task.sleep(nanoseconds: UInt64(attempt) * 1_500_000_000)
                continue
            }
            throw VisionError.http(http.statusCode, message)
        }
    }

    /// Google error envelope: {"error": {"code": 429, "message": "...", "status": "RESOURCE_EXHAUSTED"}}.
    private static func apiError(_ data: Data) -> (status: String, message: String) {
        struct Envelope: Decodable {
            struct E: Decodable { let message: String?; let status: String? }
            let error: E
        }
        if let e = try? JSONDecoder().decode(Envelope.self, from: data) {
            return (e.error.status ?? "", e.error.message ?? "")
        }
        return ("", String(data: data.prefix(300), encoding: .utf8) ?? "")
    }

    // MARK: - Request

    static let systemPrompt = """
    Tu es nutritionniste, expert en estimation des portions. On te donne la photo d'un repas, ou à défaut \
    sa description écrite par l'utilisateur.
    1. Identifie chaque aliment et boisson visible, séparément, nommé précisément en français.
    2. Estime le poids de chacun en grammes avec les indices visuels (assiette plate ≈ 26 cm, assiette \
    à dessert ≈ 20 cm, couverts, mains, contenants, épaisseur). Sans photo, prends les quantités indiquées \
    dans la description, sinon une portion standard pour un adulte en France. Décris la portion en mots simples.
    3. Ajoute comme éléments séparés les calories cachées probables (huile, beurre, sauce, sucre).
    4. Calcule calories, protéines, glucides, lipides de chaque élément avec des valeurs de référence \
    (CIQUAL, USDA). Calories cohérentes avec les macros (4/4/9 kcal par g). Étiquette lisible : utilise-la.
    5. Donne un nom court au repas.
    6. Aucun aliment ni boisson : contains_food = false, items vide, explique dans notes.
    Vise la valeur la plus probable, ni prudente ni généreuse. confidence : low, medium ou high. \
    notes : une phrase sur ce qui est incertain, sinon chaîne vide.
    """

    static let schema: [String: Any] = {
        let number: [String: Any] = ["type": "number"]
        let item: [String: Any] = [
            "type": "object",
            "additionalProperties": false,
            "required": ["name", "portion", "grams", "calories", "protein_g", "carbs_g", "fat_g"],
            "properties": [
                "name": ["type": "string"],
                "portion": ["type": "string"],
                "grams": number,
                "calories": number,
                "protein_g": number,
                "carbs_g": number,
                "fat_g": number,
            ],
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "required": ["contains_food", "meal_name", "items", "confidence", "notes"],
            "properties": [
                "contains_food": ["type": "boolean"],
                "meal_name": ["type": "string"],
                "items": ["type": "array", "items": item],
                "confidence": ["type": "string", "enum": ["low", "medium", "high"]],
                "notes": ["type": "string"],
            ],
        ]
    }()

    static func requestBody(jpeg: Data?, description: String? = nil, model: VisionModel, deep: Bool,
                            correction: String?, previous: MealEstimate?, schemaInConfig: Bool) throws -> Data {
        var text: String
        if jpeg == nil, let description, !description.isEmpty {
            text = "Pas de photo. Repas décrit par l'utilisateur : « \(description) ». "
                + "Analyse ce repas et renvoie uniquement le JSON demandé."
        } else {
            text = "Analyse ce repas et renvoie uniquement le JSON demandé."
        }
        if !schemaInConfig,
           let schemaJSON = try? JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys]),
           let schemaText = String(data: schemaJSON, encoding: .utf8) {
            text += "\nSchéma JSON à respecter exactement :\n\(schemaText)"
        }
        if let correction, !correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let previous {
                let list = previous.items.map { "- \($0.name) : \(Int($0.grams.rounded())) g, \(Int($0.calories.rounded())) kcal" }
                    .joined(separator: "\n")
                text += "\n\nTon estimation précédente :\n\(list.isEmpty ? "(aucun élément)" : list)"
            }
            text += "\n\nCorrection de l'utilisateur, à respecter en priorité : \(correction)"
        }

        var generationConfig: [String: Any] = [
            "responseMimeType": "application/json",
            "maxOutputTokens": 8192,
            "thinkingConfig": ["thinkingLevel": deep ? "high" : model.fastThinkingLevel],
        ]
        if schemaInConfig {
            generationConfig["responseJsonSchema"] = schema
        }
        var parts: [[String: Any]] = []
        if let jpeg {
            parts.append(["inline_data": ["mime_type": "image/jpeg", "data": jpeg.base64EncodedString()]])
        }
        parts.append(["text": text])
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": systemPrompt]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": generationConfig,
        ]
        return try JSONSerialization.data(withJSONObject: body)
    }

    // MARK: - Response

    private struct APIResponse: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable { let text: String?; let thought: Bool? }
                let parts: [Part]?
            }
            let content: Content?
            let finishReason: String?
        }
        struct PromptFeedback: Decodable { let blockReason: String? }
        let candidates: [Candidate]?
        let promptFeedback: PromptFeedback?
    }

    private struct Payload: Decodable {
        struct Item: Decodable {
            let name: String
            let portion: String
            let grams: Double
            let calories: Double
            let protein_g: Double
            let carbs_g: Double
            let fat_g: Double
        }
        let contains_food: Bool
        let meal_name: String
        let items: [Item]
        let confidence: String
        let notes: String
    }

    static func parse(_ data: Data, model: VisionModel, milliseconds: Double) throws -> MealEstimate {
        let response: APIResponse
        do {
            response = try JSONDecoder().decode(APIResponse.self, from: data)
        } catch {
            throw VisionError.invalidResponse("enveloppe")
        }
        if let reason = response.promptFeedback?.blockReason { throw VisionError.blocked(reason) }
        guard let candidate = response.candidates?.first else { throw VisionError.invalidResponse("aucun candidat") }
        switch candidate.finishReason {
        case "MAX_TOKENS": throw VisionError.truncated
        case "SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII", "RECITATION": throw VisionError.blocked(candidate.finishReason ?? "")
        default: break
        }
        let text = (candidate.content?.parts ?? []).filter { $0.thought != true }.compactMap(\.text).joined()
        guard let json = extractJSON(text).data(using: .utf8) else { throw VisionError.invalidResponse("aucun texte") }
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: json)
        } catch {
            throw VisionError.invalidResponse("JSON hors schéma")
        }
        guard payload.contains_food, !payload.items.isEmpty else { throw VisionError.noFood(payload.notes) }

        func clean(_ v: Double) -> Double { v.isFinite ? max(0, v) : 0 }
        let items = payload.items.map {
            FoodItem(name: $0.name, portion: $0.portion, grams: clean($0.grams), calories: clean($0.calories),
                     proteinGrams: clean($0.protein_g), carbsGrams: clean($0.carbs_g), fatGrams: clean($0.fat_g))
        }
        let notes = payload.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return MealEstimate(model: model.rawValue,
                            mealName: payload.meal_name.isEmpty ? nil : payload.meal_name,
                            items: items,
                            confidence: MealEstimate.Confidence(rawValue: payload.confidence.lowercased()),
                            notes: notes.isEmpty ? nil : notes,
                            milliseconds: milliseconds)
    }

    /// Keeps the outermost {...} in case the model wraps the JSON in a code fence.
    private static func extractJSON(_ text: String) -> String {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return text }
        return String(text[start...end])
    }
}
