package com.example.calai.ui.logging

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.example.calai.ai.GeminiVisionService
import com.example.calai.ai.ImagePrep
import com.example.calai.ai.MealEstimate
import com.example.calai.data.Repository
import com.example.calai.data.VisionSettings
import com.example.calai.ui.components.PrimaryButton
import com.example.calai.ui.components.ScreenHeader
import com.example.calai.ui.components.SecondaryButton
import com.example.calai.ui.home.LoggingRequest
import com.example.calai.ui.theme.Ds
import com.example.calai.ui.theme.DsText
import com.example.calai.ui.theme.Radius
import com.example.calai.ui.theme.Space
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private sealed interface Phase {
    data object Describing : Phase
    data object Analyzing : Phase
    data class Failed(val message: String) : Phase
    data class Editing(val estimate: MealEstimate?) : Phase
}

/** Photo (or typed description) → Gemini analysis → editable result → save. Full screen. */
@Composable
fun LogMealScreen(request: LoggingRequest, repo: Repository, onClose: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var phase by remember { mutableStateOf<Phase>(if (request.describe) Phase.Describing else Phase.Analyzing) }
    var jpeg by remember { mutableStateOf<ByteArray?>(null) }
    var preview by remember { mutableStateOf<Bitmap?>(null) }
    var description by rememberSaveable { mutableStateOf("") }

    BackHandler(onBack = onClose)

    suspend fun analyze() {
        val photo = jpeg
        val text = description.trim()
        if (request.describe) {
            if (text.isEmpty()) {
                phase = Phase.Describing
                return
            }
        } else if (photo == null) {
            phase = Phase.Failed("Cette photo n'a pas pu être lue.")
            return
        }
        phase = Phase.Analyzing
        phase = try {
            val estimate = if (request.describe) {
                GeminiVisionService.analyze(context, jpeg = null, description = text)
            } else {
                GeminiVisionService.analyze(context, photo)
            }
            Phase.Editing(estimate)
        } catch (e: CancellationException) {
            throw e // the screen is gone: a cancelled analysis is not a failure to show
        } catch (e: Exception) {
            Phase.Failed(e.message ?: "L'analyse a échoué.")
        }
    }

    LaunchedEffect(request) {
        val uri = request.photo
        if (request.describe) {
            // Waits on DescribeView: the analysis starts when the user taps "Analyser".
        } else if (uri == null) {
            phase = Phase.Editing(null)
        } else {
            val bytes = withContext(Dispatchers.IO) { ImagePrep.loadJpeg(context, uri) }
            jpeg = bytes
            preview = bytes?.let { withContext(Dispatchers.Default) { ImagePrep.decode(it) } }
            analyze()
        }
    }

    when (val p = phase) {
        Phase.Describing -> DescribeView(
            text = description,
            onTextChange = { description = it },
            onClose = onClose,
            analyze = { scope.launch { analyze() } },
        )
        Phase.Analyzing -> AnalyzingView(preview, onClose, fromPhoto = !request.describe)
        is Phase.Failed -> AnalysisErrorView(
            message = p.message,
            onClose = onClose,
            retry = { scope.launch { analyze() } },
            manual = { phase = Phase.Editing(null) },
        )
        is Phase.Editing -> {
            val photo = jpeg
            val text = description.trim()
            val refine: Refine? = if (!VisionSettings.hasApiKey(context)) {
                null
            } else if (photo != null) {
                val action: Refine = { correction, previous -> GeminiVisionService.analyze(context, photo, correction, previous) }
                action
            } else if (request.describe && text.isNotEmpty()) {
                val action: Refine = { correction, previous ->
                    GeminiVisionService.analyze(context, null, correction, previous, description = text)
                }
                action
            } else {
                null
            }
            MealEditorScreen(
                mode = EditorMode.New(p.estimate, photo, preview, request.timestamp),
                repo = repo,
                refine = refine,
                onDone = onClose,
            )
        }
    }
}

/** "Décrire": the user types the meal ("une assiette de pâtes carbonara et un verre de vin rouge"). */
@Composable
private fun DescribeView(text: String, onTextChange: (String) -> Unit, onClose: () -> Unit, analyze: () -> Unit) {
    val c = Ds.colors
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    Column(Modifier.fillMaxSize().background(c.bg).systemBarsPadding().imePadding()) {
        ScreenHeader("", Icons.Filled.Close, onClose)
        Column(Modifier.fillMaxSize().padding(Space.xxl), verticalArrangement = Arrangement.spacedBy(Space.lg)) {
            Text("Qu'avez-vous mangé ?", style = DsText.title, color = c.text)
            Text(
                "Décrivez le plat, et la quantité si vous la connaissez. Gemini estime les calories et les macros.",
                style = DsText.footnote, color = c.textMuted,
            )
            OutlinedTextField(
                value = text,
                onValueChange = onTextChange,
                placeholder = { Text("ex. « une assiette de pâtes carbonara et un verre de vin rouge »", style = DsText.body) },
                minLines = 3,
                maxLines = 6,
                shape = RoundedCornerShape(Radius.sm),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = c.accent,
                    unfocusedBorderColor = c.border,
                    cursorColor = c.accent,
                    focusedTextColor = c.text,
                    unfocusedTextColor = c.text,
                    focusedPlaceholderColor = c.textMuted,
                    unfocusedPlaceholderColor = c.textMuted,
                ),
                modifier = Modifier.fillMaxWidth().focusRequester(focus),
            )
            PrimaryButton("Analyser", analyze, enabled = text.isNotBlank())
        }
    }
}

@Composable
private fun AnalyzingView(preview: Bitmap?, onClose: () -> Unit, fromPhoto: Boolean = true) {
    val c = Ds.colors
    val transition = rememberInfiniteTransition(label = "scan")
    val scanY by transition.animateFloat(
        initialValue = -140f, targetValue = 140f,
        animationSpec = infiniteRepeatable(tween(1400), RepeatMode.Reverse), label = "scanOffset",
    )
    Column(Modifier.fillMaxSize().background(c.bg).systemBarsPadding()) {
        ScreenHeader("", Icons.Filled.Close, onClose)
        Column(
            Modifier.fillMaxSize().padding(Space.xxl),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Space.xxl, Alignment.CenterVertically),
        ) {
            Box(Modifier.size(300.dp).clip(RoundedCornerShape(Radius.lg)).background(c.surface), contentAlignment = Alignment.Center) {
                if (preview != null) {
                    Image(preview.asImageBitmap(), null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
                } else if (!fromPhoto) {
                    Icon(Icons.Filled.EditNote, null, tint = c.textMuted, modifier = Modifier.size(64.dp))
                }
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(80.dp)
                        .offset(y = scanY.dp)
                        .background(Brush.verticalGradient(listOf(Color.Transparent, Color.White.copy(alpha = 0.55f), Color.Transparent))),
                )
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Space.sm)) {
                CircularProgressIndicator(color = c.accent, modifier = Modifier.size(28.dp), strokeWidth = 3.dp)
                Text(if (fromPhoto) "Analyse de votre assiette…" else "Analyse de votre repas…", style = DsText.headline, color = c.text)
                Text(
                    "Reconnaissance des aliments et des portions par Gemini.",
                    style = DsText.footnote, color = c.textMuted, textAlign = TextAlign.Center,
                )
            }
        }
    }
}

@Composable
private fun AnalysisErrorView(message: String, onClose: () -> Unit, retry: () -> Unit, manual: () -> Unit) {
    val c = Ds.colors
    Column(Modifier.fillMaxSize().background(c.bg).systemBarsPadding()) {
        ScreenHeader("", Icons.Filled.Close, onClose)
        Column(
            Modifier.fillMaxSize().padding(Space.xxl),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Space.lg, Alignment.CenterVertically),
        ) {
            Icon(Icons.Filled.Warning, null, tint = c.danger, modifier = Modifier.size(40.dp))
            Text("Analyse impossible", style = DsText.title, color = c.text)
            Text(message, style = DsText.body, color = c.textMuted, textAlign = TextAlign.Center)
            PrimaryButton("Réessayer", retry)
            SecondaryButton("Saisir manuellement", manual)
        }
    }
}
