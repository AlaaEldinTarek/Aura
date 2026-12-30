import 'package:flutter/material.dart';

class AppConstants {
  AppConstants._();

  // App version — keep desktopVersion in sync with msix_version in pubspec.yaml
  static const String desktopVersion = '1.0.3.114';

  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.aura.hala';

  /// Source: privacy_policy.html in the public repo AlaaEldinTarek/aura-adhans.
  /// Also entered in Play Console, so the address must not change.
  static const String privacyPolicyUrl =
      'https://alaaeldintarek.github.io/aura-adhans/privacy_policy.html';

  // Brand Colors
  static const Color primaryColor = Color(0xFFF5B301);
  static const Color primaryDark = Color(0xFFD4890A);
  static const Color primaryLight = Color(0xFFFFD37A);

  /// Theme-aware primary: #B5821B for light, #F5B301 for dark (matches native widgets)
  static Color getPrimary(bool isDark) => isDark ? primaryColor : const Color(0xFFB5821B);

  // ── Semantic theme-aware color tokens ────────────────────────────────────
  static Color card(bool isDark) => isDark ? darkCard : lightCard;
  static Color surface(bool isDark) => isDark ? darkSurface : lightSurface;
  static Color background(bool isDark) => isDark ? darkBackground : lightBackground;
  static Color textPrimary(bool isDark) => isDark ? Colors.white : Colors.black87;
  static Color textSecondary(bool isDark) => isDark ? darkTextSecondary : lightTextSecondary;
  static Color textMuted(bool isDark) => isDark ? Colors.grey.shade400 : Colors.grey.shade600;
  static Color textDisabled(bool isDark) => isDark ? Colors.white38 : Colors.black38;
  static Color border(bool isDark) => isDark ? darkBorder : lightBorder;
  static Color divider(bool isDark) => isDark ? Colors.white12 : Colors.black12;

  // Accent Colors
  static const Color accentCyan = Color(0xFFE8A849);
  static const Color accentPurple = Color(0xFF9D4EDD);
  static const Color accentOrange = Color(0xFFFF9F1C);

  // Neutral Colors - Light Mode (warm cream palette matching native widgets)
  static const Color lightBackground = Color(0xFFFFF8EB);
  static const Color lightSurface = Color(0xFFFFF8EB);
  static const Color lightCard = Color(0xFFFFF3D6);
  static const Color lightTextPrimary = Color(0xFF2A2418);
  static const Color lightTextSecondary = Color(0xFF7A6E5A);
  static const Color lightBorder = Color(0xFFE8D5A8);

  // Neutral Colors - Dark Mode
  static const Color darkBackground = Color(0xFF121212);
  static const Color darkSurface = Color(0xFF1E1E1E);
  static const Color darkCard = Color(0xFF2C2C2C);
  static const Color darkTextPrimary = Color(0xFFFFFFFF);
  static const Color darkTextSecondary = Color(0xFFB0B0B0);
  static const Color darkBorder = Color(0xFF3A3A3A);

  // Status Colors
  static const Color success = Color(0xFF4CAF50);
  static const Color warning = Color(0xFFFF9800);
  static const Color error = Color(0xFFF44336);
  static const Color info = Color(0xFF2196F3);

  // SharedPreferences Keys
  static const String keyThemeMode = 'theme_mode';
  static const String keyDynamicColor = 'dynamic_color';
  static const String keyLanguage = 'language';
  static const String keyFirstLaunch = 'first_launch';
  static const String keyRatingShown = 'rating_prompt_shown';
  static const String keyInstallDate = 'app_install_date';
  static const String keyIsGuest = 'is_guest';
  static const String keyCalculationMethod = 'calculation_method';
  static const String keyAsrMadhab = 'asr_madhab';
  static const String keyPrayerNotificationsEnabled = 'prayer_notifications_enabled';
  static const String keyBackgroundNotificationEnabled = 'background_notification_enabled';
  static const String keyAdhanEnabled = 'adhan_enabled';
  static const String keySilentModeEnabled = 'silent_mode_enabled';
  static const String keySilentModeDuration = 'silent_mode_duration';
  static const String keyNotificationReminderMinutes = 'notification_reminder_minutes';
  static const String keyVibrationEnabled = 'vibration_enabled';
  static const String keyVibrationSimplified = 'vibration_simplified';

  // Animation Durations
  static const Duration animationDurationShort = Duration(milliseconds: 200);
  static const Duration animationDurationMedium = Duration(milliseconds: 350);
  static const Duration animationDurationLong = Duration(milliseconds: 500);
  static const Duration splashDuration = Duration(milliseconds: 2500);

  // Border Radius
  static const double radiusSmall = 8.0;
  static const double radiusMedium = 12.0;
  static const double radiusLarge = 16.0;
  static const double radiusXLarge = 24.0;

  // Spacing
  static const double gap4 = 4.0;
  static const double paddingSmall = 8.0;
  static const double gap12 = 12.0;
  static const double paddingMedium = 16.0;
  static const double gap20 = 20.0;
  static const double paddingLarge = 24.0;
  static const double paddingXLarge = 32.0;

  // Font Sizes
  static const double fontSizeSmall = 12.0;
  static const double fontSizeMedium = 14.0;
  static const double fontSizeLarge = 16.0;
  static const double fontSizeXLarge = 20.0;
  static const double fontSizeXXLarge = 24.0;

  // Supported Languages
  static const List<String> supportedLanguages = ['en', 'ar'];

  // Minimum Password Length
  static const int minPasswordLength = 6;

  // Task tag display prefix
  static const String tagPrefix = '#';

  // Info tip banner keys
  static const String keyBannerHomeSeen = 'banner_home_seen';
  static const String keyBannerPrayerSeen = 'banner_prayer_seen';
  static const String keyBannerQuranSeen = 'banner_quran_seen';
  static const String keyBannerTasksSeen = 'banner_tasks_seen';
  static const String keyTutorialCompleted = 'tutorial_completed';
  static const String keyTutorialPrayerSeen = 'tutorial_prayer_seen';
  static const String keyTutorialQuranSeen = 'tutorial_quran_seen';
  static const String keyTutorialTasksSeen = 'tutorial_tasks_seen';
  static const String keyTutorialJuzSeen = 'tutorial_juz_seen';
  static const String keyTutorialBookmarksSeen = 'tutorial_bookmarks_seen';
  static const String keyTutorialWirdSeen = 'tutorial_wird_seen';
  static const String keyTutorialReaderSeen = 'tutorial_reader_seen';
}
