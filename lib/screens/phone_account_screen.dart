import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../app/phone_shell.dart' show CountBadge;
import '../app/routes.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/links.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../core/notifications.dart';
import '../core/session.dart';
import '../theme.dart';
import '../widgets/account_pattern_touch.dart';
import '../widgets/login_form.dart';
import '../widgets/phone_header.dart';
import '../widgets/press_ripple.dart';
import 'account_screen.dart';
import 'notifications_screen.dart';
import 'settings_screen.dart';

/// The account tab on a phone (RN AccountScreen): the profile with the pages that have no
/// tab of their own, and the settings in the corner.
class PhoneAccountScreen extends ConsumerWidget {
  const PhoneAccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool local = ref.watch(configProvider.select((c) => c.isLocalLibrary));
    final bool signedIn = !local && ref.watch(sessionProvider);
    ref.listen(reconnectProvider, (_, _) {
      if (ref.read(profileProvider).hasError) ref.invalidate(profileProvider);
    });
    final AsyncValue<Profile?>? account = signedIn ? ref.watch(profileProvider) : null;
    final Profile? profile = account?.value;
    final int premiumDays = profile?.premiumDays ?? 0;
    final RezkaApi api = ref.read(apiProvider);

    final Widget downloads = _Action(
      label: t('Downloads'),
      icon: LucideIcons.download,
      onTap: () => openDownloads(context),
    );
    final Widget notifications = _Action(
      label: t('Notifications'),
      icon: LucideIcons.bell,
      badge: ref.watch(notificationsProvider),
      onTap: () => Navigator.of(context)
          .push(tvRoute<void>(const NotificationsScreen(), safeArea: false)),
    );

    final List<Widget> content;
    if (local) {
      content = [notifications, downloads];
    } else if (!signedIn) {
      content = [const LoginForm(), const SizedBox(height: 8), downloads];
    } else {
      content = [
        if (profile != null)
          _ProfileHeader(profile: profile)
        else if (account?.hasError ?? false)
          Text(
            describeError(account!.error!),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          )
        else
          Center(
            child: SizedBox.square(
              dimension: 32,
              child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
            ),
          ),
        const SizedBox(height: 8),
        if (premiumDays > 0) ...[
          PremiumBadge(days: premiumDays, widthFactor: 1),
          const SizedBox(height: 4),
        ],
        if (account?.hasError ?? false)
          _Action(
            label: t('Retry'),
            icon: LucideIcons.refreshCw,
            onTap: () => ref.invalidate(profileProvider),
          ),
        if (profile != null)
          _Action(
            label: premiumDays > 0 ? t('Renew subscription') : t('Get subscription'),
            icon: LucideIcons.star,
            color: premiumColor,
            onTap: () => openLinkInBrowser(api.paymentsLink),
          ),
        notifications,
        downloads,
        _Action(
          label: t('Comments'),
          icon: LucideIcons.messageSquareText,
          onTap: () => openMyComments(context),
        ),
        if (profile != null)
          _Action(
            label: t('View Profile'),
            icon: LucideIcons.star,
            onTap: () => openLinkInBrowser(api.profileLink(profile)),
          ),
        const SizedBox(height: 4),
        _Action(
          label: t('Log out'),
          icon: LucideIcons.logOut,
          onTap: () => confirmLogout(context, ref),
        ),
      ];
    }

    return Scaffold(
      body: PatternTouchArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 56, 16, 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: content,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: 4,
              child: PhoneRoundButton(
                icon: LucideIcons.settings,
                label: t('Settings'),
                size: 42,
                color: const Color(0x00000000),
                onTap: () => Navigator.of(context).push(tvRoute<void>(const SettingsScreen())),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          ProfileAvatar(profile: profile, size: 64),
          const SizedBox(height: 8),
          Text(t('You'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text(profile.name, style: const TextStyle(fontSize: 14)),
        ],
      );
}

/// A button as wide as the page (RN AccountActionButton).
class _Action extends StatelessWidget {
  const _Action({
    required this.label,
    required this.icon,
    required this.onTap,
    this.color,
    this.badge = 0,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;

  /// Shown on the icon.
  final int badge;

  @override
  Widget build(BuildContext context) {
    final Color foreground = color == null ? AppColors.text : AppColors.textOnContrast;
    return PressRipple(
      onTap: onTap,
      color: color ?? AppColors.backgroundLight,
      borderRadius: const BorderRadius.all(Radius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          spacing: 8,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 20, color: foreground),
                if (badge > 0) Positioned(left: 9, top: -7, child: CountBadge(count: badge)),
              ],
            ),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
