import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../core/providers/guest_migration_provider.dart';
import '../../core/utils/number_formatter.dart';
import '../../core/widgets/aura_alert.dart';

/// Uploads [offer] and reports the outcome; success only when confirmed.
/// Retry repeats the same batch for the same account, which the user already
/// chose. [isCurrent] drops the result once that account is no longer live.
Future<void> syncGuestTasks(
  OverlayState host, {
  required GuestSyncOffer offer,
  required Future<bool?> Function(GuestSyncOffer) accept,
  bool Function()? isCurrent,
}) async {
  final done = await accept(offer);
  if (done == null || !host.mounted) return;
  AuraAlert.showOn(
    host,
    kind: done ? AuraAlertKind.success : AuraAlertKind.error,
    message: done
        ? 'guest_sync_success'.tr()
        : 'guest_sync_pending'
            .tr()
            .replaceAll('%s', 'guest_sync_profile_btn'.tr()),
    actionLabel: done ? null : 'retry'.tr(),
    onAction: done
        ? null
        : () => syncGuestTasks(host,
            offer: offer, accept: accept, isCurrent: isCurrent),
    isValid: isCurrent,
    tag: 'guest-sync-result',
  );
}

/// The once-per-sign-in question about guest tasks. Nothing is uploaded unless
/// "Sync now" is chosen; anything else shows where to find the action later.
Future<void> showGuestSyncPrompt(
  BuildContext context, {
  required GuestSyncOffer offer,
  required Future<bool?> Function(GuestSyncOffer) accept,
  bool Function()? isCurrent,
}) async {
  final host = AuraAlert.hostOf(context);
  final count = NumberFormatter.withArabicNumeralsByLanguage(
      '${offer.taskIds.length}', Localizations.localeOf(context).languageCode);
  final syncNow = await AuraAlert.dialog<bool>(
    context,
    barrierDismissible: false,
    isValid: isCurrent,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        scrollable: true,
        title: Text('guest_sync_dialog_title'.tr()),
        content: Text(
          'guest_sync_dialog_body'
              .tr()
              .replaceAll('%d', count)
              .replaceAll('%s', offer.account.label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
            child: Text('guest_sync_later'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: AuraAlert.actionStyle(ctx),
            child: Text('guest_sync_now'.tr()),
          ),
        ],
      );
    },
  );
  // Dropped because the account changed: say nothing to the next one.
  if (!host.mounted || (isCurrent != null && !isCurrent())) return;
  if (syncNow != true) {
    AuraAlert.showOn(
      host,
      message: 'guest_sync_profile_note'
          .tr()
          .replaceAll('%s', 'guest_sync_profile_btn'.tr()),
      dismissLabel: 'got_it'.tr(),
      isValid: isCurrent,
    );
    return;
  }
  await syncGuestTasks(host,
      offer: offer, accept: accept, isCurrent: isCurrent);
}
