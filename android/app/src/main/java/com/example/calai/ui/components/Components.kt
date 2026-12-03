package com.example.calai.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.filled.Grain
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.example.calai.ui.theme.Ds
import com.example.calai.ui.theme.DsText
import com.example.calai.ui.theme.Radius
import com.example.calai.ui.theme.Space
import kotlin.math.roundToInt

/** White (or black) card with a hairline border and a soft shadow, like the iOS `.card()` modifier. */
@Composable
fun Modifier.card(padding: Dp = Space.lg): Modifier {
    val shape = RoundedCornerShape(Radius.md)
    return this
        .shadow(4.dp, shape, ambientColor = Color.Black.copy(alpha = 0.05f), spotColor = Color.Black.copy(alpha = 0.05f))
        .background(Ds.colors.bg, shape)
        .border(1.dp, Ds.colors.border, shape)
        .padding(padding)
}

@Composable
fun PrimaryButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier.fillMaxWidth().heightIn(min = 54.dp),
        shape = CircleShape,
        colors = ButtonDefaults.buttonColors(
            containerColor = Ds.colors.accent,
            contentColor = Ds.colors.onAccent,
            disabledContainerColor = Ds.colors.accent.copy(alpha = 0.35f),
            disabledContentColor = Ds.colors.onAccent,
        ),
    ) { Text(text, style = DsText.headline) }
}

@Composable
fun SecondaryButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Button(
        onClick = onClick,
        modifier = modifier.fillMaxWidth().heightIn(min = 54.dp),
        shape = CircleShape,
        colors = ButtonDefaults.buttonColors(containerColor = Ds.colors.surface, contentColor = Ds.colors.text),
    ) { Text(text, style = DsText.headline) }
}

@Composable
fun ProgressRing(
    progress: Double,
    color: Color,
    modifier: Modifier = Modifier,
    lineWidth: Dp = 8.dp,
    center: @Composable BoxScope.() -> Unit = {},
) {
    val track = Ds.colors.ringTrack
    Box(modifier, contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val stroke = lineWidth.toPx()
            val inset = stroke / 2
            val arcSize = androidx.compose.ui.geometry.Size(size.width - stroke, size.height - stroke)
            val topLeft = androidx.compose.ui.geometry.Offset(inset, inset)
            drawArc(track, 0f, 360f, false, topLeft, arcSize, style = Stroke(stroke))
            val sweep = (progress.coerceIn(0.0, 1.0) * 360).toFloat()
            if (sweep > 0f) drawArc(color, -90f, sweep, false, topLeft, arcSize, style = Stroke(stroke, cap = StrokeCap.Round))
        }
        center()
    }
}

@Composable
fun OptionCard(
    title: String,
    selected: Boolean,
    onClick: () -> Unit,
    subtitle: String? = null,
    icon: ImageVector? = null,
) {
    val c = Ds.colors
    val fg = if (selected) c.onAccent else c.text
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clip(RoundedCornerShape(Radius.md))
            .background(if (selected) c.accent else c.surface)
            .clickable(onClick = onClick)
            .padding(horizontal = Space.xl, vertical = Space.md),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Space.md),
    ) {
        if (icon != null) Icon(icon, contentDescription = null, tint = fg, modifier = Modifier.width(28.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = DsText.headline, color = fg)
            if (subtitle != null) {
                Text(subtitle, style = DsText.footnote, color = if (selected) c.onAccent.copy(alpha = 0.8f) else c.textMuted)
            }
        }
    }
}

enum class Macro(val label: String, val icon: ImageVector) {
    Protein("Protéines", Icons.Filled.FitnessCenter),
    Carbs("Glucides", Icons.Filled.Grain),
    Fat("Lipides", Icons.Filled.WaterDrop);

    val color: Color
        @Composable get() = when (this) {
            Protein -> Ds.colors.protein
            Carbs -> Ds.colors.carbs
            Fat -> Ds.colors.fat
        }

    val letter: String get() = when (this) {
        Protein -> "P"
        Carbs -> "G"
        Fat -> "L"
    }
}

@Composable
fun MacroChip(macro: Macro, grams: Double) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
        Box(Modifier.size(8.dp).clip(CircleShape).background(macro.color))
        Text("${grams.roundToInt()} g", style = DsText.caption, color = Ds.colors.textMuted)
    }
}

/** Title row for full-screen pages (back/close button, centred title, optional trailing action). */
@Composable
fun ScreenHeader(
    title: String,
    navigationIcon: ImageVector? = null,
    onNavigation: () -> Unit = {},
    trailing: @Composable () -> Unit = {},
) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = Space.sm),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (navigationIcon != null) {
            IconButton(onClick = onNavigation) { Icon(navigationIcon, contentDescription = "Retour", tint = Ds.colors.text) }
        } else {
            Spacer(Modifier.width(Space.md))
        }
        Text(title, style = DsText.headline.copy(fontWeight = FontWeight.SemiBold), color = Ds.colors.text, modifier = Modifier.weight(1f))
        trailing()
    }
}

/** − value + row used for numbers in Settings. */
@Composable
fun StepperRow(label: String, onMinus: () -> Unit, onPlus: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = Space.xs),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, style = DsText.body, color = Ds.colors.text, modifier = Modifier.weight(1f))
        StepButton("−", onMinus)
        Spacer(Modifier.width(Space.sm))
        StepButton("+", onPlus)
    }
}

@Composable
private fun StepButton(symbol: String, onClick: () -> Unit) {
    Box(
        Modifier.size(36.dp).clip(CircleShape).background(Ds.colors.surface).clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Text(symbol, style = DsText.headline, color = Ds.colors.text) }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(text.uppercase(), style = DsText.caption, color = Ds.colors.textMuted, modifier = modifier.padding(top = Space.lg, bottom = Space.sm))
}
