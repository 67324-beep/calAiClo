package com.example.calai.ui.settings

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import com.example.calai.ai.GeminiVisionService
import com.example.calai.ai.ImagePrep
import com.example.calai.data.ActivityLevel
import com.example.calai.data.Goal
import com.example.calai.data.Profile
import com.example.calai.data.Repository
import com.example.calai.data.Sex
import com.example.calai.data.VisionModel
import com.example.calai.data.VisionSettings
import com.example.calai.ui.components.OptionCard
import com.example.calai.ui.components.PrimaryButton
import com.example.calai.ui.components.ScreenHeader
import com.example.calai.ui.components.SecondaryButton
import com.example.calai.ui.components.SectionTitle
import com.example.calai.ui.components.StepperRow
import com.example.calai.ui.components.card
import com.example.calai.ui.theme.Ds
import com.example.calai.ui.theme.DsText
import com.example.calai.ui.theme.Radius
import com.example.calai.ui.theme.Space
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate
import kotlin.math.max
import kotlin.math.roundToInt

@Composable
fun SettingsScreen(repo: Repository, profile: Profile, contentPadding: PaddingValues) {
    var showVision by rememberSaveable { mutableStateOf(false) }
    if (showVision) {
        VisionSettingsScreen(onBack = { showVision = false })
        return
    }

    val c = Ds.colors
    val context = LocalContext.current
    var confirmReset by remember { mutableStateOf(false) }

    /** Profile changes recompute the daily targets, like on iOS. */
    fun edit(transform: (Profile) -> Profile) {
        repo.update { d -> d.copy(profile = d.profile?.let(transform)?.withRecomputedTargets()) }
    }

    /** Manual target changes keep the profile as is. */
    fun editTargets(transform: (Profile) -> Profile) {
        repo.update { d -> d.copy(profile = d.profile?.let(transform)) }
    }

    Column(
        Modifier
            .fillMaxSize()
            .background(c.bg)
            .verticalScroll(rememberScrollState())
            .padding(contentPadding)
            .padding(horizontal = Space.lg),
        verticalArrangement = Arrangement.spacedBy(Space.sm),
    ) {
        Text("Réglages", style = DsText.title, color = c.text, modifier = Modifier.padding(top = Space.lg))

        SectionTitle("Analyse IA")
        Row(
            Modifier.fillMaxWidth().card(Space.lg).clickable { showVision = true },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                Text("Google Gemini", style = DsText.headline, color = c.text)
                Text(
                    if (VisionSettings.hasApiKey(context)) VisionSettings.model(context).label else "Aucune clé enregistrée",
                    style = DsText.footnote,
                    color = if (VisionSettings.hasApiKey(context)) c.textMuted else c.danger,
                )
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = c.textMuted)
        }

        SectionTitle("Objectifs quotidiens")
        Column(Modifier.fillMaxWidth().card(Space.lg)) {
            StepperRow(
                "Calories : ${profile.targetCalories} kcal",
                onMinus = { editTargets { it.copy(targetCalories = max(800, it.targetCalories - 50)) } },
                onPlus = { editTargets { it.copy(targetCalories = it.targetCalories + 50) } },
            )
            StepperRow(
                "Protéines : ${profile.targetProtein} g",
                onMinus = { editTargets { it.copy(targetProtein = max(0, it.targetProtein - 5)) } },
                onPlus = { editTargets { it.copy(targetProtein = it.targetProtein + 5) } },
            )
            StepperRow(
                "Glucides : ${profile.targetCarbs} g",
                onMinus = { editTargets { it.copy(targetCarbs = max(0, it.targetCarbs - 5)) } },
                onPlus = { editTargets { it.copy(targetCarbs = it.targetCarbs + 5) } },
            )
            StepperRow(
                "Lipides : ${profile.targetFat} g",
                onMinus = { editTargets { it.copy(targetFat = max(0, it.targetFat - 5)) } },
                onPlus = { editTargets { it.copy(targetFat = it.targetFat + 5) } },
            )
            TextButton(onClick = { edit { it } }) { Text("Recalculer depuis le profil", color = c.text) }
        }

        SectionTitle("Profil")
        Column(Modifier.fillMaxWidth().card(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
            Row(horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
                Sex.entries.forEach { s ->
                    Column(Modifier.weight(1f)) {
                        OptionCard(s.label, selected = profile.sex == s, onClick = { edit { it.copy(sex = s) } })
                    }
                }
            }
            StepperRow(
                "Âge : ${profile.age} ans",
                onMinus = { edit { it.copy(birthEpochDay = LocalDate.ofEpochDay(it.birthEpochDay).plusYears(1).toEpochDay()) } },
                onPlus = { edit { it.copy(birthEpochDay = LocalDate.ofEpochDay(it.birthEpochDay).minusYears(1).toEpochDay()) } },
            )
            StepperRow(
                "Taille : ${profile.heightCm.roundToInt()} cm",
                onMinus = { edit { it.copy(heightCm = max(120.0, it.heightCm - 1)) } },
                onPlus = { edit { it.copy(heightCm = minOf(230.0, it.heightCm + 1)) } },
            )
            StepperRow(
                "Poids : ${formatKg(profile.weightKg)} kg",
                onMinus = { edit { it.copy(weightKg = max(30.0, it.weightKg - 0.5)) } },
                onPlus = { edit { it.copy(weightKg = minOf(300.0, it.weightKg + 0.5)) } },
            )
            Text("Activité", style = DsText.headline, color = c.text, modifier = Modifier.padding(top = Space.sm))
            ActivityLevel.entries.forEach { a ->
                OptionCard(a.label, selected = profile.activity == a, onClick = { edit { it.copy(activity = a) } }, subtitle = a.detail)
            }
            Text("Objectif", style = DsText.headline, color = c.text, modifier = Modifier.padding(top = Space.sm))
            Goal.entries.forEach { g ->
                OptionCard(g.label, selected = profile.goal == g, onClick = { edit { it.copy(goal = g) } })
            }
        }

        SectionTitle("À propos")
        Column(Modifier.fillMaxWidth().card(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
            Text(
                "Les photos de repas sont envoyées à Google Gemini avec votre propre clé pour reconnaître les aliments " +
                    "et estimer les portions. Les valeurs sont des estimations : vérifiez-les et corrigez-les si besoin. " +
                    "Vos repas, pesées et photos restent sur le téléphone.",
                style = DsText.footnote, color = c.textMuted,
            )
        }

        SecondaryButton("Effacer toutes les données", { confirmReset = true }, Modifier.padding(top = Space.lg))
        Spacer(Modifier.height(Space.xxl))
    }

    if (confirmReset) {
        AlertDialog(
            onDismissRequest = { confirmReset = false },
            title = { Text("Effacer toutes les données ?") },
            text = { Text("Profil, repas, photos et pesées seront supprimés définitivement. La clé Gemini est conservée.") },
            confirmButton = {
                TextButton(onClick = { confirmReset = false; repo.resetAll() }) { Text("Effacer", color = c.danger) }
            },
            dismissButton = { TextButton(onClick = { confirmReset = false }) { Text("Annuler", color = c.text) } },
        )
    }
}

private fun formatKg(kg: Double): String {
    val r = (kg * 10).roundToInt() / 10.0
    return if (r % 1.0 == 0.0) r.toInt().toString() else r.toString().replace('.', ',')
}

@Composable
fun VisionSettingsScreen(onBack: () -> Unit) {
    val c = Ds.colors
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var keyField by remember { mutableStateOf("") }
    var savedKey by remember { mutableStateOf(VisionSettings.hasApiKey(context)) }
    var model by remember { mutableStateOf(VisionSettings.model(context)) }
    var deep by remember { mutableStateOf(VisionSettings.deepAnalysis(context)) }
    var testing by remember { mutableStateOf(false) }
    var testResult by remember { mutableStateOf<String?>(null) }

    BackHandler(onBack = onBack)

    fun runTest() {
        testing = true
        testResult = null
        scope.launch {
            testResult = try {
                val jpeg = withContext(Dispatchers.Default) { ImagePrep.toJpeg(sampleImage()) }
                val e = GeminiVisionService.analyze(context, jpeg)
                val list = e.items.joinToString("\n") { "${it.name} ${it.grams.roundToInt()} g → ${it.calories.roundToInt()} kcal" }
                "OK · ${e.model} · ${"%.1f".format(e.milliseconds / 1000.0)} s\n$list"
            } catch (e: Exception) {
                e.message ?: "Échec du test."
            }
            testing = false
        }
    }

    Column(Modifier.fillMaxSize().background(c.bg).systemBarsPadding().imePadding()) {
        ScreenHeader("Analyse IA", Icons.AutoMirrored.Filled.ArrowBack, onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Space.lg),
            verticalArrangement = Arrangement.spacedBy(Space.sm),
        ) {
            SectionTitle("Clé API Gemini (gratuite)")
            Column(Modifier.fillMaxWidth().card(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
                Text(
                    if (savedKey) "Une clé est enregistrée." else "Aucune clé enregistrée.",
                    style = DsText.headline, color = if (savedKey) c.success else c.danger,
                )
                OutlinedTextField(
                    value = keyField,
                    onValueChange = { keyField = it },
                    label = { Text(if (savedKey) "Remplacer la clé" else "Coller la clé (AIza…)") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, autoCorrectEnabled = false),
                    shape = RoundedCornerShape(Radius.sm),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = c.accent, unfocusedBorderColor = c.border,
                        focusedTextColor = c.text, unfocusedTextColor = c.text, cursorColor = c.accent,
                        focusedLabelColor = c.text, unfocusedLabelColor = c.textMuted,
                    ),
                    modifier = Modifier.fillMaxWidth(),
                )
                PrimaryButton(
                    "Enregistrer la clé",
                    onClick = {
                        VisionSettings.setApiKey(context, keyField)
                        keyField = ""
                        savedKey = VisionSettings.hasApiKey(context)
                        testResult = null
                    },
                    enabled = keyField.isNotBlank(),
                )
                if (savedKey) {
                    TextButton(onClick = {
                        VisionSettings.setApiKey(context, null)
                        savedKey = false
                        testResult = null
                    }) { Text("Supprimer la clé", color = c.danger) }
                }
                Text(
                    "Créez une clé gratuite sur aistudio.google.com (bouton « Get API key », sans carte bancaire). " +
                        "Elle est chiffrée avec une clé du Keystore Android. Chaque photo analysée est envoyée à Google ; " +
                        "en version gratuite, Google peut s'en servir pour améliorer ses produits. Si le quota gratuit " +
                        "d'un modèle est épuisé, l'app passe au suivant.",
                    style = DsText.footnote, color = c.textMuted,
                )
            }

            SectionTitle("Modèle de vision")
            Column(Modifier.fillMaxWidth().card(Space.md)) {
                VisionModel.entries.forEach { m ->
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(Radius.sm))
                            .clickable {
                                model = m
                                VisionSettings.setModel(context, m)
                            },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(
                            selected = model == m,
                            onClick = {
                                model = m
                                VisionSettings.setModel(context, m)
                            },
                            colors = RadioButtonDefaults.colors(selectedColor = c.accent, unselectedColor = c.textMuted),
                        )
                        Text(m.label, style = DsText.body, color = c.text)
                    }
                }
                Row(Modifier.fillMaxWidth().padding(start = Space.md, top = Space.sm), verticalAlignment = Alignment.CenterVertically) {
                    Text("Analyse approfondie", style = DsText.body, color = c.text, modifier = Modifier.weight(1f))
                    Switch(
                        checked = deep,
                        onCheckedChange = {
                            deep = it
                            VisionSettings.setDeepAnalysis(context, it)
                        },
                        colors = SwitchDefaults.colors(checkedTrackColor = c.accent, checkedThumbColor = c.onAccent),
                    )
                }
                Text(
                    "L'analyse approfondie estime les portions avec plus de soin, mais elle est plus lente et consomme plus de quota.",
                    style = DsText.footnote, color = c.textMuted, modifier = Modifier.padding(Space.md),
                )
            }

            if (savedKey) {
                SectionTitle("Test")
                Column(Modifier.fillMaxWidth().card(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                    SecondaryButton(if (testing) "Test en cours…" else "Tester avec une photo d'exemple", { if (!testing) runTest() })
                    testResult?.let {
                        Text(it, style = DsText.footnote.copy(fontFamily = FontFamily.Monospace), color = c.text)
                    }
                }
            }
            Spacer(Modifier.height(Space.xxl))
        }
    }
}

/** A drawn apple on a white background: checks the key and the round trip without a real photo. */
private fun sampleImage(): Bitmap {
    val bitmap = Bitmap.createBitmap(800, 600, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    canvas.drawColor(android.graphics.Color.WHITE)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    paint.color = android.graphics.Color.rgb(220, 40, 40)
    canvas.drawOval(RectF(150f, 200f, 410f, 450f), paint)
    paint.color = android.graphics.Color.rgb(120, 72, 30)
    canvas.drawRect(RectF(272f, 150f, 288f, 210f), paint)
    paint.color = android.graphics.Color.rgb(50, 160, 60)
    canvas.drawOval(RectF(290f, 140f, 360f, 175f), paint)
    return bitmap
}
