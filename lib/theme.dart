import 'package:material_ui/material_ui.dart';

// Cores financeiras de PREENCHIMENTO: barras, gráficos, bolinhas e fundos. Para texto e ícone pequeno,
// use `cor.ink(context)`; para o fundo suave de etiquetas e ícones, `cor.soft(context)`.
const brandColor = Color(0xFF2E6B5E);
const incomeColor = Color(0xFF2E9E6A);
const expenseColor = Color(0xFFD9534F);
const debtColor = Color(0xFFE08A3C);
const investColor = Color(0xFF4A78C2);
const planColor = Color(0xFF00897B);
const variableColor = Color(0xFF8E6BBF);

/// Tom de cada cor financeira para texto (tema claro, tema escuro). Todos têm contraste de pelo menos 5:1
/// no fundo do app, nos cartões e em cima do fundo suave da própria cor (teste em test/theme_test.dart).
final financeInks = <Color, (Color, Color)>{
  brandColor: (Color(0xFF1F5A4D), Color(0xFF8FD0BF)),
  incomeColor: (Color(0xFF1B6B47), Color(0xFF7BD3A6)),
  expenseColor: (Color(0xFFA8322E), Color(0xFFF4A19D)),
  debtColor: (Color(0xFF8A4B0F), Color(0xFFF2B27A)),
  investColor: (Color(0xFF2F5A9E), Color(0xFF9DBCEB)),
  planColor: (Color(0xFF00655A), Color(0xFF6FCFC3)),
  variableColor: (Color(0xFF68479C), Color(0xFFC9B1EA)),
};

extension FinanceTone on Color {
  /// A mesma cor num tom legível como texto. Cores que não são financeiras voltam iguais.
  Color ink(BuildContext context) => inkFor(Theme.of(context).brightness);

  Color inkFor(Brightness b) {
    final tones = financeInks[this];
    if (tones == null) return this;
    return b == Brightness.dark ? tones.$2 : tones.$1;
  }

  /// Fundo suave da cor (etiquetas, avisos e círculos de ícone).
  Color soft(BuildContext context) => softFor(Theme.of(context).brightness);

  Color softFor(Brightness b) => withValues(alpha: b == Brightness.dark ? 0.22 : 0.14);
}

/// Degradê verde do destaque do Início e do botão "Novo". Texto branco por cima.
const heroGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [Color(0xFF1B4A3D), Color(0xFF276052)],
);

/// Raio dos cartões.
const cardRadius = 18.0;

ColorScheme _scheme(Brightness b) {
  final seed = ColorScheme.fromSeed(seedColor: brandColor, brightness: b);
  if (b == Brightness.dark) return seed;
  return seed.copyWith(
    primary: const Color(0xFF1D5848),
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFDCEDE6),
    onPrimaryContainer: const Color(0xFF123F33),
    secondaryContainer: const Color(0xFFE3EFEA),
    onSecondaryContainer: const Color(0xFF164A3C),
    onSurface: const Color(0xFF17302A),
    onSurfaceVariant: const Color(0xFF55655F),
    outlineVariant: const Color(0xFFD3DED9),
    surfaceContainerLow: const Color(0xFFF7FAF8),
    surfaceContainer: const Color(0xFFF1F5F3),
    surfaceContainerHigh: const Color(0xFFEDF3F0),
    surfaceContainerHighest: const Color(0xFFE1E9E5),
    error: const Color(0xFFA8322E),
  );
}

ThemeData buildTheme(Brightness b) {
  final scheme = _scheme(b);
  final light = b == Brightness.light;
  final button = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: light ? const Color(0xFFF1F5F3) : scheme.surface,
    textTheme: base.textTheme.copyWith(
      titleMedium: base.textTheme.titleMedium?.copyWith(fontSize: 17, letterSpacing: -0.1),
    ),
    cardTheme: CardThemeData(
      elevation: light ? 2 : 0,
      shadowColor: const Color(0x331B4A3D),
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cardRadius),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      isDense: true,
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: button)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: button, side: BorderSide(color: scheme.outlineVariant)),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: button)),
    // Escolha marcada: fundo e contorno, para não depender só de um tom parecido.
    chipTheme: ChipThemeData(
      side: WidgetStateBorderSide.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? BorderSide(color: scheme.primary, width: 1.5)
            : BorderSide(color: scheme.outlineVariant),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: light ? Colors.white : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    menuTheme: light
        ? const MenuThemeData(style: MenuStyle(backgroundColor: WidgetStatePropertyAll(Colors.white)))
        : null,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      scrolledUnderElevation: 0,
      backgroundColor: light ? const Color(0xFFF1F5F3) : scheme.surface,
    ),
  );
}
