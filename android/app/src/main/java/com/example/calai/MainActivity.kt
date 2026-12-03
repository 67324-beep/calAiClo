package com.example.calai

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.automirrored.filled.ShowChart
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import com.example.calai.data.Meal
import com.example.calai.data.Repository
import com.example.calai.data.WeightEntry
import com.example.calai.ui.home.HomeScreen
import com.example.calai.ui.home.LoggingRequest
import com.example.calai.ui.logging.EditorMode
import com.example.calai.ui.logging.LogMealScreen
import com.example.calai.ui.logging.MealEditorScreen
import com.example.calai.ui.onboarding.OnboardingScreen
import com.example.calai.ui.progress.ProgressScreen
import com.example.calai.ui.settings.SettingsScreen
import com.example.calai.ui.theme.CalAiTheme
import com.example.calai.ui.theme.Ds
import com.example.calai.ui.theme.DsText

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            CalAiTheme { AppRoot() }
        }
    }
}

private enum class Tab(val label: String, val icon: ImageVector) {
    Home("Accueil", Icons.Filled.Home),
    Progress("Progrès", Icons.AutoMirrored.Filled.ShowChart),
    Settings("Réglages", Icons.Filled.Settings),
}

@Composable
private fun AppRoot() {
    val context = LocalContext.current
    val repo = remember { Repository.get(context) }
    val data by repo.data.collectAsState()
    val c = Ds.colors

    val profile = data.profile
    if (profile == null) {
        OnboardingScreen(onDone = { p ->
            repo.update { d ->
                d.copy(profile = p, weights = d.weights + WeightEntry(System.currentTimeMillis(), p.weightKg))
            }
        })
        return
    }

    var tab by rememberSaveable { mutableIntStateOf(0) }
    var logging by remember { mutableStateOf<LoggingRequest?>(null) }
    var editing by remember { mutableStateOf<Meal?>(null) }

    Box(Modifier.fillMaxSize().background(c.bg)) {
        Scaffold(
            containerColor = c.bg,
            bottomBar = {
                NavigationBar(containerColor = c.bg) {
                    Tab.entries.forEachIndexed { index, t ->
                        NavigationBarItem(
                            selected = tab == index,
                            onClick = { tab = index },
                            icon = { Icon(t.icon, contentDescription = null) },
                            label = { Text(t.label, style = DsText.caption) },
                            colors = NavigationBarItemDefaults.colors(
                                selectedIconColor = c.text,
                                selectedTextColor = c.text,
                                unselectedIconColor = c.textMuted,
                                unselectedTextColor = c.textMuted,
                                indicatorColor = c.surface,
                            ),
                        )
                    }
                }
            },
        ) { padding ->
            when (Tab.entries[tab]) {
                Tab.Home -> HomeScreen(
                    repo = repo,
                    profile = profile,
                    meals = data.meals,
                    contentPadding = padding,
                    onLog = { logging = it },
                    onEditMeal = { editing = it },
                )
                Tab.Progress -> ProgressScreen(repo, data, padding)
                Tab.Settings -> SettingsScreen(repo, profile, padding)
            }
        }

        // Full-screen overlays above the tabs. The empty pointerInput makes them hit targets,
        // so taps never reach the tab content underneath.
        logging?.let { request ->
            key(request) {
                Box(Modifier.fillMaxSize().pointerInput(Unit) {}) {
                    LogMealScreen(request = request, repo = repo, onClose = { logging = null })
                }
            }
        }
        editing?.let { meal ->
            key(meal.id) {
                Box(Modifier.fillMaxSize().pointerInput(Unit) {}) {
                    MealEditorScreen(mode = EditorMode.Edit(meal), repo = repo, refine = null, onDone = { editing = null })
                }
            }
        }
    }
}
