import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/services/app_support_service.dart';
import '../../core/widgets/aura_alert.dart';
import '../../core/widgets/setting_tile.dart';

/// Profile → "Support Aura": share the Play link, open the store page.
/// Shown to signed-in users and guests (docs/designs/feature-share-rate.md).
class SupportAuraSection extends StatelessWidget {
  const SupportAuraSection({super.key, this.service});

  /// Replaced in tests.
  final AppSupportService? service;

  /// Android only: the other builds have no Play page.
  static bool get isAvailable =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Widget build(BuildContext context) {
    final support = service ?? AppSupportService.instance;
    return Column(
      children: [
        SettingsSectionHeader(
          icon: Icons.favorite_outline,
          title: 'support_section_title'.tr(),
        ),
        SettingsCard(children: [
          SettingTile(
            icon: Icons.share_outlined,
            iconColor: Colors.blue,
            title: 'support_share_title'.tr(),
            subtitle: 'support_share_subtitle'.tr(),
            onTap: () =>
                _show(context, support.shareApp('support_share_message'.tr())),
          ),
          SettingTile(
            icon: Icons.star_outline,
            iconColor: const Color(0xFFD4A017),
            title: 'support_rate_title'.tr(),
            subtitle: 'support_rate_subtitle'.tr(),
            onTap: () => _show(context, support.openStorePage()),
          ),
        ]),
      ],
    );
  }
}

/// Opens the privacy policy web page. On every platform, for guests too.
class PrivacyPolicyTile extends StatelessWidget {
  const PrivacyPolicyTile({super.key, this.service});

  /// Replaced in tests.
  final AppSupportService? service;

  @override
  Widget build(BuildContext context) {
    return SettingTile(
      icon: Icons.privacy_tip_outlined,
      title: 'privacy_policy_title'.tr(),
      onTap: () => _show(
          context, (service ?? AppSupportService.instance).openPrivacyPolicy()),
    );
  }
}

/// Tells the user when the share sheet or a page did not open.
Future<void> _show(BuildContext context, Future<bool> opening) async {
  final opened = await opening;
  if (opened || !context.mounted) return;
  await AuraAlert.show(
    context,
    message: 'support_error'.tr(),
    kind: AuraAlertKind.error,
  );
}
