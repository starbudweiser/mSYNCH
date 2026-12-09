package fr.stephan.msynch.theme

import androidx.compose.ui.graphics.Color

data class FlatRoundPalette(
    val bg: Color,
    val side: Color,
    val main: Color,
    val card: Color,
    val floatSurface: Color,
    val control: Color,
    val selected: Color,
    val border: Color,
    val textStrong: Color,
    val text: Color,
    val textMuted: Color,
    val brandM: Color,
    val accent: Color,
    val onAccent: Color,
    val accentText: Color,
    val cyanBg: Color = Color(0xFF7DD3E8),
    val cyanFg: Color = Color(0xFF092C36),
    val mintBg: Color = Color(0xFF8EE6AD),
    val mintFg: Color = Color(0xFF0E331C),
    val lavBg: Color = Color(0xFFB8A9FF),
    val lavFg: Color = Color(0xFF20164D),
    val peachBg: Color = Color(0xFFF9CF87),
    val peachFg: Color = Color(0xFF422804),
    val lilacBg: Color = Color(0xFFE2A8F8),
    val lilacFg: Color = Color(0xFF381147),
    val coralBg: Color = Color(0xFFF79D9D),
    val coralFg: Color = Color(0xFF4A1010)
)

object FlatRoundColors {
    val Dark = FlatRoundPalette(
        bg = Color(0xFF131316),
        side = Color(0xFF232327),
        main = Color(0xFF1C1C1F),
        card = Color(0xFF232327),
        floatSurface = Color(0xFF2C2C31),
        control = Color(0xFF2C2C31),
        selected = Color(0xFF35353A),
        border = Color(0x17FFFFFF),
        textStrong = Color(0xFFFFFFFF),
        text = Color(0xFFF5F5F7),
        textMuted = Color(0xFF98989F),
        brandM = Color(0xFF7DD3E8),
        accent = Color(0xFF84C2FF),
        onAccent = Color(0xFF062847),
        accentText = Color(0xFF84C2FF)
    )

    val LightSand = FlatRoundPalette(
        bg = Color(0xFFECE3D0),
        side = Color(0xFFF7F1E3),
        main = Color(0xFFF7F1E3),
        card = Color(0xFFEFE7D3),
        floatSurface = Color(0xFFFBF7EC),
        control = Color(0xFFE1D6BD),
        selected = Color(0xFFDBCDAE),
        border = Color(0xFFD6C9AB),
        textStrong = Color(0xFF1C180E),
        text = Color(0xFF2B2619),
        textMuted = Color(0xFF5C533D),
        brandM = Color(0xFFA8501C),
        accent = Color(0xFFE78A4E),
        onAccent = Color(0xFF1C180E),
        accentText = Color(0xFFA8501C)
    )
}
