package com.example.calai.ui.onboarding

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.TrendingDown
import androidx.compose.material.icons.automirrored.filled.TrendingFlat
import androidx.compose.material.icons.automirrored.filled.TrendingUp
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.example.calai.data.ActivityLevel
import com.example.calai.data.Goal
import com.example.calai.data.NutritionTargets
import com.example.calai.data.Profile
import com.example.calai.data.Sex
import com.example.calai.ui.components.Macro
import com.example.calai.ui.components.OptionCard
import com.example.calai.ui.components.PrimaryButton
import com.example.calai.ui.components.card
import com.example.calai.ui.theme.Ds
import com.example.calai.ui.theme.DsText
import com.example.calai.ui.theme.Space
import java.time.LocalDate
import kotlin.math.roundToInt

private const val STEPS = 7 // welcome, sex, age, body, activity, goal, plan

@Composable
fun OnboardingScreen(onDone: (Profile) -> Unit) {
    var step by rememberSaveable { mutableIntStateOf(0) }
    var sex by rememberSaveable { mutableStateOf<Sex?>(null) }
    var age by rememberSaveable { mutableFloatStateOf(30f) }
    var height by rememberSaveable { mutableFloatStateOf(170f) }
    var weight by rememberSaveable { mutableFloatStateOf(70f) }
    var activity by rememberSaveable { mutableStateOf<ActivityLevel?>(null) }
    var goal by rememberSaveable { mutableStateOf<Goal?>(null) }

    BackHandler(enabled = step > 0) { step-- }

    fun profile(): Profile = Profile(
        sex = sex ?: Sex.Male,
        birthEpochDay = LocalDate.now().minusYears(age.roundToInt().toLong()).toEpochDay(),
        heightCm = height.roundToInt().toDouble(),
        weightKg = weight.roundToInt().toDouble(),
        activity = activity ?: ActivityLevel.Light,
        goal = goal ?: Goal.Maintain,
    ).withRecomputedTargets()

    val canContinue = when (step) {
        1 -> sex != null
        4 -> activity != null
        5 -> goal != null
        else -> true
    }
    val c = Ds.colors

    Column(Modifier.fillMaxSize().background(c.bg).systemBarsPadding()) {
        if (step > 0) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = Space.lg, vertical = Space.sm),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Space.lg),
            ) {
                IconButton(onClick = { step-- }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Retour", tint = c.text) }
                LinearProgressIndicator(
                    progress = { step.toFloat() / (STEPS - 1) },
                    modifier = Modifier.weight(1f),
                    color = c.accent,
                    trackColor = c.surface,
                )
            }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Space.xxl, vertical = Space.xxl),
            verticalArrangement = Arrangement.spacedBy(Space.md),
        ) {
            when (step) {
                0 -> {
                    Spacer(Modifier.height(80.dp))
                    Icon(Icons.Filled.Restaurant, null, tint = c.accent, modifier = Modifier.size(72.dp))
                    Text("CalAi", style = DsText.display, color = c.text)
                    Text(
                        "Photographiez votre assiette : l'IA reconnaît les aliments et estime les calories et les macros.",
                        style = DsText.body, color = c.textMuted,
                    )
                }
                1 -> {
                    Question("Votre sexe", "Il sert au calcul de votre métabolisme de base.")
                    Sex.entries.forEach { s -> OptionCard(s.label, selected = sex == s, onClick = { sex = s }) }
                }
                2 -> {
                    Question("Votre âge", "Votre âge influence vos besoins énergétiques.")
                    BigValue("${age.roundToInt()} ans")
                    DsSlider(age, { age = it }, 13f..100f)
                }
                3 -> {
                    Question("Taille et poids", "Vous pourrez les modifier à tout moment.")
                    Text("Taille", style = DsText.headline, color = c.text)
                    BigValue("${height.roundToInt()} cm")
                    DsSlider(height, { height = it }, 120f..220f)
                    Spacer(Modifier.height(Space.lg))
                    Text("Poids", style = DsText.headline, color = c.text)
                    BigValue("${weight.roundToInt()} kg")
                    DsSlider(weight, { weight = it }, 35f..200f)
                }
                4 -> {
                    Question("Votre niveau d'activité", "En moyenne, sur une semaine.")
                    ActivityLevel.entries.forEach { a ->
                        OptionCard(a.label, selected = activity == a, onClick = { activity = a }, subtitle = a.detail)
                    }
                }
                5 -> {
                    Question("Votre objectif", "Nous ajustons votre apport quotidien en conséquence.")
                    Goal.entries.forEach { g ->
                        val icon = when (g) {
                            Goal.Lose -> Icons.AutoMirrored.Filled.TrendingDown
                            Goal.Maintain -> Icons.AutoMirrored.Filled.TrendingFlat
                            Goal.Gain -> Icons.AutoMirrored.Filled.TrendingUp
                        }
                        OptionCard(g.label, selected = goal == g, onClick = { goal = g }, icon = icon)
                    }
                }
                else -> {
                    Question("Votre plan est prêt", "Recommandation quotidienne, modifiable dans les réglages.")
                    val p = profile()
                    PlanSummary(NutritionTargets(p.targetCalories, p.targetProtein, p.targetCarbs, p.targetFat))
                }
            }
        }
        PrimaryButton(
            text = when (step) {
                0 -> "Commencer"
                STEPS - 1 -> "C'est parti"
                else -> "Continuer"
            },
            onClick = { if (step < STEPS - 1) step++ else onDone(profile()) },
            enabled = canContinue,
            modifier = Modifier.padding(Space.xxl),
        )
    }
}

@Composable
private fun Question(title: String, subtitle: String) {
    Column(Modifier.padding(bottom = Space.lg), verticalArrangement = Arrangement.spacedBy(Space.sm)) {
        Text(title, style = DsText.title, color = Ds.colors.text)
        Text(subtitle, style = DsText.body, color = Ds.colors.textMuted)
    }
}

@Composable
private fun BigValue(text: String) {
    Text(text, style = DsText.number, color = Ds.colors.text, modifier = Modifier.fillMaxWidth())
}

@Composable
private fun DsSlider(value: Float, onChange: (Float) -> Unit, range: ClosedFloatingPointRange<Float>) {
    Slider(
        value = value,
        onValueChange = { onChange(it.roundToInt().toFloat()) },
        valueRange = range,
        colors = SliderDefaults.colors(
            thumbColor = Ds.colors.accent,
            activeTrackColor = Ds.colors.accent,
            inactiveTrackColor = Ds.colors.surface,
        ),
    )
}

@Composable
fun PlanSummary(targets: NutritionTargets) {
    val c = Ds.colors
    Column(verticalArrangement = Arrangement.spacedBy(Space.lg)) {
        Row(Modifier.fillMaxWidth().card(Space.xl), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("${targets.calories}", style = DsText.display, color = c.text)
                Text("kcal par jour", style = DsText.body, color = c.textMuted)
            }
            Icon(Icons.Filled.LocalFireDepartment, null, tint = c.text, modifier = Modifier.size(36.dp))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Space.md)) {
            listOf(Macro.Protein to targets.protein, Macro.Carbs to targets.carbs, Macro.Fat to targets.fat).forEach { (m, g) ->
                Column(Modifier.weight(1f).card(Space.md), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                    Icon(m.icon, null, tint = m.color, modifier = Modifier.size(20.dp).background(c.bg, CircleShape))
                    Text("$g g", style = DsText.rounded(20), color = c.text)
                    Text(m.label, style = DsText.caption, color = c.textMuted)
                }
            }
        }
    }
}
