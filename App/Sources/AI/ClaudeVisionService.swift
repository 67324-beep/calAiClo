import Foundation
import UIKit

/// Recognises the foods on a photo and estimates each portion with a Claude vision model
/// (Messages API, raw HTTP — there is no official Swift SDK). Returns a `MealEstimate` whose
/// totals are the sum of the recognised items.
///
/// The photo leaves the device only when the user has saved their own API key in Settings.
actor ClaudeVisionService {
    static let shared = ClaudeVisionService()

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"
    /// Claude downsizes anything larger; sending more only costs upload time.
    static let maxImageSide: CGFloat = 1568

    enum VisionError: LocalizedError, Equatable {
        case noAPIKey
        case invalidImage
        case offline(String)
        case http(Int, String)
        case refusal
        case truncated
        case invalidResponse(String)
        case noFood(String)

        var errorDescription: String? {
            switch self {
            case .noAPIKey: return "Aucune clé API enregistrée (Réglages → Analyse IA)."
            case .invalidImage: return "La photo n'a pas pu être préparée."
            case .offline(let d): return "Pas de connexion : \(d)"
            case .http(401, _): return "Clé API refusée (401). Vérifiez-la dans Réglages → Analyse IA."
            case .http(429, _): return "Trop de requêtes (429). Réessayez dans un instant."
            case .http(let code, let message): return "Erreur du service d'analyse (\(code)) : \(message)"
            case .refusal: return "Le modèle a refusé d'analyser cette photo."
            case .truncated: return "Réponse incomplète du modèle."
            case .invalidResponse(let d): return "Réponse illisible du modèle : \(d)"
            case .noFood(let d): return d.isEmpty ? "Aucun aliment détecté sur la photo." : "Aucun aliment détecté : \(d)"
            }
        }

        /// Network/server problems where the on-device model is a sensible fallback.
        var allowsOfflineFallback: Bool {
            switch self {
            case .noFood, .invalidImage: return false
            default: return true
            }
        }
    }

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 90
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    // MARK: - Public

    /// - Parameter correction: optional free text from the user ("c'était 2 œufs, sans huile") together
    ///   with the previous estimate, to redo the analysis CalAI-style.
    func analyze(jpeg: Data, correction: String? = nil, previous: MealEstimate? = nil) async throws -> MealEstimate {
        guard let key = VisionSettings.apiKey, !key.isEmpty else { throw VisionError.noAPIKey }
        let model = VisionSettings.model
        let body = try Self.requestBody(jpeg: jpeg, model: model, deep: VisionSettings.deepAnalysis,
                                        correction: correction, previous: previous)
        let t0 = DispatchTime.now()
        let data = try await send(body: body, key: key, model: model)
        let ms = CalorieKEngine.ms(t0, DispatchTime.now())
        return try Self.parse(data, milliseconds: ms)
    }

    /// Upright, ≤ 1568 px JPEG. `UIImage.draw` applies the EXIF/UIImage orientation.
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

    private func send(body: Data, key: String, model: VisionModel) async throws -> Data {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if model.supportsServerFallback {
            request.setValue(Self.fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }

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

            let retryable = http.statusCode == 408 || http.statusCode == 429 || http.statusCode >= 500
            let shouldRetry = (http.value(forHTTPHeaderField: "x-should-retry") ?? "true") != "false"
            if retryable, shouldRetry, attempt < 3 {
                let wait = Double(http.value(forHTTPHeaderField: "retry-after") ?? "") ?? Double(attempt) * 1.5
                try await Task.sleep(nanoseconds: UInt64(min(wait, 10) * 1_000_000_000))
                continue
            }
            throw VisionError.http(http.statusCode, Self.apiErrorMessage(data))
        }
    }

    private static func apiErrorMessage(_ data: Data) -> String {
        struct Envelope: Decodable { struct E: Decodable { let message: String }; let error: E }
        if let e = try? JSONDecoder().decode(Envelope.self, from: data) { return e.error.message }
        return String(data: data.prefix(300), encoding: .utf8) ?? ""
    }

    // MARK: - Request

    static let systemPrompt = """
    Tu es un nutritionniste expert en estimation visuelle des portions. On te donne la photo d'un repas.

    1. Identifie chaque aliment et boisson visible, séparément (ex. « riz basmati », « blanc de poulet grillé », \
    « sauce curry », « huile de cuisson »). Nomme-les en français, précisément.
    2. Estime le poids de chaque élément en grammes à partir des indices visuels : taille de l'assiette \
    (≈ 26 cm pour une assiette plate, ≈ 20 cm pour une assiette à dessert), couverts, mains, contenants, \
    épaisseur et volume. Décris la portion en mots simples (ex. « 1 tasse », « 2 tranches »).
    3. Compte les calories cachées probables (huile, beurre, sauces, vinaigrette, sucre) comme éléments séparés \
    quand la préparation le laisse supposer.
    4. Calcule calories, protéines, glucides et lipides de chaque élément à partir de valeurs de référence \
    (CIQUAL, USDA) pour le poids estimé. Les calories doivent être cohérentes avec les macros (4/4/9 kcal par g).
    5. Pour un produit emballé dont l'étiquette est lisible, utilise les valeurs de l'étiquette.
    6. Donne un nom court au repas (ex. « Poulet curry et riz »).
    7. Si la photo ne montre aucun aliment ni boisson, mets contains_food à false, items vide, et explique \
    dans notes ce que tu vois.

    Sois juste, ni prudent ni généreux : vise la valeur la plus probable. Indique ta confiance globale \
    (low, medium, high) et, dans notes, une phrase sur ce qui est incertain (sinon chaîne vide).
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

    static func requestBody(jpeg: Data, model: VisionModel, deep: Bool,
                            correction: String?, previous: MealEstimate?) throws -> Data {
        var text = "Analyse ce repas et renvoie le JSON demandé."
        if let correction, !correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let previous {
                let list = previous.items.map { "- \($0.name) : \(Int($0.grams.rounded())) g, \(Int($0.calories.rounded())) kcal" }
                    .joined(separator: "\n")
                text += "\n\nTon estimation précédente était :\n\(list.isEmpty ? "(aucun élément)" : list)"
            }
            text += "\n\nCorrection de l'utilisateur, à respecter en priorité : \(correction)"
        }

        var body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": 16000,
            "system": systemPrompt,
            "output_config": [
                "effort": deep ? "high" : "low",
                "format": ["type": "json_schema", "schema": schema],
            ],
            "messages": [[
                "role": "user",
                "content": [
                    ["type": "image",
                     "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]],
                    ["type": "text", "text": text],
                ],
            ]],
        ]
        if model.supportsServerFallback {
            body["fallbacks"] = "default"
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    // MARK: - Response

    private struct APIResponse: Decodable {
        struct Block: Decodable { let type: String; let text: String? }
        let model: String?
        let stop_reason: String?
        let content: [Block]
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

    static func parse(_ data: Data, milliseconds: Double) throws -> MealEstimate {
        let response: APIResponse
        do {
            response = try JSONDecoder().decode(APIResponse.self, from: data)
        } catch {
            throw VisionError.invalidResponse("enveloppe")
        }
        switch response.stop_reason {
        case "refusal": throw VisionError.refusal
        case "max_tokens": throw VisionError.truncated
        default: break
        }
        guard let text = response.content.last(where: { $0.type == "text" })?.text,
              let json = text.data(using: .utf8) else {
            throw VisionError.invalidResponse("aucun texte")
        }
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
        return MealEstimate(engine: .vision(model: response.model ?? VisionSettings.model.rawValue),
                            mealName: payload.meal_name.isEmpty ? nil : payload.meal_name,
                            items: items,
                            confidence: MealEstimate.Confidence(rawValue: payload.confidence),
                            notes: notes.isEmpty ? nil : notes,
                            milliseconds: milliseconds)
    }
}
