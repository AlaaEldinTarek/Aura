import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../constants/app_constants.dart';

/// Opens the share sheet and the Play Store page for the Profile screen
/// (docs/designs/feature-share-rate.md), and the privacy policy
/// (docs/designs/feature-account-deletion.md). Every call returns false on
/// failure.
class AppSupportService {
  AppSupportService({
    Future<void> Function(String text)? share,
    InAppReview? review,
    Future<bool> Function(Uri url)? openUrl,
  })  : _share = share ?? Share.share,
        _review = review ?? InAppReview.instance,
        _openUrl = openUrl ??
            ((url) => launchUrl(url, mode: LaunchMode.externalApplication));

  static final AppSupportService instance = AppSupportService();

  final Future<void> Function(String text) _share;
  final InAppReview _review;
  final Future<bool> Function(Uri url) _openUrl;

  /// [message] with the Play link on its own line.
  static String textWithLink(String message) =>
      '$message\n${AppConstants.playStoreUrl}';

  Future<bool> shareApp(String message) =>
      _run('shareApp', () => _share(textWithLink(message)));

  /// Opens the store page. Not `requestReview`: Google limits how often that
  /// prompt appears, so a button could do nothing.
  Future<bool> openStorePage() =>
      _run('openStorePage', _review.openStoreListing);

  Future<bool> openPrivacyPolicy() => _run('openPrivacyPolicy', () async {
        if (!await _openUrl(Uri.parse(AppConstants.privacyPolicyUrl))) {
          throw StateError('No app can open the link');
        }
      });

  Future<bool> _run(String name, Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (e) {
      debugPrint('AppSupportService: $name failed — $e');
      return false;
    }
  }
}
