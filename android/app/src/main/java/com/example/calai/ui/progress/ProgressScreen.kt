package com.example.calai.ui.progress

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.example.calai.data.AppData
import com.example.calai.data.DayTotals
import com.example.calai.data.Repository
import com.example.calai.data.WeightEntry
import com.example.calai.data.toLocalDate
import com.example.calai.ui.components.SecondaryButton
import com.example.calai.ui.components.SectionTitle
import com.example.calai.ui.components.card
import com.example.calai.ui.theme.Ds
import com.example.calai.ui.theme.DsText
import com.example.calai.ui.theme.Space
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.roundToInt

@Composable
fun ProgressScreen(repo: Repository, data: AppData, contentPadding: PaddingValues) {
    val c = Ds.colors
    val profile = data.profile ?: return
    var showAdd by remember { mutableStateOf(false) }
    val weights = data.weights.sortedBy { it.epochMillis }

    Column(
        Modifier
            .fillMaxSize()
            .background(c.bg)
            .verticalScroll(rememberScrollState())
            .padding(contentPadding)
            .padding(horizontal = Space.lg),
        verticalArrangement = Arrangement.spacedBy(Space.md),
    ) {
        Text("Progrès", style = DsText.title, color = c.text, modifier = Modifier.padding(top = Space.lg))

        SectionTitle("Poids")
        Column(Modifier.fillMaxWidth().card(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.md)) {
            Row {
                Column(Modifier.weight(1f)) {
                    Text("${formatKg(profile.weightKg)} kg", style = DsText.number, color = c.text)
                    Text("Poids actuel", style = DsText.footnote, color = c.textMuted)
                }
                val first = weights.firstOrNull()?.weightKg
                if (first != null && weights.size > 1) {
                    val delta = profile.weightKg - first
                    Column {
                        Text(
                            (if (delta > 0) "+" else "") + "${formatKg(delta)} kg",
                            style = DsText.headline, color = c.text, textAlign = TextAlign.End,
                        )
                        Text("depuis le début", style = DsText.footnote, color = c.textMuted)
                    }
                }
            }
            if (weights.size >= 2) {
                WeightChart(weights)
            } else {
                Text("Ajoutez des pesées pour voir votre courbe.", style = DsText.footnote, color = c.textMuted)
            }
            SecondaryButton("Ajouter une pesée", { showAdd = true })
        }

        SectionTitle("Calories, 7 derniers jours")
        CaloriesWeek(data, profile.targetCalories)
        Spacer(Modifier.height(Space.lg))
    }

    if (showAdd) {
        AddWeightDialog(
            initial = profile.weightKg,
            onDismiss = { showAdd = false },
            onSave = { kg ->
                showAdd = false
                repo.update { d ->
                    val p = d.profile?.copy(weightKg = kg)?.withRecomputedTargets()
                    d.copy(profile = p, weights = d.weights + WeightEntry(System.currentTimeMillis(), kg))
                }
            },
        )
    }
}

private fun formatKg(kg: Double): String {
    val r = (kg * 10).roundToInt() / 10.0
    return if (r % 1.0 == 0.0) r.toInt().toString() else r.toString().replace('.', ',')
}

@Composable
private fun WeightChart(weights: List<WeightEntry>) {
    val line = Ds.colors.text
    val grid = Ds.colors.border
    val values = weights.map { it.weightKg }
    val min = values.min() - 1
    val max = values.max() + 1
    Column {
        Canvas(Modifier.fillMaxWidth().height(160.dp)) {
            for (i in 0..3) {
                val y = size.height * i / 3f
                drawLine(grid, Offset(0f, y), Offset(size.width, y), strokeWidth = 1f)
            }
            val t0 = weights.first().epochMillis.toDouble()
            val span = (weights.last().epochMillis - weights.first().epochMillis).coerceAtLeast(1).toDouble()
            val points = weights.map {
                val x = ((it.epochMillis - t0) / span * size.width).toFloat()
                val y = (size.height - (it.weightKg - min) / (max - min) * size.height).toFloat()
                Offset(x, y)
            }
            points.zipWithNext().forEach { (a, b) -> drawLine(line, a, b, strokeWidth = 3.dp.toPx(), cap = StrokeCap.Round) }
            points.forEach { drawCircle(line, 4.dp.toPx(), it) }
        }
        Row {
            Text(weights.first().epochMillis.toLocalDate().shortLabel(), style = DsText.caption, color = Ds.colors.textMuted, modifier = Modifier.weight(1f))
            Text(weights.last().epochMillis.toLocalDate().shortLabel(), style = DsText.caption, color = Ds.colors.textMuted)
        }
    }
}

private fun LocalDate.shortLabel(): String =
    "$dayOfMonth ${month.getDisplayName(TextStyle.SHORT, Locale.FRENCH)}"

@Composable
private fun CaloriesWeek(data: AppData, target: Int) {
    val c = Ds.colors
    val today = LocalDate.now()
    val days = (6 downTo 0).map { today.minusDays(it.toLong()) }
    val totals = days.map { d -> DayTotals.of(data.meals.filter { it.localDate == d }).calories }
    val average = totals.filter { it > 0 }.takeIf { it.isNotEmpty() }?.average()
    val scaleMax = maxOf(totals.maxOrNull() ?: 0.0, target.toDouble()) * 1.15
    val bar = c.text
    val over = c.danger
    val goalColor = c.textMuted

    Column(Modifier.fillMaxWidth().card(Space.lg), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
        Row {
            Column(Modifier.weight(1f)) {
                Text(average?.let { "${it.roundToInt()} kcal" } ?: "—", style = DsText.headline, color = c.text)
                Text("Moyenne des jours saisis", style = DsText.footnote, color = c.textMuted)
            }
            Column {
                Text("$target kcal", style = DsText.headline, color = c.text)
                Text("Objectif", style = DsText.footnote, color = c.textMuted)
            }
        }
        Canvas(Modifier.fillMaxWidth().height(160.dp)) {
            if (scaleMax <= 0) return@Canvas
            val slot = size.width / 7f
            val barWidth = slot * 0.5f
            totals.forEachIndexed { i, kcal ->
                val h = (kcal / scaleMax * size.height).toFloat()
                if (h > 0f) {
                    drawRoundRect(
                        color = if (target > 0 && kcal > target * 1.1) over else bar,
                        topLeft = Offset(slot * i + (slot - barWidth) / 2, size.height - h),
                        size = Size(barWidth, h),
                        cornerRadius = androidx.compose.ui.geometry.CornerRadius(6.dp.toPx()),
                    )
                }
            }
            if (target > 0) {
                val y = (size.height - target / scaleMax * size.height).toFloat()
                drawLine(
                    goalColor, Offset(0f, y), Offset(size.width, y), strokeWidth = 2f,
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(12f, 10f)),
                )
            }
        }
        Row {
            days.forEach { d ->
                Text(
                    d.dayOfWeek.getDisplayName(TextStyle.NARROW, Locale.FRENCH),
                    style = DsText.caption, color = if (d == today) c.text else c.textMuted,
                    textAlign = TextAlign.Center, modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

@Composable
private fun AddWeightDialog(initial: Double, onDismiss: () -> Unit, onSave: (Double) -> Unit) {
    var text by remember { mutableStateOf(formatKg(initial)) }
    val value = text.trim().replace(',', '.').toDoubleOrNull()?.takeIf { it in 25.0..400.0 }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Nouvelle pesée") },
        text = {
            OutlinedTextField(
                value = text,
                onValueChange = { text = it },
                label = { Text("Poids (kg)") },
                singleLine = true,
                isError = value == null,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
            )
        },
        confirmButton = {
            TextButton(onClick = { value?.let(onSave) }, enabled = value != null) { Text("Enregistrer", color = Ds.colors.text) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Annuler", color = Ds.colors.text) } },
    )
}
