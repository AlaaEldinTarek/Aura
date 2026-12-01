import 'package:flutter/material.dart';
import '../../core/constants/app_constants.dart';
import '../../core/models/prayer_time.dart';
import '../../core/theme/app_typography.dart';

/// Body of the "untracked prayers" bottom sheet shown by MainWrapperScreen.
///
/// Rows are removed one by one as the user handles each prayer. [onRecord] is
/// awaited with the prayer's English name and one of `on_time`, `late`,
/// `missed`. When the last row is handled the sheet pops itself and calls
/// [onAllHandled].
class UntrackedPrayersSheet extends StatefulWidget {
  final List<PrayerTime> prayers;
  final Future<void> Function(String prayerName, String status) onRecord;
  final VoidCallback onAllHandled;

  const UntrackedPrayersSheet({
    super.key,
    required this.prayers,
    required this.onRecord,
    required this.onAllHandled,
  });

  @override
  State<UntrackedPrayersSheet> createState() => _UntrackedPrayersSheetState();
}

class _UntrackedPrayersSheetState extends State<UntrackedPrayersSheet> {
  // Mutable copy — rows are removed one-by-one as the user handles each prayer
  late final List<PrayerTime> remaining = List<PrayerTime>.from(widget.prayers);

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // The app draws edge-to-edge, so the sheet reaches behind the system
    // navigation bar; keep the content above it (A34-2).
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 32 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              isArabic ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[400],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isArabic ? 'صلوات لم تُسجَّل' : 'Untracked Prayers',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
              textAlign: isArabic ? TextAlign.right : TextAlign.left,
            ),
            Text(
              isArabic
                  ? 'كيف أدّيت هذه الصلوات؟'
                  : 'How did you perform these prayers?',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: isDark ? Colors.grey[400] : Colors.grey[600],
              ),
              textAlign: isArabic ? TextAlign.right : TextAlign.left,
            ),
            const SizedBox(height: 16),
            ...remaining.map((prayer) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Text(
                      isArabic ? prayer.nameAr : prayer.name,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    ...[
                      (
                        'on_time',
                        isArabic ? 'في وقتها' : 'On Time',
                        AppConstants.primaryColor
                      ),
                      ('late', isArabic ? 'متأخر' : 'Late', Colors.orange),
                      ('missed', isArabic ? 'فاتت' : 'Missed', Colors.red),
                    ].map((option) {
                      final (statusStr, label, color) = option;
                      return Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: TextButton(
                          onPressed: () async {
                            setState(() => remaining.remove(prayer));
                            await widget.onRecord(prayer.name, statusStr);
                            // Auto-close when all prayers are handled
                            if (remaining.isEmpty && context.mounted) {
                              Navigator.of(context).pop();
                              widget.onAllHandled();
                            }
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: color,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(label,
                              style: AppTypography.caption
                                  .copyWith(fontWeight: FontWeight.w600)),
                        ),
                      );
                    }),
                  ],
                ),
              );
            }),
            const SizedBox(height: 8),
            Align(
              alignment:
                  isArabic ? Alignment.centerLeft : Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  isArabic ? 'لاحقاً' : 'Later',
                  style: AppTypography.bodyM.copyWith(color: Colors.grey[600]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
