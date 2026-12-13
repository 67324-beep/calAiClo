package com.example.calai.ui.home

import android.content.ActivityNotFoundException
import android.graphics.Bitmap
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.example.calai.ai.ImagePrep
import com.example.calai.data.DayTotals
import com.example.calai.data.Meal
import com.example.calai.data.Profile
import com.example.calai.data.Repository
import com.example.calai.data.mealTimestamp
import com.example.calai.ui.components.Macro
import com.example.calai.ui.components.MacroChip
import com.example.calai.ui.components.ProgressRing
import com.example.calai.ui.components.card
import com.example.calai.ui.theme.Ds
import com.example.calai.ui.theme.DsText
import com.example.calai.ui.theme.Radius
import com.example.calai.ui.theme.Space
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * A meal to log on a given timestamp: a photo (camera or gallery), a typed description for Gemini
 * ([describe] = true, photo = null), or manual entry (photo = null).
 */
data class LoggingRequest(val photo: Uri?, val timestamp: Long, val describe: Boolean = false)

private val french = Locale.FRENCH

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    repo: Repository,
    profile: Profile,
    meals: List<Meal>,
    contentPadding: PaddingValues,
    onLog: (LoggingRequest) -> Unit,
    onEditMeal: (Meal) -> Unit,
) {
    val context = LocalContext.current
    val c = Ds.colors
    var selectedDay by rememberSaveable { mutableStateOf(LocalDate.now().toEpochDay()) }
    val day = LocalDate.ofEpochDay(selectedDay)
    var showAddSheet by remember { mutableStateOf(false) }
    var pendingCameraUri by rememberSaveable { mutableStateOf<String?>(null) }

    val dayMeals = meals.filter { it.localDate == day }.sortedByDescending { it.createdAt }
    val loggedDays = meals.map { it.localDate }.toSet()
    val totals = DayTotals.of(dayMeals)

    val takePicture = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { saved ->
        val uri = pendingCameraUri
        if (saved && uri != null) onLog(LoggingRequest(Uri.parse(uri), mealTimestamp(day)))
    }
    val pickPhoto = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) onLog(LoggingRequest(uri, mealTimestamp(day)))
    }

    fun openCamera() {
        val dir = File(context.cacheDir, "camera").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() } // keep only the capture in progress
        val file = File(dir, "capture-${System.currentTimeMillis()}.jpg")
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
        pendingCameraUri = uri.toString()
        try {
            takePicture.launch(uri)
        } catch (e: ActivityNotFoundException) {
            Toast.makeText(context, "Aucune application appareil photo disponible.", Toast.LENGTH_LONG).show()
        }
    }

    Box(Modifier.fillMaxSize().background(c.surface.copy(alpha = 0.5f))) {
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(
                start = Space.xl, end = Space.xl,
                top = contentPadding.calculateTopPadding() + Space.md,
                bottom = contentPadding.calculateBottomPadding() + 120.dp,
            ),
            verticalArrangement = Arrangement.spacedBy(Space.lg),
        ) {
            item { Text("CalAi", style = DsText.title.copy(fontSize = DsText.number.fontSize), color = c.text) }
            item { WeekStrip(day, loggedDays) { selectedDay = it.toEpochDay() } }
            item { CalorieRingCard(totals.calories, profile.targetCalories.toDouble()) }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(Space.md)) {
                    MacroCard(Macro.Protein, totals.protein, profile.targetProtein.toDouble(), Modifier.weight(1f))
                    MacroCard(Macro.Carbs, totals.carbs, profile.targetCarbs.toDouble(), Modifier.weight(1f))
                    MacroCard(Macro.Fat, totals.fat, profile.targetFat.toDouble(), Modifier.weight(1f))
                }
            }
            item {
                val title = if (day == LocalDate.now()) "Aujourd'hui"
                else day.format(DateTimeFormatter.ofPattern("EEEE d MMMM", french)).replaceFirstChar { it.uppercase() }
                Text(title, style = DsText.title, color = c.text, modifier = Modifier.padding(top = Space.sm))
            }
            if (dayMeals.isEmpty()) {
                item { EmptyMeals() }
            } else {
                items(dayMeals, key = { it.id }) { meal -> MealRow(repo, meal) { onEditMeal(meal) } }
            }
        }

        FloatingActionButton(
            onClick = { showAddSheet = true },
            shape = CircleShape,
            containerColor = c.accent,
            contentColor = c.onAccent,
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .padding(end = Space.xxl, bottom = contentPadding.calculateBottomPadding() + Space.xxl)
                .size(64.dp),
        ) { Icon(Icons.Filled.Add, contentDescription = "Ajouter un repas", modifier = Modifier.size(28.dp)) }
    }

    if (showAddSheet) {
        ModalBottomSheet(onDismissRequest = { showAddSheet = false }, containerColor = c.bg) {
            Column(Modifier.padding(start = Space.xxl, end = Space.xxl, bottom = Space.xxxl), verticalArrangement = Arrangement.spacedBy(Space.lg)) {
                Text("Ajouter un repas", style = DsText.title, color = c.text)
                Row(horizontalArrangement = Arrangement.spacedBy(Space.md)) {
                    AddTile("Scanner", Icons.Filled.CameraAlt, Modifier.weight(1f)) { showAddSheet = false; openCamera() }
                    AddTile("Galerie", Icons.Filled.PhotoLibrary, Modifier.weight(1f)) {
                        showAddSheet = false
                        pickPhoto.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                    }
                    AddTile("Décrire", Icons.Filled.EditNote, Modifier.weight(1f)) {
                        showAddSheet = false
                        onLog(LoggingRequest(null, mealTimestamp(day), describe = true))
                    }
                    AddTile("Saisie", Icons.Filled.Edit, Modifier.weight(1f)) {
                        showAddSheet = false
                        onLog(LoggingRequest(null, mealTimestamp(day)))
                    }
                }
            }
        }
    }
}

@Composable
private fun AddTile(title: String, icon: ImageVector, modifier: Modifier, onClick: () -> Unit) {
    val c = Ds.colors
    Column(
        modifier
            .heightIn(min = 100.dp)
            .clip(RoundedCornerShape(Radius.md))
            .background(c.surface)
            .clickable(onClick = onClick)
            .padding(Space.md),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Space.sm, Alignment.CenterVertically),
    ) {
        Icon(icon, null, tint = c.text, modifier = Modifier.size(28.dp))
        Text(title, style = DsText.headline, color = c.text, maxLines = 1, softWrap = false)
    }
}

@Composable
private fun WeekStrip(selected: LocalDate, loggedDays: Set<LocalDate>, onSelect: (LocalDate) -> Unit) {
    val c = Ds.colors
    val today = LocalDate.now()
    val monday = selected.with(DayOfWeek.MONDAY)
    val days = (0L until 7L).map { monday.plusDays(it) }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = { onSelect(selected.minusDays(7)) }, modifier = Modifier.width(32.dp)) {
            Icon(Icons.Filled.ChevronLeft, "Semaine précédente", tint = c.textMuted)
        }
        days.forEach { d ->
            val isSelected = d == selected
            val future = d.isAfter(today)
            Column(
                Modifier
                    .weight(1f)
                    .alpha(if (future) 0.4f else 1f)
                    .clip(RoundedCornerShape(Radius.sm))
                    .clickable(enabled = !future) { onSelect(d) }
                    .padding(vertical = Space.xs),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Space.xs),
            ) {
                Text(
                    d.dayOfWeek.getDisplayName(TextStyle.NARROW, french).uppercase(),
                    style = DsText.caption, color = c.textMuted,
                )
                Box(
                    Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(if (isSelected) c.accent else c.bg.copy(alpha = 0f))
                        .border(1.dp, if (d in loggedDays) c.text.copy(alpha = 0.6f) else c.border, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("${d.dayOfMonth}", style = DsText.rounded(16), color = if (isSelected) c.onAccent else c.text)
                }
            }
        }
        IconButton(
            onClick = { onSelect(minOf(selected.plusDays(7), today)) },
            enabled = days.last().isBefore(today),
            modifier = Modifier.width(32.dp),
        ) { Icon(Icons.Filled.ChevronRight, "Semaine suivante", tint = c.textMuted) }
    }
}

@Composable
private fun CalorieRingCard(consumed: Double, target: Double) {
    val c = Ds.colors
    val left = target - consumed
    Row(Modifier.fillMaxWidth().card(Space.xl), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            Text("${abs(left).roundToInt()}", style = DsText.display, color = c.text)
            Text(
                if (left >= 0) "Calories restantes" else "Calories au-dessus de l'objectif",
                style = DsText.body, color = if (left >= 0) c.textMuted else c.danger,
            )
            Text("${consumed.roundToInt()} / ${target.roundToInt()} kcal", style = DsText.caption, color = c.textMuted)
        }
        ProgressRing(
            progress = if (target > 0) consumed / target else 0.0,
            color = if (left >= 0) c.accent else c.danger,
            lineWidth = 10.dp,
            modifier = Modifier.size(96.dp),
        ) { Icon(Icons.Filled.LocalFireDepartment, null, tint = c.text, modifier = Modifier.size(28.dp)) }
    }
}

@Composable
private fun MacroCard(macro: Macro, consumed: Double, target: Double, modifier: Modifier) {
    val c = Ds.colors
    val left = target - consumed
    Column(modifier.card(Space.md), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
        Text("${abs(left).roundToInt()} g", style = DsText.rounded(20), color = c.text)
        Text(
            if (left >= 0) "${macro.label} restants" else "${macro.label} en trop",
            style = DsText.caption, color = c.textMuted, minLines = 2, maxLines = 2,
        )
        ProgressRing(
            progress = if (target > 0) consumed / target else 0.0,
            color = macro.color,
            lineWidth = 6.dp,
            modifier = Modifier.size(52.dp).align(Alignment.CenterHorizontally),
        ) { Icon(macro.icon, null, tint = macro.color, modifier = Modifier.size(16.dp)) }
    }
}

@Composable
private fun MealRow(repo: Repository, meal: Meal, onClick: () -> Unit) {
    val c = Ds.colors
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(Radius.md)).clickable(onClick = onClick).card(Space.md),
        horizontalArrangement = Arrangement.spacedBy(Space.md),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        MealThumbnail(repo, meal.photoFile, Modifier.size(72.dp).clip(RoundedCornerShape(Radius.sm)))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(meal.name, style = DsText.headline, color = c.text, maxLines = 1, modifier = Modifier.weight(1f))
                Text(timeOf(meal.createdAt), style = DsText.caption, color = c.textMuted)
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
                Icon(Icons.Filled.LocalFireDepartment, null, tint = c.text, modifier = Modifier.size(14.dp))
                Text("${meal.totalCalories.roundToInt()} kcal", style = DsText.rounded(15), color = c.text)
                if (meal.fromPhoto) Text("estimé", style = DsText.caption, color = c.textMuted)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Space.md)) {
                MacroChip(Macro.Protein, meal.totalProtein)
                MacroChip(Macro.Carbs, meal.totalCarbs)
                MacroChip(Macro.Fat, meal.totalFat)
            }
        }
    }
}

@Composable
fun MealThumbnail(repo: Repository, photoFile: String?, modifier: Modifier) {
    val c = Ds.colors
    val bitmap by produceState<Bitmap?>(null, photoFile) {
        value = if (photoFile == null) null else withContext(Dispatchers.IO) { ImagePrep.thumbnail(repo.photo(photoFile)) }
    }
    Box(modifier.background(c.surface), contentAlignment = Alignment.Center) {
        val b = bitmap
        if (b != null) {
            Image(b.asImageBitmap(), null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else {
            Icon(Icons.Filled.Restaurant, null, tint = c.textMuted)
        }
    }
}

@Composable
private fun EmptyMeals() {
    val c = Ds.colors
    Column(
        Modifier.fillMaxWidth().card().padding(vertical = Space.xxl),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Space.sm),
    ) {
        Icon(Icons.Filled.CameraAlt, null, tint = c.textMuted, modifier = Modifier.size(36.dp))
        Text("Aucun repas enregistré", style = DsText.headline, color = c.text)
        Text("Touchez + pour photographier votre assiette ou saisir un repas.", style = DsText.footnote, color = c.textMuted)
        Spacer(Modifier.height(Space.xs))
    }
}

private fun timeOf(epochMillis: Long): String =
    Instant.ofEpochMilli(epochMillis).atZone(ZoneId.systemDefault()).toLocalTime()
        .format(DateTimeFormatter.ofPattern("HH:mm"))
