import 'package:flutter/material.dart';

/// Tema único do app (claro e escuro). Toda tela herda daqui: cartões,
/// botões, campos e barras — em vez de cada página ajustar cor e borda por
/// conta própria. Cor-base azul-petróleo: sóbria, "acadêmica", e com bom
/// contraste nos dois modos.
abstract class AppTheme {
  static const _semente = Color(0xFF1F5F8B);
  static const raioCartao = 16.0;
  static const raioControle = 12.0;

  static ThemeData claro() => _construir(Brightness.light);
  static ThemeData escuro() => _construir(Brightness.dark);

  static ThemeData _construir(Brightness brilho) {
    final cores = ColorScheme.fromSeed(seedColor: _semente, brightness: brilho);
    final base = ThemeData(useMaterial3: true, colorScheme: cores, brightness: brilho);
    final texto = base.textTheme;

    return base.copyWith(
      scaffoldBackgroundColor: cores.surfaceContainerLowest,
      textTheme: texto.copyWith(
        headlineSmall: texto.headlineSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
        titleLarge: texto.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.1),
        titleMedium: texto.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        bodySmall: texto.bodySmall?.copyWith(color: cores.onSurfaceVariant),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: cores.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: texto.titleLarge?.copyWith(
          color: cores.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cores.surface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(raioCartao),
          side: BorderSide(color: cores.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(color: cores.outlineVariant, space: 1, thickness: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(raioControle)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(raioControle)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(raioControle)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 1,
        highlightElevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(raioCartao)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cores.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(raioControle),
          borderSide: BorderSide(color: cores.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(raioControle),
          borderSide: BorderSide(color: cores.outlineVariant),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        side: BorderSide(color: cores.outlineVariant),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cores.surfaceContainerLow,
        indicatorColor: cores.secondaryContainer,
        labelType: NavigationRailLabelType.all,
        selectedLabelTextStyle: texto.labelMedium?.copyWith(
          color: cores.onSurface,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: texto.labelMedium?.copyWith(color: cores.onSurfaceVariant),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cores.surfaceContainerLow,
        indicatorColor: cores.secondaryContainer,
        height: 68,
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}

/// Limita a largura do conteúdo em telas largas e centraliza — texto em
/// linhas de 2000px é difícil de ler e deixa os cartões "soltos".
class ConteudoLimitado extends StatelessWidget {
  final Widget child;
  final double larguraMaxima;

  const ConteudoLimitado({super.key, required this.child, this.larguraMaxima = 1200});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: larguraMaxima),
        child: child,
      ),
    );
  }
}
