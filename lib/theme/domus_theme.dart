import 'package:flutter/material.dart';

/// Paleta e tema central do Domus, baseados no mockup "Casca Nativa".
/// Obsidian & Gold — tema escuro fixo.
abstract final class DomusColors {
  // Fundos
  static const background = Color(0xFF09090B); // #09090b
  static const surface = Color(0xFF18181B); // #18181b
  static const surfaceElevated = Color(0xFF1D1B20); // #1d1b20 (borda do frame)

  // Bordas
  static const border = Color(0xFF27272A); // #27272a
  static const borderStrong = Color(0xFF3F3F46); // #3f3f46

  // Brand
  static const amber = Color(0xFFF59E0B); // #f59e0b — ação principal
  static const amberDark = Color(0xFFD97706); // hover/pressed
  static const indigo = Color(0xFF6366F1); // #6366f1 — Cato / avatar

  // Texto
  static const textPrimary = Color(0xFFFFFFFF);
  static const textSecondary = Color(0xFFA1A1AA); // #a1a1aa
  static const textMuted = Color(0xFF71717A); // #71717a
  static const textVeryMuted = Color(0xFF52525B); // #52525b

  // Semânticas
  static const error = Color(0xFFF43F5E); // #f43f5e
  static const success = Color(0xFF10B981); // #10b981

  // Overlay
  static const amberSubtle = Color(0x24F59E0B); // 14% amber
  static const errorSubtle = Color(0x1FF43F5E); // 12% error
  static const successSubtle = Color(0x1A10B981); // 10% success
  static const indigoSubtle = Color(0x1A6366F1); // 10% indigo
}

ThemeData buildDomusTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: DomusColors.background,
    colorScheme: const ColorScheme.dark(
      primary: DomusColors.amber,
      onPrimary: DomusColors.background,
      surface: DomusColors.surface,
      onSurface: DomusColors.textPrimary,
      error: DomusColors.error,
    ),
    fontFamily: 'Outfit',
    useMaterial3: true,
    appBarTheme: const AppBarTheme(
      backgroundColor: DomusColors.surface,
      foregroundColor: DomusColors.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: DomusColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: DomusColors.amberSubtle,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: DomusColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: DomusColors.borderStrong),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: DomusColors.borderStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: DomusColors.amber, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: DomusColors.error),
      ),
      labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: DomusColors.textSecondary),
      hintStyle: const TextStyle(fontSize: 15, color: DomusColors.textMuted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: DomusColors.amber,
        foregroundColor: DomusColors.background,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFamily: 'Outfit'),
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: DomusColors.textPrimary,
        side: const BorderSide(color: DomusColors.border),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, fontFamily: 'Outfit'),
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return DomusColors.amber;
        return Colors.transparent;
      }),
      checkColor: WidgetStateProperty.all(DomusColors.background),
      side: const BorderSide(color: DomusColors.borderStrong),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
  );
}
