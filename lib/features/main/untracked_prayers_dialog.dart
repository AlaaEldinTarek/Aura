import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../core/constants/app_constants.dart';
import '../../core/models/prayer_time.dart';
import '../../core/utils/number_formatter.dart';
import '../../core/utils/prayer_time_rules.dart';
import '../../core/utils/time_formatter.dart';

/// Asks how each of today's still unrecorded [prayers] was performed.
///
/// A recorded prayer folds away and fills its part of the progress bar; the
/// dialog closes itself after the last one and then calls [onAllDone].
class UntrackedPrayersDialog extends StatefulWidget {
  const UntrackedPrayersDialog({
    super.key,
    required this.prayers,
    required this.onRecord,
    required this.onAllDone,
  });

  final List<PrayerTime> prayers;

  /// [status] is `on_time`, `late` or `missed`.
  final Future<void> Function(PrayerTime prayer, String status) onRecord;
  final VoidCallback onAllDone;

  @override
  State<UntrackedPrayersDialog> createState() => _UntrackedPrayersDialogState();
}

class _UntrackedPrayersDialogState extends State<UntrackedPrayersDialog> {
  final _done = <String>{};

  Future<void> _pick(PrayerTime prayer, String status) async {
    if (!_done.add(prayer.name)) return;
    setState(() {});
    await widget.onRecord(prayer, status);
    if (!mounted || _done.length != widget.prayers.length) return;
    Navigator.of(context).pop();
    widget.onAllDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Dialog(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppConstants.radiusXLarge),
        side: BorderSide(
            color: AppConstants.border(theme.brightness == Brightness.dark)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The title scrolls with the cards, so large text never overflows;
            // "Later" below stays in reach however many prayers are listed.
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'untracked_prayers_title'.tr(),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'untracked_prayers_subtitle'.tr(),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _Progress(done: _done.length, total: widget.prayers.length),
                    const SizedBox(height: 12),
                    for (final prayer in widget.prayers)
                      AnimatedSize(
                        key: ValueKey(prayer.name),
                        duration: MediaQuery.of(context).disableAnimations
                            ? Duration.zero
                            : const Duration(milliseconds: 260),
                        curve: Curves.easeInOutCubic,
                        alignment: Alignment.topCenter,
                        child: _done.contains(prayer.name)
                            ? const SizedBox(width: double.infinity)
                            : _PrayerAskCard(
                                prayer: prayer,
                                onPick: (status) => _pick(prayer, status),
                              ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurface,
                  minimumSize: const Size.fromHeight(48),
                ),
                child: Text('prayer_status_later_label'.tr()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final language = Localizations.localeOf(context).languageCode;
    String number(int n) =>
        NumberFormatter.withArabicNumeralsByLanguage('$n', language);

    return Semantics(
      label: '${number(done)} / ${number(total)}',
      child: Row(
        children: [
          for (var i = 0; i < total; i++)
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                height: 5,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: i < done
                      ? AppConstants.getPrimary(dark)
                      : AppConstants.border(dark),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PrayerAskCard extends StatelessWidget {
  const _PrayerAskCard({required this.prayer, required this.onPick});

  final PrayerTime prayer;
  final ValueChanged<String> onPick;

  static String? _icon(String name) => switch (name) {
        'Fajr' => 'assets/images/ic_prayer_fajr.png',
        'Dhuhr' || 'Zuhr' => 'assets/images/ic_prayer_dhuhr.png',
        'Asr' => 'assets/images/ic_prayer_asr.png',
        'Maghrib' => 'assets/images/ic_prayer_maghrib.png',
        'Isha' => 'assets/images/ic_prayer_isha.png',
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final language = Localizations.localeOf(context).languageCode;
    final isArabic = language == 'ar';
    final gold = AppConstants.getPrimary(dark);
    final line = AppConstants.border(dark);

    var time = TimeFormatter.formatTime12h(prayer.time);
    if (isArabic) {
      time = NumberFormatter.withArabicNumeralsByLanguage(
          time.replaceAll('AM', 'ص').replaceAll('PM', 'م'), 'ar');
    }
    final icon = _icon(prayer.name);
    final divider = VerticalDivider(width: 1, thickness: 1, color: line);

    // Same card as the home screen's.
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppConstants.card(dark),
        borderRadius: BorderRadius.circular(AppConstants.radiusLarge),
        border: Border.all(color: line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: gold.withValues(alpha: 0.14),
                  borderRadius:
                      BorderRadius.circular(AppConstants.radiusMedium),
                ),
                child: icon == null
                    ? Icon(Icons.mosque_outlined, color: gold)
                    : Image.asset(icon, cacheWidth: 120),
              ),
              const SizedBox(width: 12),
              // The time sits at the far edge, and drops below the name when
              // large text leaves no room beside it.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      getPrayerDisplayName(prayer.name, isArabic: isArabic),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      time,
                      style: theme.textTheme.titleSmall?.copyWith(
                        // The light theme's gold is too pale for small text.
                        color: dark ? gold : const Color(0xFF855F0F),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // One neutral bar; only the small icons carry the status colours.
          Material(
            color: scheme.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppConstants.radiusMedium),
              side: BorderSide(color: line),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Choice(
                    label: 'untracked_status_on_time'.tr(),
                    icon: Icons.check_circle,
                    color: Colors.green,
                    onTap: () => onPick('on_time'),
                  ),
                  divider,
                  _Choice(
                    label: 'untracked_status_late'.tr(),
                    icon: Icons.schedule,
                    color: Colors.orange,
                    onTap: () => onPick('late'),
                  ),
                  divider,
                  _Choice(
                    label: 'untracked_status_missed'.tr(),
                    icon: Icons.cancel,
                    color: Colors.red,
                    onTap: () => onPick('missed'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One answer in a prayer's bar.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(color: theme.colorScheme.onSurface),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
