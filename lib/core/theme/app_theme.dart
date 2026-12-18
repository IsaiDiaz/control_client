import 'package:flutter/material.dart';

final _panel = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: const BorderSide(color: Color(0xFFD7DDE1)),
);

/// The two action reds, derived from the identity red #C43B42 (H14).
///
/// `colorScheme.error` stays the identity red for errors and negative states;
/// these two are only for buttons. Result colours live in [FeedbackColors].
abstract final class ActionColors {
  /// Cancelar / Cerrar: darker and calmer, the safe way out of a dialog.
  /// 7.3:1 on white, 6.6:1 on ivory.
  static const cancel = Color(0xFF903A3F);

  /// Destructive or irreversible actions (Reiniciar, Desasignar, Restablecer
  /// al CI, confirming Cerrar sesión, deletes): brighter and more saturated.
  /// 5.3:1 on white and with white text, 4.8:1 on ivory.
  static const destructive = Color(0xFFCF2530);
  static const onDestructive = Colors.white;
}

/// Result colours for bands and notices: success, not applied (error) and
/// unconfirmed (uncertain). Text is always [onContainer] on a container tint;
/// the accent colour only marks the edge and the icon. Yellow is never text.
abstract final class FeedbackColors {
  /// The guide's "Verde de estado", also used by LIBRE / HABILITADO.
  static const success = Color(0xFF16522F);
  static const successContainer = Color(0xFFD8F0DF);

  /// Identity red (`colorScheme.error`).
  static const error = Color(0xFFC43B42);
  static const errorContainer = Color(0xFFF8DBDE);

  /// Short bold red text on [errorContainer] (OCUPADO / INHABILITADO badges),
  /// darker than [error] so it keeps contrast on the tint.
  static const onErrorContainer = Color(0xFF8C1F29);

  /// Identity yellow, edge only.
  static const uncertain = Color(0xFFE6BD36);
  static const uncertainContainer = Color(0xFFFAF2D7);

  static const onContainer = _ink;
}

/// Shared button styles for the action reds. They only set colours, so the
/// theme's shapes and sizes still apply; disabled states use the defaults.
abstract final class ActionStyles {
  static final cancel = TextButton.styleFrom(
    foregroundColor: ActionColors.cancel,
  );
  static final destructiveText = TextButton.styleFrom(
    foregroundColor: ActionColors.destructive,
  );
  static final destructiveFilled = FilledButton.styleFrom(
    backgroundColor: ActionColors.destructive,
    foregroundColor: ActionColors.onDestructive,
  );
  static final destructiveOutlined =
      OutlinedButton.styleFrom(
        foregroundColor: ActionColors.destructive,
      ).copyWith(
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? _ink.withValues(alpha: .12)
                : ActionColors.destructive,
          ),
        ),
      );
}

const _ink = Color(0xFF202A32);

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
