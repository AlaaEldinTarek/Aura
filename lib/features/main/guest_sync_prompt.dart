import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import '../../core/providers/guest_migration_provider.dart';
import '../../core/utils/number_formatter.dart';

/// Reports the outcome of a sync; success only when [done] is true.
void showGuestSyncResult(ScaffoldMessengerState messenger, bool done) {
  messenger.showSnackBar(SnackBar(
    content: Text(done
        ? 'guest_sync_success'.tr()
        : 'guest_sync_pending'
            .tr()
            .replaceAll('%s', 'guest_sync_profile_btn'.tr())),
  ));
}

/// The once-per-sign-in question about guest tasks. Nothing is uploaded unless
/// "Sync now" is chosen; anything else shows where to find the action later.
Future<void> showGuestSyncPrompt(
  BuildContext context, {
  required GuestSyncOffer offer,
  required Future<bool?> Function(GuestSyncOffer) accept,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final count = NumberFormatter.withArabicNumeralsByLanguage(
      '${offer.taskIds.length}', Localizations.localeOf(context).languageCode);
  final syncNow = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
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
          child: Text('guest_sync_later'.tr()),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text('guest_sync_now'.tr()),
        ),
      ],
    ),
  );
  if (!messenger.mounted) return;
  if (syncNow != true) {
    messenger.showSnackBar(SnackBar(
      content: Text('guest_sync_profile_note'
          .tr()
          .replaceAll('%s', 'guest_sync_profile_btn'.tr())),
    ));
    return;
  }
  final done = await accept(offer);
  if (done != null && messenger.mounted) showGuestSyncResult(messenger, done);
}
