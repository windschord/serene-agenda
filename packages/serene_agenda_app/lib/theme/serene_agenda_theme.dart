import 'package:material_ui/material_ui.dart';

/// Things 3-inspired calm, crisp light & dark design tokens.
class SereneAgendaColors {
  // Signature smart-list icon colors
  static const inboxBlue = Color(0xFF2B7CE9);
  static const todayGold = Color(0xFFF2B705);
  static const upcomingRed = Color(0xFFE0484D);
  static const anytimeTeal = Color(0xFF2A9D8F);
  static const somedayTan = Color(0xFFC4A15A);
  static const logbookGreen = Color(0xFF34A853);
  static const repeatingIndigo = Color(0xFF5B63D3);
  static const trashGray = Color(0xFF8A919C);
  static const aiAccent = Color(0xFF6B5CE7);
  static const deadlineRed = Color(0xFFD93F46);

  // Light surfaces
  static const lightSidebar = Color(0xFFF3F4F6);
  static const lightCanvas = Color(0xFFFFFFFF);
  static const lightCard = Color(0xFFFFFFFF);
  static const lightCardExpanded = Color(0xFFFDFEFE);
  static const lightBorder = Color(0xFFE6E8EC);
  static const lightTextPrimary = Color(0xFF1F2329);
  static const lightTextSecondary = Color(0xFF6B7280);
  static const lightSelectedRow = Color(0xFFE5EEFA);

  // Dark surfaces
  static const darkSidebar = Color(0xFF1E2025);
  static const darkCanvas = Color(0xFF16181C);
  static const darkCard = Color(0xFF202329);
  static const darkCardExpanded = Color(0xFF252932);
  static const darkBorder = Color(0xFF2E333D);
  static const darkTextPrimary = Color(0xFFECEEF2);
  static const darkTextSecondary = Color(0xFF9AA3B2);
  static const darkSelectedRow = Color(0xFF26354A);
}

class SereneAgendaTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: SereneAgendaColors.inboxBlue,
      brightness: Brightness.light,
      surface: SereneAgendaColors.lightCanvas,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: SereneAgendaColors.lightCanvas,
      dividerColor: SereneAgendaColors.lightBorder,
      dialogTheme: const DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: SereneAgendaColors.lightTextPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: SereneAgendaColors.lightTextPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          height: 1.45,
          color: SereneAgendaColors.lightTextPrimary,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          color: SereneAgendaColors.lightTextSecondary,
        ),
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: SereneAgendaColors.inboxBlue,
      brightness: Brightness.dark,
      surface: SereneAgendaColors.darkCanvas,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: SereneAgendaColors.darkCanvas,
      dividerColor: SereneAgendaColors.darkBorder,
      dialogTheme: const DialogThemeData(
        backgroundColor: SereneAgendaColors.darkCardExpanded,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: SereneAgendaColors.darkTextPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: SereneAgendaColors.darkTextPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          height: 1.45,
          color: SereneAgendaColors.darkTextPrimary,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          color: SereneAgendaColors.darkTextSecondary,
        ),
      ),
    );
  }
}
