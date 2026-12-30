import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers/azkar_provider.dart';
import '../../core/providers/daily_prayer_status_provider.dart';
import '../../core/providers/quran_provider.dart';
import '../../core/providers/wird_provider.dart';
import '../../core/services/account_deletion.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/prayer_tracking_service.dart';
import '../../core/widgets/aura_alert.dart';

/// Profile → "Delete account". After a completed deletion it goes to Login.
Future<void> showDeleteAccount(BuildContext context) async {
  final auth = AuthService.instance;
  final uid = auth.userId;
  if (uid == null) return;

  // The Profile content disappears when the login is deleted, so nothing below
  // may depend on [context].
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = Navigator.of(context, rootNavigator: true);
  final host = AuraAlert.hostOf(context);

  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => DeleteAccountDialog(
      useGoogle: auth.usesGoogle,
      confirmIdentity: (password) => password == null
          ? auth.confirmWithGoogle()
          : auth.confirmWithPassword(password),
      deleteAccount: () => AccountDeletion().run(uid),
    ),
  );
  if (deleted != true) return;

  // These keep the deleted data in memory and could save it again.
  PrayerTrackingService.instance.clearCache();
  container
    ..invalidate(wirdStateProvider)
    ..invalidate(azkarProvider)
    ..invalidate(quranBookmarksProvider)
    ..invalidate(quranReadingProgressProvider)
    ..invalidate(dailyPrayerStatusProvider);

  AuraAlert.clear();
  navigator.pushNamedAndRemoveUntil('/login', (_) => false);
  await AuraAlert.showOn(
    host,
    kind: AuraAlertKind.success,
    message: 'delete_account_done'.tr(),
  );
}

/// Explains, confirms the identity, then deletes. Pops true when it is done.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({
    super.key,
    required this.useGoogle,
    required this.confirmIdentity,
    required this.deleteAccount,
  });

  final bool useGoogle;

  /// Gets the password, or null for Google. Throws [IdentityException].
  final Future<void> Function(String? password) confirmIdentity;
  final Future<void> Function() deleteAccount;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

enum _Step { ready, confirming, deleting }

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _password = TextEditingController();
  _Step _step = _Step.ready;
  String? _errorKey;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_step != _Step.ready) return;
    if (!widget.useGoogle && _password.text.isEmpty) return;
    setState(() {
      _step = _Step.confirming;
      _errorKey = null;
    });
    try {
      await widget.confirmIdentity(widget.useGoogle ? null : _password.text);
    } on IdentityException catch (e) {
      _fail(switch (e.reason) {
        IdentityFailure.cancelled => null,
        IdentityFailure.wrongPassword => 'delete_account_wrong_password',
        IdentityFailure.wrongAccount => 'delete_account_wrong_user',
        IdentityFailure.other => 'delete_account_confirm_failed',
      });
      return;
    }
    // Cancelled while the Google window was open: nothing may be deleted.
    if (!mounted) return;

    setState(() => _step = _Step.deleting);
    try {
      await widget.deleteAccount();
    } catch (e) {
      debugPrint('❌ [DELETE_ACCOUNT] failed: $e');
      _fail('delete_account_failed');
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  void _fail(String? errorKey) {
    if (!mounted) return;
    setState(() {
      _step = _Step.ready;
      _errorKey = errorKey;
    });
  }

  @override
  Widget build(BuildContext context) {
    final deleting = _step == _Step.deleting;
    return PopScope(
      canPop: !deleting,
      child: AlertDialog(
        scrollable: true,
        title: Text('delete_account_title'.tr()),
        content: deleting
            ? Row(
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(width: AppConstants.paddingMedium),
                  Expanded(child: Text('delete_account_progress'.tr())),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('delete_account_body'.tr()),
                  if (!widget.useGoogle) ...[
                    const SizedBox(height: AppConstants.paddingMedium),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      enabled: _step == _Step.ready,
                      decoration: InputDecoration(
                        labelText: 'delete_account_password'.tr(),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                  if (_errorKey != null) ...[
                    const SizedBox(height: AppConstants.paddingMedium),
                    Text(
                      _errorKey!.tr(),
                      style: const TextStyle(color: AppConstants.error),
                    ),
                  ],
                ],
              ),
        actions: deleting
            ? null
            : [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text('cancel'.tr()),
                ),
                TextButton(
                  onPressed: _step == _Step.ready ? _submit : null,
                  style: TextButton.styleFrom(
                    foregroundColor: AppConstants.error,
                  ),
                  child: Text(
                    (widget.useGoogle
                            ? 'delete_account_google'
                            : 'delete_account_confirm')
                        .tr(),
                  ),
                ),
              ],
      ),
    );
  }
}
