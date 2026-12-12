import 'package:flutter/material.dart';

final _panel = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: const BorderSide(color: Color(0xFFD7DDE1)),
);

final appTheme = ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF24569A),
    primary: const Color(0xFF24569A),
    primaryContainer: const Color(0xFFE6EFFB),
    secondary: const Color(0xFFE6BD36),
    error: const Color(0xFFC43B42),
    surface: Colors.white,
    onSurface: const Color(0xFF202A32),
  ),
  scaffoldBackgroundColor: const Color(0xFFF5F3ED),
  fontFamily: 'Roboto',
  textTheme: const TextTheme(
    headlineLarge: TextStyle(fontWeight: FontWeight.bold),
    headlineMedium: TextStyle(fontWeight: FontWeight.bold),
    headlineSmall: TextStyle(fontWeight: FontWeight.bold),
    titleLarge: TextStyle(fontWeight: FontWeight.bold),
    titleMedium: TextStyle(fontWeight: FontWeight.bold),
    titleSmall: TextStyle(fontWeight: FontWeight.bold),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xFF24569A),
    foregroundColor: Colors.white,
    scrolledUnderElevation: 0,
  ),
  drawerTheme: const DrawerThemeData(backgroundColor: Colors.white),
  dividerTheme: const DividerThemeData(color: Color(0xFFD7DDE1)),
  dialogTheme: DialogThemeData(
    backgroundColor: Colors.white,
    elevation: 0,
    shape: _panel,
  ),
  cardTheme: CardThemeData(
    color: Colors.white,
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: _panel,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    errorMaxLines: 4,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(64, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(64, 48),
      foregroundColor: const Color(0xFF202A32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  ),
);
