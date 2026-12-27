import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers/guest_migration_provider.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/number_formatter.dart';
import '../../core/widgets/aura_button.dart';
import '../../core/widgets/aura_alert.dart';
import '../main/guest_sync_prompt.dart';

/// Profile → "Sync tasks": shown while the signed-in account can still sync
/// guest tasks or has accepted ones waiting to upload.
class GuestSyncCard extends ConsumerWidget {
  const GuestSyncCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final migration = ref.watch(guestMigrationProvider);
    if (!migration.isPending) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final language = Localizations.localeOf(context).languageCode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppConstants.paddingMedium,
        0,
        AppConstants.paddingMedium,
        AppConstants.paddingMedium,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppConstants.paddingMedium),
        decoration: BoxDecoration(
          color: AppConstants.getPrimary(isDark).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppConstants.radiusLarge),
          border: Border.all(
            color: AppConstants.getPrimary(isDark).withValues(alpha: 0.3),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_upload_outlined,
                    color: AppConstants.getPrimary(isDark), size: 20),
                const SizedBox(width: 8),
                Text(
                  'guest_sync_profile_title'.tr(),
                  style: AppTypography.label.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppConstants.getPrimary(isDark),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final (key, count) in [
              ('guest_sync_profile_subtitle', migration.unassignedIds.length),
              ('guest_sync_profile_pending', migration.pendingCount),
            ])
              if (count > 0)
                Text(
                  key
                      .tr()
                      .replaceAll(
                          '%d',
                          NumberFormatter.withArabicNumeralsByLanguage(
                              '$count', language))
                      .replaceAll('%s', migration.account!.label),
                  style: AppTypography.bodyS.copyWith(
                    color: AppConstants.textSecondary(isDark),
                  ),
                ),
            const SizedBox(height: 12),
            AuraButton(
              label: 'guest_sync_profile_btn'.tr(),
              onPressed: () {
                final offer = migration.offer;
                if (offer == null) return;
                final notifier = ref.read(guestMigrationProvider.notifier);
                // The card may be gone by the time the upload finishes.
                syncGuestTasks(
                  AuraAlert.hostOf(context),
                  offer: offer,
                  accept: notifier.accept,
                  isCurrent: () => notifier.isLive(offer.account.uid),
                );
              },
              expanded: true,
              verticalPadding: 10,
            ),
          ],
        ),
      ),
    );
  }
}
