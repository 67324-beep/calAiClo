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
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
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
    data object Analyzing : Phase
    data class Failed(val message: String) : Phase
    data class Editing(val estimate: MealEstimate?) : Phase
}

/** Photo → Gemini analysis → editable result → save. Full screen. */
@Composable
fun LogMealScreen(request: LoggingRequest, repo: Repository, onClose: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var phase by remember { mutableStateOf<Phase>(Phase.Analyzing) }
    var jpeg by remember { mutableStateOf<ByteArray?>(null) }
    var preview by remember { mutableStateOf<Bitmap?>(null) }

    BackHandler(onBack = onClose)

    suspend fun analyze() {
        val photo = jpeg
        if (photo == null) {
            phase = Phase.Failed("Cette photo n'a pas pu être lue.")
            return
        }
        phase = Phase.Analyzing
        phase = try {
            Phase.Editing(GeminiVisionService.analyze(context, photo))
        } catch (e: CancellationException) {
            throw e // the screen is gone: a cancelled analysis is not a failure to show
        } catch (e: Exception) {
            Phase.Failed(e.message ?: "L'analyse a échoué.")
        }
    }

    LaunchedEffect(request) {
        val uri = request.photo
        if (uri == null) {
            phase = Phase.Editing(null)
        } else {
            val bytes = withContext(Dispatchers.IO) { ImagePrep.loadJpeg(context, uri) }
            jpeg = bytes
            preview = bytes?.let { withContext(Dispatchers.Default) { ImagePrep.decode(it) } }
            analyze()
        }
    }

    when (val p = phase) {
        Phase.Analyzing -> AnalyzingView(preview, onClose)
        is Phase.Failed -> AnalysisErrorView(
            message = p.message,
            onClose = onClose,
            retry = { scope.launch { analyze() } },
            manual = { phase = Phase.Editing(null) },
        )
        is Phase.Editing -> {
            val photo = jpeg
            val refine: Refine? = if (photo != null && VisionSettings.hasApiKey(context)) {
                val action: Refine = { correction, previous -> GeminiVisionService.analyze(context, photo, correction, previous) }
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

@Composable
private fun AnalyzingView(preview: Bitmap?, onClose: () -> Unit) {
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
                Text("Analyse de votre assiette…", style = DsText.headline, color = c.text)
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
