package com.example.calai.ai

import android.content.Context
import android.util.Base64
import com.example.calai.data.FoodItem
import com.example.calai.data.VisionModel
import com.example.calai.data.VisionSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL

/** What the editor receives after a photo analysis. Totals are always the sum of the items. */
data class MealEstimate(
    val model: String,
    val mealName: String?,
    val items: List<FoodItem>,
    val confidence: String?,
    val notes: String?,
    val milliseconds: Long,
) {
    val calories: Double get() = items.sumOf { it.calories }
    val weightGrams: Double get() = items.sumOf { it.grams }
    val proteinGrams: Double get() = items.sumOf { it.proteinGrams }
    val carbsGrams: Double get() = items.sumOf { it.carbsGrams }
    val fatGrams: Double get() = items.sumOf { it.fatGrams }

    val confidenceLabel: String?
        get() = when (confidence) {
            "low" -> "faible"
            "medium" -> "moyenne"
            "high" -> "élevée"
            else -> null
        }
}

class VisionException(val kind: Kind, message: String) : Exception(message) {
    enum class Kind { NoKey, InvalidImage, Offline, InvalidKey, Quota, Http, Blocked, Truncated, InvalidResponse, NoFood }
}

/**
 * Recognises the foods on a photo and estimates each portion with a Google Gemini vision model
 * (generateContent REST API, the user's own key: the free tier is enough for personal use).
 * The photo leaves the phone only when the user has saved a key in Settings.
 */
object GeminiVisionService {
    private const val BASE_URL = "https://generativelanguage.googleapis.com/v1beta/models/"
    private val json = Json { ignoreUnknownKeys = true }

    /** Set when the server rejects `responseJsonSchema`; later calls put the schema in the prompt instead. */
    @Volatile
    private var schemaFieldUnsupported = false

    /**
     * Analyses a meal from a photo ([jpeg]) or, without a photo, from what the user typed
     * ([description], e.g. "une assiette de pâtes carbonara").
     * @param correction optional free text from the user ("c'était 2 œufs, sans huile"), sent with the
     *   previous estimate to redo the analysis.
     */
    suspend fun analyze(
        context: Context,
        jpeg: ByteArray?,
        correction: String? = null,
        previous: MealEstimate? = null,
        description: String? = null,
    ): MealEstimate = withContext(Dispatchers.IO) {
        val key = VisionSettings.apiKey(context)
            ?: throw VisionException(VisionException.Kind.NoKey, "Aucune clé Gemini enregistrée (Réglages → Analyse IA).")
        val text = description?.trim().orEmpty()
        if (jpeg == null && text.isEmpty()) {
            throw VisionException(VisionException.Kind.InvalidImage, "Décrivez le repas à analyser.")
        }
        val deep = VisionSettings.deepAnalysis(context)
        val start = System.currentTimeMillis()
        for (model in VisionSettings.model(context).fallbackChain) {
            try {
                val body = generate(jpeg, text, model, deep, correction, previous, key)
                return@withContext parse(body, model, System.currentTimeMillis() - start)
            } catch (e: VisionException) {
                if (e.kind != VisionException.Kind.Quota) throw e
                // Each model has its own free quota: try the next one.
            }
        }
        throw VisionException(
            VisionException.Kind.Quota,
            "Quota gratuit Gemini épuisé pour aujourd'hui sur tous les modèles (il se recharge à 9 h, heure de Paris).",
        )
    }

    // ---- HTTP

    private suspend fun generate(
        jpeg: ByteArray?, description: String, model: VisionModel, deep: Boolean, correction: String?, previous: MealEstimate?, key: String,
    ): String {
        try {
            return send(requestBody(jpeg, description, model, deep, correction, previous, !schemaFieldUnsupported), model, key)
        } catch (e: VisionException) {
            val schemaRejected = e.kind == VisionException.Kind.Http && e.message?.contains("400") == true &&
                e.message?.contains("schema", ignoreCase = true) == true
            if (!schemaRejected || schemaFieldUnsupported) throw e
            schemaFieldUnsupported = true
            return send(requestBody(jpeg, description, model, deep, correction, previous, false), model, key)
        }
    }

    private suspend fun send(body: String, model: VisionModel, key: String): String {
        var attempt = 0
        while (true) {
            attempt++
            val (code, text) = try {
                post(BASE_URL + model.id + ":generateContent", key, body)
            } catch (e: SocketTimeoutException) {
                if (attempt < 3) continue
                throw VisionException(VisionException.Kind.Offline, "Pas de connexion : délai dépassé.")
            } catch (e: IOException) {
                // The analysis starts the moment the app comes back from the photo picker or the camera
                // app, while Android may still be restoring its network access: the first connection can
                // be reset or aborted. Retry before telling the user there is no connection.
                if (attempt < 3) {
                    delay(attempt * 1_000L)
                    continue
                }
                throw VisionException(
                    VisionException.Kind.Offline,
                    "Pas de connexion : ${e.message ?: e.javaClass.simpleName}",
                )
            }
            if (code == 200) return text

            val error = runCatching { json.decodeFromString(ErrorEnvelope.serializer(), text).error }.getOrNull()
            val status = error?.status.orEmpty()
            val message = error?.message ?: text.take(300)
            if (status == "RESOURCE_EXHAUSTED" || code == 429) {
                // Per-minute limits clear quickly; a daily quota does not: move to the next model.
                if (attempt < 2 && !message.contains("per day", ignoreCase = true)) {
                    delay(4_000)
                    continue
                }
                throw VisionException(VisionException.Kind.Quota, "Quota épuisé pour ${model.id}.")
            }
            if (message.contains("api key", ignoreCase = true) || code == 401 || code == 403) {
                throw VisionException(VisionException.Kind.InvalidKey, "Clé Gemini refusée. Vérifiez-la dans Réglages → Analyse IA.")
            }
            if ((code == 500 || code == 503) && attempt < 3) {
                delay(attempt * 1_500L)
                continue
            }
            throw VisionException(VisionException.Kind.Http, "Erreur Gemini ($code) : $message")
        }
    }

    private fun post(url: String, key: String, body: String): Pair<Int, String> {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 20_000
            conn.readTimeout = 60_000
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.setRequestProperty("x-goog-api-key", key)
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            return code to text
        } finally {
            conn.disconnect()
        }
    }

    // ---- Request

    private val SYSTEM_PROMPT = """
        Tu es nutritionniste, expert en estimation des portions. On te donne la photo d'un repas, ou à défaut sa description écrite par l'utilisateur.
        1. Identifie chaque aliment et boisson visible, séparément, nommé précisément en français.
        2. Estime le poids de chacun en grammes avec les indices visuels (assiette plate ≈ 26 cm, assiette à dessert ≈ 20 cm, couverts, mains, contenants, épaisseur). Sans photo, prends les quantités indiquées dans la description, sinon une portion standard pour un adulte en France. Décris la portion en mots simples.
        3. Ajoute comme éléments séparés les calories cachées probables (huile, beurre, sauce, sucre).
        4. Calcule calories, protéines, glucides, lipides de chaque élément avec des valeurs de référence (CIQUAL, USDA). Calories cohérentes avec les macros (4/4/9 kcal par g). Étiquette lisible : utilise-la.
        5. Donne un nom court au repas.
        6. Aucun aliment ni boisson : contains_food = false, items vide, explique dans notes.
        Vise la valeur la plus probable, ni prudente ni généreuse. confidence : low, medium ou high. notes : une phrase sur ce qui est incertain, sinon chaîne vide.
    """.trimIndent()

    private val SCHEMA: JsonObject = buildJsonObject {
        put("type", "object")
        put("additionalProperties", false)
        putJsonArray("required") {
            add("contains_food"); add("meal_name"); add("items"); add("confidence"); add("notes")
        }
        putJsonObject("properties") {
            putJsonObject("contains_food") { put("type", "boolean") }
            putJsonObject("meal_name") { put("type", "string") }
            putJsonObject("items") {
                put("type", "array")
                putJsonObject("items") {
                    put("type", "object")
                    put("additionalProperties", false)
                    putJsonArray("required") {
                        add("name"); add("portion"); add("grams"); add("calories"); add("protein_g"); add("carbs_g"); add("fat_g")
                    }
                    putJsonObject("properties") {
                        putJsonObject("name") { put("type", "string") }
                        putJsonObject("portion") { put("type", "string") }
                        for (field in listOf("grams", "calories", "protein_g", "carbs_g", "fat_g")) {
                            putJsonObject(field) { put("type", "number") }
                        }
                    }
                }
            }
            putJsonObject("confidence") {
                put("type", "string")
                putJsonArray("enum") { add("low"); add("medium"); add("high") }
            }
            putJsonObject("notes") { put("type", "string") }
        }
    }

    private fun requestBody(
        jpeg: ByteArray?, description: String, model: VisionModel, deep: Boolean, correction: String?, previous: MealEstimate?, schemaInConfig: Boolean,
    ): String {
        val text = buildString {
            if (jpeg == null && description.isNotEmpty()) {
                append("Pas de photo. Repas décrit par l'utilisateur : « ").append(description).append(" ». ")
            }
            append("Analyse ce repas et renvoie uniquement le JSON demandé.")
            if (!schemaInConfig) append("\nSchéma JSON à respecter exactement :\n").append(SCHEMA.toString())
            if (!correction.isNullOrBlank()) {
                if (previous != null) {
                    val list = previous.items.joinToString("\n") {
                        "- ${it.name} : ${Math.round(it.grams)} g, ${Math.round(it.calories)} kcal"
                    }
                    append("\n\nTon estimation précédente :\n").append(list.ifEmpty { "(aucun élément)" })
                }
                append("\n\nCorrection de l'utilisateur, à respecter en priorité : ").append(correction)
            }
        }
        val body = buildJsonObject {
            putJsonObject("system_instruction") {
                putJsonArray("parts") { addJsonObject { put("text", SYSTEM_PROMPT) } }
            }
            putJsonArray("contents") {
                addJsonObject {
                    put("role", "user")
                    putJsonArray("parts") {
                        if (jpeg != null) {
                            addJsonObject {
                                putJsonObject("inline_data") {
                                    put("mime_type", "image/jpeg")
                                    put("data", Base64.encodeToString(jpeg, Base64.NO_WRAP))
                                }
                            }
                        }
                        addJsonObject { put("text", text) }
                    }
                }
            }
            putJsonObject("generationConfig") {
                put("responseMimeType", "application/json")
                put("maxOutputTokens", 8192)
                putJsonObject("thinkingConfig") { put("thinkingLevel", if (deep) "high" else model.fastThinkingLevel) }
                if (schemaInConfig) put("responseJsonSchema", SCHEMA)
            }
        }
        return body.toString()
    }

    // ---- Response

    private fun parse(body: String, model: VisionModel, millis: Long): MealEstimate {
        val response = runCatching { json.decodeFromString(ApiResponse.serializer(), body) }.getOrElse {
            throw VisionException(VisionException.Kind.InvalidResponse, "Réponse illisible du modèle (enveloppe).")
        }
        response.promptFeedback?.blockReason?.let {
            throw VisionException(VisionException.Kind.Blocked, "Gemini a refusé d'analyser cette photo ($it).")
        }
        val candidate = response.candidates?.firstOrNull()
            ?: throw VisionException(VisionException.Kind.InvalidResponse, "Réponse illisible du modèle (aucun candidat).")
        when (candidate.finishReason) {
            "MAX_TOKENS" -> throw VisionException(VisionException.Kind.Truncated, "Réponse incomplète du modèle.")
            "SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII", "RECITATION" ->
                throw VisionException(VisionException.Kind.Blocked, "Gemini a refusé d'analyser cette photo (${candidate.finishReason}).")
        }
        val text = candidate.content?.parts.orEmpty().filter { it.thought != true }.mapNotNull { it.text }.joinToString("")
        val payload = runCatching { json.decodeFromString(Payload.serializer(), extractJson(text)) }.getOrElse {
            throw VisionException(VisionException.Kind.InvalidResponse, "Réponse illisible du modèle (JSON hors schéma).")
        }
        if (!payload.containsFood || payload.items.isEmpty()) {
            val detail = payload.notes.trim()
            throw VisionException(
                VisionException.Kind.NoFood,
                if (detail.isEmpty()) "Aucun aliment détecté sur la photo." else "Aucun aliment détecté : $detail",
            )
        }
        fun clean(v: Double) = if (v.isFinite()) maxOf(0.0, v) else 0.0
        val items = payload.items.map {
            FoodItem(it.name, it.portion, clean(it.grams), clean(it.calories), clean(it.proteinG), clean(it.carbsG), clean(it.fatG))
        }
        return MealEstimate(
            model = model.id,
            mealName = payload.mealName.ifBlank { null },
            items = items,
            confidence = payload.confidence.lowercase().ifBlank { null },
            notes = payload.notes.trim().ifEmpty { null },
            milliseconds = millis,
        )
    }

    /** Keeps the outermost {...} in case the model wraps the JSON in a code fence. */
    private fun extractJson(text: String): String {
        val start = text.indexOf('{')
        val end = text.lastIndexOf('}')
        return if (start in 0 until end) text.substring(start, end + 1) else text
    }

    @Serializable
    private data class ApiResponse(val candidates: List<Candidate>? = null, val promptFeedback: PromptFeedback? = null)

    @Serializable
    private data class Candidate(val content: Content? = null, val finishReason: String? = null)

    @Serializable
    private data class Content(val parts: List<Part>? = null)

    @Serializable
    private data class Part(val text: String? = null, val thought: Boolean? = null)

    @Serializable
    private data class PromptFeedback(val blockReason: String? = null)

    @Serializable
    private data class Payload(
        @SerialName("contains_food") val containsFood: Boolean = false,
        @SerialName("meal_name") val mealName: String = "",
        val items: List<PayloadItem> = emptyList(),
        val confidence: String = "",
        val notes: String = "",
    )

    @Serializable
    private data class PayloadItem(
        val name: String,
        val portion: String = "",
        val grams: Double = 0.0,
        val calories: Double = 0.0,
        @SerialName("protein_g") val proteinG: Double = 0.0,
        @SerialName("carbs_g") val carbsG: Double = 0.0,
        @SerialName("fat_g") val fatG: Double = 0.0,
    )

    @Serializable
    private data class ErrorEnvelope(val error: ErrorBody)

    @Serializable
    private data class ErrorBody(val code: Int? = null, val message: String? = null, val status: String? = null)
}
