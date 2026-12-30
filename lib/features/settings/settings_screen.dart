import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers/preferences_provider.dart';
import '../../core/providers/prayer_times_provider.dart';
import '../../core/services/app_support_service.dart';
import '../../core/services/shared_preferences_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/prayer_alarm_service.dart';
import '../../core/services/platform_channel_service.dart';
import '../../core/services/windows_startup_service.dart';
import '../../core/utils/number_formatter.dart';
import '../../core/widgets/auto_launch_dialog.dart';
import '../../core/widgets/aura_alert.dart';
import '../../core/widgets/permission_dialog.dart';
import '../../core/widgets/setting_tile.dart';
import '../../core/utils/app_language.dart';
import '../../core/utils/pre_prayer_reminder.dart';
import '../../core/utils/pre_prayer_reminder_labels.dart';
import 'asr_madhab_dialog.dart';
import '../../core/models/prayer_settings.dart';
import 'calculation_method_dialog.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _silentMode = true;
  int _silentDuration = 20;
  bool _trackingEnabled = true;
  String _dailySummaryTime = '21:00';
  String _calculationMethod = 'MuslimWorldLeague';
  String _asrMadhab = 'Shafi';
  bool _windowsStartup = true;
  bool _autoLaunchAvailable = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = SharedPreferencesService.instance;
    final silent = await prefs.isSilentModeEnabled();
    final duration = await prefs.getSilentModeDuration();
    final tracking = await prefs.isPrayerTrackingEnabled();
    final summaryTime = await prefs.getDailySummaryTime();
    final sp = await SharedPreferences.getInstance();
    final method = sp.getString(AppConstants.keyCalculationMethod) ?? 'MuslimWorldLeague';
    final madhab = sp.getString(AppConstants.keyAsrMadhab) ?? 'Shafi';
    final windowsStartup =
        sp.getBool(WindowsStartupService.prefKey) ?? true;
    final autoLaunch = await PlatformChannelService.isEmuiDevice();
    if (mounted) {
      setState(() {
        _silentMode = silent;
        _silentDuration = duration;
        _trackingEnabled = tracking;
        _dailySummaryTime = summaryTime;
        _calculationMethod = method;
        _asrMadhab = madhab;
        _windowsStartup = windowsStartup;
        _autoLaunchAvailable = autoLaunch;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    final notifEnabled = ref.watch(taskNotificationsEnabledProvider).valueOrNull ?? true;
    final reminderMins = ref.watch(taskReminderMinutesProvider).valueOrNull ?? 30;
    final jumuahEnabled = ref.watch(jumuahReminderEnabledProvider);
    final reminderOn = ref.watch(reminderMasterProvider);
    final reminderLead = ref.watch(reminderMinutesProvider);
    final themeStr = ref.watch(themeModeProvider).value ?? 'system';
    final language = ref.watch(languageProvider).value ?? 'en';

    return Scaffold(
      appBar: AppBar(
        title: Text('settings_title'.tr()),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                  // ── Prayer ──────────────────────────────────────────────
                  SettingsSectionHeader(
                    icon: Icons.mosque_outlined,
                    title: 'settings_section_prayer'.tr(),
                  ),
                  SettingsCard(children: [
                    // F57: one tile and one dialog per setting; Done saves.
                    SettingTile(
                      icon: Icons.calculate_outlined,
                      title: 'prayer_calc_method_title'.tr(),
                      subtitle: CalculationMethod.fromValue(_calculationMethod)
                          .getLocalizedName(isArabic),
                      onTap: () async {
                        final v = await CalculationMethodDialog.show(context,
                            currentMethod: _calculationMethod);
                        // Done without a change, close or back: nothing to save.
                        if (!mounted || v == null || v == _calculationMethod) {
                          return;
                        }
                        setState(() => _calculationMethod = v);
                        final sp = await SharedPreferences.getInstance();
                        await sp.setString(AppConstants.keyCalculationMethod, v);
                        await _recalculatePrayerTimes();
                      },
                    ),
                    SettingTile(
                      icon: Icons.mosque_outlined,
                      title: 'prayer_asr_madhab_title'.tr(),
                      subtitle: AsrMadhab.fromValue(_asrMadhab)
                          .getLocalizedName(isArabic),
                      onTap: () async {
                        final v = await AsrMadhabDialog.show(context,
                            currentMadhab: _asrMadhab);
                        if (!mounted || v == null || v == _asrMadhab) return;
                        setState(() => _asrMadhab = v);
                        final sp = await SharedPreferences.getInstance();
                        await sp.setString(AppConstants.keyAsrMadhab, v);
                        await _recalculatePrayerTimes();
                      },
                    ),
                    SettingTileSwitch(
                      icon: Icons.volume_off_outlined,
                      iconColor: Colors.purple,
                      title: 'settings_silent_mode_title'.tr(),
                      subtitle: 'settings_silent_mode_subtitle'.tr(),
                      value: _silentMode,
                      onChanged: (v) async {
                        setState(() => _silentMode = v);
                        await SharedPreferencesService.instance.setSilentModeEnabled(v);
                      },
                    ),
                    if (_silentMode)
                      SettingTile(
                        icon: Icons.timer_outlined,
                        iconColor: Colors.purple,
                        title: 'settings_silent_duration_title'.tr(),
                        subtitle:
                            '${NumberFormatter.withArabicNumeralsByLanguage('$_silentDuration', isArabic ? 'ar' : 'en')} ${'settings_minutes_unit'.tr()}',
                        onTap: () => _showDurationPicker(context, isArabic, isDark),
                      ),
                    SettingTile(
                      icon: Icons.alarm_outlined,
                      title: 'settings_iqama_title'.tr(),
                      onTap: () => Navigator.of(context).pushNamed('/iqama_settings'),
                    ),
                    SettingTile(
                      icon: Icons.download_outlined,
                      title: 'settings_adhan_sounds_title'.tr(),
                      onTap: () => Navigator.of(context).pushNamed('/adhan_downloads'),
                    ),
                  ]),

                  // ── Tasks ───────────────────────────────────────────────
                  SettingsSectionHeader(
                    icon: Icons.task_alt_outlined,
                    title: 'settings_section_tasks'.tr(),
                  ),
                  SettingsCard(children: [
                    SettingTileSwitch(
                      icon: Icons.notifications_outlined,
                      iconColor: Colors.orange,
                      title: 'settings_task_reminders_title'.tr(),
                      subtitle: 'settings_task_reminders_subtitle'.tr(),
                      value: notifEnabled,
                      onChanged: (v) => ref.read(taskNotificationsEnabledProvider.notifier).setEnabled(v),
                    ),
                    if (notifEnabled)
                      SettingTile(
                        icon: Icons.schedule_outlined,
                        iconColor: Colors.orange,
                        title: 'settings_remind_before_title'.tr(),
                        subtitle:
                            '${NumberFormatter.withArabicNumeralsByLanguage('$reminderMins', isArabic ? 'ar' : 'en')} ${'settings_minutes_unit'.tr()}',
                        onTap: () => _showReminderMinsPicker(context, isArabic, isDark, reminderMins),
                      ),
                  ]),

                  // ── Appearance ──────────────────────────────────────────
                  SettingsSectionHeader(
                    icon: Icons.palette_outlined,
                    title: 'settings_section_appearance'.tr(),
                  ),
                  SettingsCard(children: [
                    SettingTile(
                      icon: Icons.language_outlined,
                      title: 'settings_language_title'.tr(),
                      subtitle: language == 'ar' ? 'العربية' : 'English',
                      onTap: () => _showLanguageDialog(context, isDark),
                    ),
                    SettingTile(
                      icon: Icons.dark_mode_outlined,
                      title: 'settings_theme_title'.tr(),
                      subtitle: _themeName(themeStr),
                      onTap: () => _showThemeDialog(context, isDark),
                    ),
                  ]),

                  // ── Notifications ───────────────────────────────────────
                  SettingsSectionHeader(
                    icon: Icons.notifications_outlined,
                    title: 'settings_section_notifications'.tr(),
                  ),
                  SettingsCard(children: [
                    SettingTile(
                      icon: Icons.mosque_outlined,
                      iconColor: const Color(0xFFD4A017),
                      title: 'settings_jumuah_title'.tr(),
                      subtitle: 'settings_jumuah_subtitle'.tr(),
                      showChevron: false,
                      trailing: Switch(
                        value: jumuahEnabled,
                        activeThumbColor: AppConstants.getPrimary(isDark),
                        onChanged: (v) async {
                          await ref.read(jumuahReminderEnabledProvider.notifier).setEnabled(v);
                          if (v) {
                            await NotificationService.instance.scheduleJumuahReminder();
                          } else {
                            await NotificationService.instance.cancelJumuahReminder();
                          }
                        },
                      ),
                    ),
                    Opacity(
                      opacity: reminderOn ? 1.0 : 0.45,
                      child: SettingTile(
                        icon: Icons.notifications_active_outlined,
                        iconColor: const Color(0xFFD4A017),
                        title: 'pre_prayer_reminder'.tr(),
                        subtitle:
                            reminderOptionLabel(reminderLead, isArabic: isArabic),
                        onTap: reminderOn
                            ? () => _showReminderLeadPicker(
                                context, isDark, reminderLead, isArabic)
                            : null,
                      ),
                    ),
                    SettingTileSwitch(
                      icon: Icons.track_changes_outlined,
                      iconColor: Colors.green,
                      title: 'settings_tracking_title'.tr(),
                      subtitle: 'settings_tracking_subtitle'.tr(),
                      value: _trackingEnabled,
                      onChanged: (v) async {
                        setState(() => _trackingEnabled = v);
                        await SharedPreferencesService.instance.setPrayerTrackingEnabled(v);
                      },
                    ),
                    if (_trackingEnabled)
                      SettingTile(
                        icon: Icons.summarize_outlined,
                        iconColor: Colors.green,
                        title: 'settings_summary_title'.tr(),
                        subtitle: isArabic
                            ? NumberFormatter.withArabicNumerals(_dailySummaryTime)
                            : _dailySummaryTime,
                        onTap: () => _showTimePicker(context, isArabic),
                      ),
                  ]),

                  // ── Background & Battery ────────────────────────────────
                  if (!kIsWeb && Platform.isAndroid) ...[
                    SettingsSectionHeader(
                      icon: Icons.battery_charging_full_outlined,
                      title: 'settings_section_battery'.tr(),
                    ),
                    SettingsCard(children: [
                      SettingTile(
                        icon: Icons.alarm_on_outlined,
                        iconColor: Colors.red,
                        title: 'settings_exact_alarms_title'.tr(),
                        subtitle: 'settings_exact_alarms_subtitle'.tr(),
                        onTap: () => PlatformChannelService.openExactAlarmSettings(),
                      ),
                      SettingTile(
                        icon: Icons.battery_alert_outlined,
                        iconColor: Colors.orange,
                        title: 'settings_battery_title'.tr(),
                        subtitle: 'settings_battery_subtitle'.tr(),
                        onTap: () => PlatformChannelService.openBatteryOptimizationSettings(),
                      ),
                      // Every permission and its state on one page.
                      SettingTile(
                        icon: Icons.verified_user_outlined,
                        iconColor: Colors.green,
                        title: 'settings_permissions_title'.tr(),
                        subtitle: 'settings_permissions_subtitle'.tr(),
                        onTap: () => showPermissionsStatusPage(context),
                      ),
                      // Huawei only: where the user lets Aura start after a restart.
                      if (_autoLaunchAvailable)
                        SettingTile(
                          icon: Icons.rocket_launch_outlined,
                          iconColor: Colors.deepPurple,
                          title: 'auto_launch_title'.tr(),
                          subtitle: 'auto_launch_subtitle'.tr(),
                          onTap: () => showAutoLaunchDialog(context),
                        ),
                    ]),
                  ],

                  // ── Desktop ─────────────────────────────────────────────
                  if (!kIsWeb && Platform.isWindows) ...[
                    SettingsSectionHeader(
                      icon: Icons.desktop_windows_outlined,
                      title: 'settings_section_desktop'.tr(),
                    ),
                    SettingsCard(children: [
                      SettingTileSwitch(
                        icon: Icons.power_settings_new_outlined,
                        iconColor: Colors.blue,
                        title: 'settings_startup_title'.tr(),
                        subtitle: 'settings_startup_subtitle'.tr(),
                        value: _windowsStartup,
                        onChanged: (v) async {
                          setState(() => _windowsStartup = v);
                          await WindowsStartupService.setEnabled(v);
                        },
                      ),
                    ]),
                  ],

                  // ── Support Aura ────────────────────────────────────────
                  if (!kIsWeb && Platform.isAndroid) ...[
                    SettingsSectionHeader(
                      icon: Icons.favorite_outline,
                      title: 'settings_section_support'.tr(),
                    ),
                    SettingsCard(children: [
                      SettingTile(
                        icon: Icons.share_outlined,
                        iconColor: Colors.blue,
                        title: 'settings_share_title'.tr(),
                        subtitle: 'settings_share_subtitle'.tr(),
                        onTap: () => _openSupport(AppSupportService.instance
                            .shareApp('settings_share_message'.tr())),
                      ),
                      SettingTile(
                        icon: Icons.star_outline,
                        iconColor: const Color(0xFFD4A017),
                        title: 'settings_rate_title'.tr(),
                        subtitle: 'settings_rate_subtitle'.tr(),
                        onTap: () => _openSupport(
                            AppSupportService.instance.openStorePage()),
                      ),
                    ]),
                  ],
                ],
              ),
            ),
    );
  }

  /// Tells the user when the share sheet or the store page did not open.
  Future<void> _openSupport(Future<bool> opening) async {
    final opened = await opening;
    if (opened || !mounted) return;
    await AuraAlert.show(
      context,
      message: 'settings_support_error'.tr(),
      kind: AuraAlertKind.error,
    );
  }

  /// Recalculate prayer times after method/madhab change so the change
  /// takes effect immediately (provider re-reads the saved prefs).
  Future<void> _recalculatePrayerTimes() async {
    try {
      await ref.read(prayerTimesProvider.notifier).loadPrayerTimes(DateTime.now());
    } catch (e) {
      debugPrint('Settings: prayer recalc failed — $e');
    }
  }

  String _themeName(String mode) {
    switch (mode) {
      case 'dark':   return 'settings_theme_dark'.tr();
      case 'light':  return 'settings_theme_light'.tr();
      default:       return 'settings_theme_system'.tr();
    }
  }

  void _showDurationPicker(BuildContext context, bool isArabic, bool isDark) {
    final options = [10, 15, 20, 30, 45, 60];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('settings_silent_duration_title'.tr()),
        content: RadioGroup<int>(
          groupValue: _silentDuration,
          onChanged: (v) async {
            if (v != null) {
              setState(() => _silentDuration = v);
              await SharedPreferencesService.instance.setSilentModeDuration(v);
              if (ctx.mounted) Navigator.pop(ctx);
            }
          },
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((mins) => RadioListTile<int>(
            value: mins,
            title: Text(
              '${NumberFormatter.withArabicNumeralsByLanguage('$mins', isArabic ? 'ar' : 'en')} ${'settings_minutes_unit'.tr()}',
            ),
            activeColor: AppConstants.getPrimary(isDark),
          )).toList(),
        ),
        ),
      ),
    );
  }

  void _showReminderLeadPicker(
      BuildContext context, bool isDark, int current, bool isArabic) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('pre_prayer_reminder'.tr()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: kReminderMinuteOptions
              .map((mins) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      mins == current
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: AppConstants.getPrimary(isDark),
                    ),
                    title: Text(reminderOptionLabel(mins, isArabic: isArabic)),
                    onTap: () async {
                      await ref
                          .read(reminderMinutesProvider.notifier)
                          .setMinutes(mins);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  ))
              .toList(),
        ),
      ),
    );
  }

  void _showReminderMinsPicker(BuildContext context, bool isArabic, bool isDark, int current) {
    final options = [5, 10, 15, 30, 45, 60];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('settings_remind_before_title'.tr()),
        content: RadioGroup<int>(
          groupValue: current,
          onChanged: (v) async {
            if (v != null) {
              await ref.read(taskReminderMinutesProvider.notifier).setMinutes(v);
              if (ctx.mounted) Navigator.pop(ctx);
            }
          },
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((mins) => RadioListTile<int>(
            value: mins,
            title: Text(
              '${NumberFormatter.withArabicNumeralsByLanguage('$mins', isArabic ? 'ar' : 'en')} ${'settings_minutes_unit'.tr()}',
            ),
            activeColor: AppConstants.getPrimary(isDark),
          )).toList(),
        ),
        ),
      ),
    );
  }

  /// Locale first, then the provider, using the screen context (stays mounted
  /// while the dialog closes) — F61.
  Future<void> _applyLanguage(BuildContext context, String code) =>
      applyAppLanguage(
        code,
        setLocale: context.setLocale,
        setLanguage: ref.read(languageProvider.notifier).setLanguage,
        isMounted: () => context.mounted,
      );

  void _showLanguageDialog(BuildContext context, bool isDark) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('settings_language_title'.tr()),
        content: RadioGroup<String>(
          groupValue: ref.read(languageProvider).value ?? 'en',
          onChanged: (v) async {
            if (v != null) {
              await _applyLanguage(context, v);
              if (ctx.mounted) Navigator.pop(ctx);
            }
          },
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile<String>(
              value: 'en',
              title: const Text('English'),
              activeColor: AppConstants.getPrimary(isDark),
            ),
            RadioListTile<String>(
              value: 'ar',
              title: const Text('العربية'),
              activeColor: AppConstants.getPrimary(isDark),
            ),
          ],
        ),
        ),
      ),
    );
  }

  void _showThemeDialog(BuildContext context, bool isDark) {
    final options = [
      ('system', 'settings_theme_system'.tr()),
      ('light',  'settings_theme_light'.tr()),
      ('dark',   'settings_theme_dark'.tr()),
    ];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('settings_theme_title'.tr()),
        content: RadioGroup<String>(
          groupValue: ref.read(themeModeProvider).value ?? 'system',
          onChanged: (v) async {
            if (v != null) {
              await ref.read(themeModeProvider.notifier).setThemeMode(v);
              if (ctx.mounted) Navigator.pop(ctx);
            }
          },
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((opt) => RadioListTile<String>(
            value: opt.$1,
            title: Text(opt.$2),
            activeColor: AppConstants.getPrimary(isDark),
          )).toList(),
        ),
        ),
      ),
    );
  }

  Future<void> _showTimePicker(BuildContext context, bool isArabic) async {
    final parts = _dailySummaryTime.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 21,
      minute: int.tryParse(parts[1]) ?? 0,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null && mounted) {
      final timeStr = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      setState(() => _dailySummaryTime = timeStr);
      await SharedPreferencesService.instance.setDailySummaryTime(timeStr);
      await PrayerAlarmService.instance.scheduleDailySummary(timeStr);
    }
  }
}
