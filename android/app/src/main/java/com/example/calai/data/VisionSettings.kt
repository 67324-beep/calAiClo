package com.example.calai.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Gemini models usable for photo analysis. All are on Google's free tier, each with its own daily
 * quota, so when one runs out the service moves on to the next one in [fallbackChain].
 */
enum class VisionModel(val id: String, val label: String) {
    Flash("gemini-3.8-flash", "Gemini 3.8 Flash (le plus précis)"),
    FlashLite("gemini-3.5-flash-lite", "Gemini 3.5 Flash-Lite (rapide)"),
    FlashLiteOld("gemini-3.1-flash-lite", "Gemini 3.1 Flash-Lite (le moins cher)");

    /** Lightest thinking level the model accepts ("minimal" is near-off; 3.8 Flash starts at "low"). */
    val fastThinkingLevel: String get() = if (this == Flash) "low" else "minimal"

    val fallbackChain: List<VisionModel> get() = listOf(this) + entries.filter { it != this }
}

object VisionSettings {
    private const val PREFS = "settings"
    private const val MODEL = "vision.model"
    private const val DEEP = "vision.deep"
    private const val KEY = "gemini.apiKey"

    fun model(context: Context): VisionModel {
        val id = prefs(context).getString(MODEL, null)
        return VisionModel.entries.firstOrNull { it.id == id } ?: VisionModel.Flash
    }

    fun setModel(context: Context, model: VisionModel) = prefs(context).edit().putString(MODEL, model.id).apply()

    /** false → light thinking (fast); true → "high" (slower, more careful portions). */
    fun deepAnalysis(context: Context): Boolean = prefs(context).getBoolean(DEEP, false)

    fun setDeepAnalysis(context: Context, value: Boolean) = prefs(context).edit().putBoolean(DEEP, value).apply()

    fun apiKey(context: Context): String? = SecretStore.get(context, KEY)?.takeIf { it.isNotBlank() }

    fun setApiKey(context: Context, value: String?) = SecretStore.put(context, KEY, value?.trim()?.takeIf { it.isNotEmpty() })

    fun hasApiKey(context: Context): Boolean = apiKey(context) != null

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

/** Secrets encrypted with an AES-GCM key held in the Android Keystore (never leaves the secure hardware). */
object SecretStore {
    private const val ALIAS = "calai.secrets"
    private const val PREFS = "secrets"

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return generator.generateKey()
    }

    fun put(context: Context, name: String, value: String?) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (value == null) {
            prefs.edit().remove(name).apply()
            return
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        val stored = Base64.encodeToString(cipher.iv, Base64.NO_WRAP) + ":" + Base64.encodeToString(encrypted, Base64.NO_WRAP)
        prefs.edit().putString(name, stored).apply()
    }

    fun get(context: Context, name: String): String? {
        val stored = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(name, null) ?: return null
        return runCatching {
            val (iv, data) = stored.split(":", limit = 2)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)))
            String(cipher.doFinal(Base64.decode(data, Base64.NO_WRAP)), Charsets.UTF_8)
        }.getOrNull()
    }
}
