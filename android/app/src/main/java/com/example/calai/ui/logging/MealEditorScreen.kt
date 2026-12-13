package com.example.calai.ui.logging

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.calai.ai.ImagePrep
import com.example.calai.ai.MealEstimate
import com.example.calai.data.FoodItem
import com.example.calai.data.Meal
import com.example.calai.data.Repository
import com.example.calai.data.defaultMealName
import com.example.calai.ui.components.Macro
import com.example.calai.ui.components.PrimaryButton
import com.example.calai.ui.components.ScreenHeader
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
import java.util.UUID
import kotlin.math.max
import kotlin.math.roundToInt

/** Re-runs the analysis with a user correction ("2 œufs, sans huile") and the previous estimate. */
typealias Refine = suspend (String, MealEstimate?) -> MealEstimate

sealed interface EditorMode {
    /** A meal being logged: from a photo (estimate + jpeg), a description (estimate only) or typed by hand (all null). */
    class New(val estimate: MealEstimate?, val jpeg: ByteArray?, val preview: Bitmap?, val timestamp: Long) : EditorMode

    /** An existing meal opened from the home list. */
    class Edit(val meal: Meal) : EditorMode
}

private fun parseNumber(text: String): Double? = text.trim().replace(',', '.').toDoubleOrNull()?.takeIf { it >= 0 }

private fun format(value: Double): String {
    val rounded = (value * 10).roundToInt() / 10.0
    return if (rounded % 1.0 == 0.0) rounded.toInt().toString() else rounded.toString().replace('.', ',')
}

@Composable
fun MealEditorScreen(mode: EditorMode, repo: Repository, refine: Refine?, onDone: () -> Unit) {
    val c = Ds.colors
    val scope = rememberCoroutineScope()
    val existing = (mode as? EditorMode.Edit)?.meal
    val initialEstimate = (mode as? EditorMode.New)?.estimate

    var estimate by remember { mutableStateOf(initialEstimate) }
    var items by remember { mutableStateOf(existing?.items ?: initialEstimate?.items ?: emptyList()) }
    var name by remember {
        mutableStateOf(
            existing?.name
                ?: initialEstimate?.mealName?.takeIf { it.isNotBlank() }
                ?: defaultMealName((mode as EditorMode.New).timestamp),
        )
    }
    var calories by remember { mutableStateOf(format(existing?.calories ?: initialEstimate?.calories ?: 0.0)) }
    var weight by remember { mutableStateOf(format(existing?.weightGrams ?: initialEstimate?.weightGrams ?: 0.0)) }
    var protein by remember { mutableStateOf(format(existing?.proteinGrams ?: initialEstimate?.proteinGrams ?: 0.0)) }
    var carbs by remember { mutableStateOf(format(existing?.carbsGrams ?: initialEstimate?.carbsGrams ?: 0.0)) }
    var fat by remember { mutableStateOf(format(existing?.fatGrams ?: initialEstimate?.fatGrams ?: 0.0)) }
    var servings by remember { mutableDoubleStateOf(existing?.servings ?: 1.0) }

    var correction by remember { mutableStateOf("") }
    var refining by remember { mutableStateOf(false) }
    var refineError by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }

    BackHandler(onBack = onDone)

    fun applyItems(list: List<FoodItem>) {
        items = list
        calories = format(list.sumOf { it.calories })
        weight = format(list.sumOf { it.grams })
        protein = format(list.sumOf { it.proteinGrams })
        carbs = format(list.sumOf { it.carbsGrams })
        fat = format(list.sumOf { it.fatGrams })
    }

    val kcal = parseNumber(calories)
    val valid = name.isNotBlank() && kcal != null &&
        listOf(weight, protein, carbs, fat).all { it.isBlank() || parseNumber(it) != null }

    fun save() {
        if (!valid || saving) return
        saving = true
        scope.launch {
            val values = Meal(
                id = existing?.id ?: UUID.randomUUID().toString(),
                createdAt = existing?.createdAt ?: (mode as EditorMode.New).timestamp,
                name = name.trim(),
                photoFile = existing?.photoFile,
                calories = kcal ?: 0.0,
                weightGrams = parseNumber(weight) ?: 0.0,
                proteinGrams = parseNumber(protein) ?: 0.0,
                carbsGrams = parseNumber(carbs) ?: 0.0,
                fatGrams = parseNumber(fat) ?: 0.0,
                servings = servings,
                // "Estimated by Gemini", from a photo or from a description: shows the "estimé" badge.
                fromPhoto = existing?.fromPhoto ?: ((mode as EditorMode.New).jpeg != null || initialEstimate != null),
                estimatedCalories = existing?.estimatedCalories ?: estimate?.calories,
                estimatedWeightGrams = existing?.estimatedWeightGrams ?: estimate?.weightGrams,
                estimatedProteinGrams = existing?.estimatedProteinGrams ?: estimate?.proteinGrams,
                estimatedCarbsGrams = existing?.estimatedCarbsGrams ?: estimate?.carbsGrams,
                estimatedFatGrams = existing?.estimatedFatGrams ?: estimate?.fatGrams,
                model = existing?.model ?: estimate?.model,
                items = items,
            )
            withContext(Dispatchers.IO) {
                val meal = if (mode is EditorMode.New && mode.jpeg != null) {
                    values.copy(photoFile = repo.savePhoto(values.id, mode.jpeg))
                } else {
                    values
                }
                repo.update { data ->
                    if (existing != null) {
                        data.copy(meals = data.meals.map { if (it.id == meal.id) meal else it })
                    } else {
                        data.copy(meals = data.meals + meal)
                    }
                }
            }
            onDone()
        }
    }

    fun delete() {
        val meal = existing ?: return
        scope.launch {
            withContext(Dispatchers.IO) {
                repo.update { data -> data.copy(meals = data.meals.filter { it.id != meal.id }) }
                repo.deletePhoto(meal.photoFile)
            }
            onDone()
        }
    }

    fun runRefine() {
        val action = refine ?: return
        val text = correction.trim()
        if (text.isEmpty() || refining) return
        refining = true
        refineError = null
        scope.launch {
            try {
                val result = action(text, estimate)
                estimate = result
                result.mealName?.takeIf { it.isNotBlank() }?.let { name = it }
                applyItems(result.items)
                correction = ""
            } catch (e: Exception) {
                refineError = e.message ?: "La correction a échoué."
            } finally {
                refining = false
            }
        }
    }

    Column(Modifier.fillMaxSize().background(c.bg).systemBarsPadding().imePadding()) {
        ScreenHeader(
            title = if (existing != null) "Modifier le repas" else "Nouveau repas",
            navigationIcon = if (existing != null) Icons.AutoMirrored.Filled.ArrowBack else Icons.Filled.Close,
            onNavigation = onDone,
            trailing = {
                if (existing != null) {
                    IconButton(onClick = { confirmDelete = true }) { Icon(Icons.Filled.Delete, "Supprimer", tint = c.danger) }
                }
            },
        )
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Space.lg),
            verticalArrangement = Arrangement.spacedBy(Space.md),
        ) {
            PhotoHeader(mode, repo)

            DsField(name, { name = it }, "Nom du repas")

            estimate?.let { EstimateBanner(it) }

            if (items.isNotEmpty()) {
                SectionTitle("Aliments détectés")
                Column(Modifier.fillMaxWidth().card(Space.md), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                    items.forEachIndexed { index, item ->
                        ItemRow(item, onRemove = { applyItems(items.filterIndexed { i, _ -> i != index }) })
                    }
                }
            }

            if (refine != null) {
                SectionTitle("Corriger l'analyse")
                Column(Modifier.fillMaxWidth().card(Space.md), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                    Text(
                        "Précisez ce que l'IA a mal vu : « 2 œufs, pas 3 », « sans huile », « riz complet 200 g »…",
                        style = DsText.footnote, color = c.textMuted,
                    )
                    DsField(correction, { correction = it }, "Votre correction", singleLine = false)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
                        TextButton(onClick = ::runRefine, enabled = !refining && correction.isNotBlank()) {
                            Icon(Icons.Filled.AutoAwesome, null, tint = c.text, modifier = Modifier.size(18.dp))
                            Text("  Relancer l'analyse", style = DsText.headline, color = c.text)
                        }
                        if (refining) CircularProgressIndicator(color = c.accent, modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
                    }
                    refineError?.let { Text(it, style = DsText.footnote, color = c.danger) }
                }
            }

            SectionTitle("Valeurs pour une portion")
            Column(Modifier.fillMaxWidth().card(Space.md), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                Row(horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
                    DsField(calories, { calories = it }, "Calories (kcal)", Modifier.weight(1f), numeric = true)
                    DsField(weight, { weight = it }, "Poids (g)", Modifier.weight(1f), numeric = true)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
                    DsField(protein, { protein = it }, "${Macro.Protein.label} (g)", Modifier.weight(1f), numeric = true)
                    DsField(carbs, { carbs = it }, "${Macro.Carbs.label} (g)", Modifier.weight(1f), numeric = true)
                    DsField(fat, { fat = it }, "${Macro.Fat.label} (g)", Modifier.weight(1f), numeric = true)
                }
                StepperRow(
                    label = "Portions : ${format(servings)}",
                    onMinus = { servings = max(0.5, servings - 0.5) },
                    onPlus = { servings = minOf(20.0, servings + 0.5) },
                )
                if (servings != 1.0 && kcal != null) {
                    Text("Total : ${(kcal * servings).roundToInt()} kcal", style = DsText.headline, color = c.text)
                }
            }
        }
        PrimaryButton(
            text = if (saving) "Enregistrement…" else if (existing != null) "Mettre à jour" else "Enregistrer",
            onClick = ::save,
            enabled = valid && !saving,
            modifier = Modifier.padding(Space.lg),
        )
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Supprimer ce repas ?") },
            text = { Text("Le repas et sa photo seront supprimés définitivement.") },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; delete() }) { Text("Supprimer", color = c.danger) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Annuler", color = c.text) } },
        )
    }
}

@Composable
private fun PhotoHeader(mode: EditorMode, repo: Repository) {
    val photoFile = (mode as? EditorMode.Edit)?.meal?.photoFile
    val preview = (mode as? EditorMode.New)?.preview
    val loaded by produceState<Bitmap?>(null, photoFile) {
        value = if (photoFile == null) null else withContext(Dispatchers.IO) {
            runCatching { ImagePrep.decode(repo.photo(photoFile).readBytes()) }.getOrNull()
        }
    }
    val bitmap = preview ?: loaded ?: return
    Image(
        bitmap.asImageBitmap(), null,
        contentScale = ContentScale.Crop,
        modifier = Modifier.fillMaxWidth().height(220.dp).clip(RoundedCornerShape(Radius.lg)),
    )
}

@Composable
private fun EstimateBanner(estimate: MealEstimate) {
    val c = Ds.colors
    Column(Modifier.fillMaxWidth().card(Space.md), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.sm)) {
            Icon(Icons.Filled.LocalFireDepartment, null, tint = c.text, modifier = Modifier.size(20.dp))
            Text("Estimation IA", style = DsText.headline, color = c.text, modifier = Modifier.weight(1f))
            Text("${estimate.calories.roundToInt()} kcal", style = DsText.headline, color = c.text)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Space.lg)) {
            MacroValue(Macro.Protein, estimate.proteinGrams)
            MacroValue(Macro.Carbs, estimate.carbsGrams)
            MacroValue(Macro.Fat, estimate.fatGrams)
        }
        estimate.confidenceLabel?.let { Text("Confiance : $it", style = DsText.footnote, color = c.textMuted) }
        estimate.notes?.takeIf { it.isNotBlank() }?.let { Text(it, style = DsText.footnote, color = c.textMuted) }
        Text(
            "${estimate.model} · ${format(estimate.milliseconds / 1000.0)} s",
            style = DsText.caption, color = c.textMuted,
        )
    }
}

@Composable
private fun MacroValue(macro: Macro, grams: Double) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
        Box(Modifier.size(8.dp).clip(RoundedCornerShape(4.dp)).background(macro.color))
        Text("${macro.letter} ${grams.roundToInt()} g", style = DsText.footnote, color = Ds.colors.text)
    }
}

@Composable
private fun ItemRow(item: FoodItem, onRemove: () -> Unit) {
    val c = Ds.colors
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(item.name, style = DsText.body, color = c.text)
            val portion = listOfNotNull(item.portion.takeIf { it.isNotBlank() }, "${item.grams.roundToInt()} g").joinToString(" · ")
            Text(
                "$portion · P ${item.proteinGrams.roundToInt()} · G ${item.carbsGrams.roundToInt()} · L ${item.fatGrams.roundToInt()}",
                style = DsText.caption, color = c.textMuted,
            )
        }
        Text("${item.calories.roundToInt()} kcal", style = DsText.headline, color = c.text)
        Box(
            Modifier.padding(start = Space.sm).size(32.dp).clip(RoundedCornerShape(16.dp)).clickable(onClick = onRemove),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.Filled.Close, "Retirer ${item.name}", tint = c.textMuted, modifier = Modifier.size(18.dp)) }
    }
}

@Composable
private fun DsField(
    value: String,
    onChange: (String) -> Unit,
    label: String,
    modifier: Modifier = Modifier.fillMaxWidth(),
    numeric: Boolean = false,
    singleLine: Boolean = true,
) {
    val c = Ds.colors
    OutlinedTextField(
        value = value,
        onValueChange = onChange,
        label = { Text(label, style = DsText.caption) },
        singleLine = singleLine,
        isError = numeric && value.isNotBlank() && parseNumber(value) == null,
        keyboardOptions = if (numeric) KeyboardOptions(keyboardType = KeyboardType.Decimal) else KeyboardOptions.Default,
        shape = RoundedCornerShape(Radius.sm),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = c.accent,
            unfocusedBorderColor = c.border,
            focusedLabelColor = c.text,
            unfocusedLabelColor = c.textMuted,
            cursorColor = c.accent,
            focusedTextColor = c.text,
            unfocusedTextColor = c.text,
        ),
        modifier = modifier,
    )
}
