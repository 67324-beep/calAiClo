package com.example.calai.data

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.Period
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.roundToInt

@Serializable
enum class Sex(val label: String) {
    Male("Homme"),
    Female("Femme"),
}

@Serializable
enum class ActivityLevel(val factor: Double, val label: String, val detail: String) {
    Sedentary(1.2, "Sédentaire", "Peu ou pas de sport"),
    Light(1.375, "Légèrement actif", "1 à 3 séances par semaine"),
    Moderate(1.55, "Actif", "3 à 5 séances par semaine"),
    Active(1.725, "Très actif", "6 séances ou plus par semaine"),
}

@Serializable
enum class Goal(val label: String) {
    Lose("Perdre du poids"),
    Maintain("Maintenir"),
    Gain("Prendre du poids"),
}

data class NutritionTargets(val calories: Int, val protein: Int, val carbs: Int, val fat: Int) {
    companion object {
        /** Mifflin–St Jeor BMR × activity, adjusted for the goal. Protein 1.8 g/kg, fat 27 % of energy, carbs = rest. */
        fun compute(sex: Sex, age: Int, heightCm: Double, weightKg: Double, activity: ActivityLevel, goal: Goal): NutritionTargets {
            val bmr = 10 * weightKg + 6.25 * heightCm - 5 * age + if (sex == Sex.Male) 5 else -161
            var kcal = bmr * activity.factor
            kcal += when (goal) {
                Goal.Lose -> -500.0
                Goal.Maintain -> 0.0
                Goal.Gain -> 300.0
            }
            kcal = max(kcal, if (sex == Sex.Male) 1500.0 else 1200.0)
            val protein = 1.8 * weightKg
            val fat = kcal * 0.27 / 9
            val carbs = max((kcal - protein * 4 - fat * 9) / 4, 0.0)
            return NutritionTargets(kcal.roundToInt(), protein.roundToInt(), carbs.roundToInt(), fat.roundToInt())
        }
    }
}

@Serializable
data class Profile(
    val sex: Sex,
    val birthEpochDay: Long,
    val heightCm: Double,
    val weightKg: Double,
    val activity: ActivityLevel,
    val goal: Goal,
    val targetCalories: Int = 0,
    val targetProtein: Int = 0,
    val targetCarbs: Int = 0,
    val targetFat: Int = 0,
) {
    val age: Int get() = Period.between(LocalDate.ofEpochDay(birthEpochDay), LocalDate.now()).years

    fun withRecomputedTargets(): Profile {
        val t = NutritionTargets.compute(sex, age, heightCm, weightKg, activity, goal)
        return copy(targetCalories = t.calories, targetProtein = t.protein, targetCarbs = t.carbs, targetFat = t.fat)
    }
}

/** One food recognised on the plate, with its own portion and macros. */
@Serializable
data class FoodItem(
    val name: String,
    val portion: String,
    val grams: Double,
    val calories: Double,
    val proteinGrams: Double,
    val carbsGrams: Double,
    val fatGrams: Double,
)

@Serializable
data class Meal(
    val id: String,
    val createdAt: Long,
    val name: String,
    val photoFile: String? = null,
    /** Values for one serving, as confirmed by the user. */
    val calories: Double,
    val weightGrams: Double,
    val proteinGrams: Double,
    val carbsGrams: Double,
    val fatGrams: Double,
    val servings: Double = 1.0,
    val fromPhoto: Boolean = false,
    /** The untouched estimate (what the model said vs what was logged). */
    val estimatedCalories: Double? = null,
    val estimatedWeightGrams: Double? = null,
    val estimatedProteinGrams: Double? = null,
    val estimatedCarbsGrams: Double? = null,
    val estimatedFatGrams: Double? = null,
    val model: String? = null,
    val items: List<FoodItem> = emptyList(),
) {
    val totalCalories: Double get() = calories * servings
    val totalProtein: Double get() = proteinGrams * servings
    val totalCarbs: Double get() = carbsGrams * servings
    val totalFat: Double get() = fatGrams * servings
    val localDate: LocalDate get() = createdAt.toLocalDate()
}

@Serializable
data class WeightEntry(val epochMillis: Long, val weightKg: Double)

@Serializable
data class AppData(
    val profile: Profile? = null,
    val meals: List<Meal> = emptyList(),
    val weights: List<WeightEntry> = emptyList(),
)

data class DayTotals(val calories: Double, val protein: Double, val carbs: Double, val fat: Double) {
    companion object {
        fun of(meals: List<Meal>) = DayTotals(
            meals.sumOf { it.totalCalories },
            meals.sumOf { it.totalProtein },
            meals.sumOf { it.totalCarbs },
            meals.sumOf { it.totalFat },
        )
    }
}

fun Long.toLocalDate(): LocalDate = Instant.ofEpochMilli(this).atZone(ZoneId.systemDefault()).toLocalDate()

/** Meals logged on another day land on that day, at the current time of day. */
fun mealTimestamp(day: LocalDate): Long {
    val zone = ZoneId.systemDefault()
    if (day == LocalDate.now()) return System.currentTimeMillis()
    return day.atTime(LocalTime.now()).atZone(zone).toInstant().toEpochMilli()
}

fun defaultMealName(epochMillis: Long): String {
    val hour = Instant.ofEpochMilli(epochMillis).atZone(ZoneId.systemDefault()).hour
    return when (hour) {
        in 4..10 -> "Petit-déjeuner"
        in 11..14 -> "Déjeuner"
        in 15..17 -> "Collation"
        else -> "Dîner"
    }
}
