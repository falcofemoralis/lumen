import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../app/routes.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/links.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../core/session.dart';
import '../theme.dart';
import '../tv/tv_focusable.dart';
import '../widgets/account_pattern.dart';
import '../widgets/login_form.dart';
import '../widgets/poster_image.dart';
import '../widgets/tv_button.dart';
import '../widgets/tv_dialog.dart';
import 'downloads_screen.dart';
import 'my_comments_screen.dart';

const Color premiumColor = Color(0xFF5B359A);

/// The account page of the drawer's "You" item (RN AccountScreen on TV): avatar, name
/// and premium status on the left, the account's actions on the right.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(sessionProvider)) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            const LoginForm(),
            TvButton(
              label: t('Downloads'),
              icon: LucideIcons.download,
              autofocus: true,
              onPressed: () => openDownloads(context),
            ),
          ],
        ),
      );
    }

    ref.listen(reconnectProvider, (_, _) {
      if (ref.read(profileProvider).hasError) ref.invalidate(profileProvider);
    });
    final AsyncValue<Profile?> profile = ref.watch(profileProvider);
    return profile.when(
      data: (profile) => profile == null ? const SizedBox.shrink() : _Account(profile: profile),
      loading: () => Center(
        child: SizedBox.square(
          dimension: 32,
          child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
        ),
      ),
      error: (error, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(describeError(error), style: TextStyle(color: AppColors.textSecondary)),
            TvButton(
              label: t('Retry'),
              icon: LucideIcons.refreshCw,
              autofocus: true,
              onPressed: () => ref.invalidate(profileProvider),
            ),
            // They work without the connection that is probably missing.
            TvButton(
              label: t('Downloads'),
              icon: LucideIcons.download,
              onPressed: () => openDownloads(context),
            ),
            TvButton(label: t('Log out'), icon: LucideIcons.logOut, onPressed: () => confirmLogout(context, ref)),
          ],
        ),
      ),
    );
  }
}

void openDownloads(BuildContext context) => _openPage(context, const DownloadsScreen());

void openMyComments(BuildContext context) => _openPage(context, const MyCommentsScreen());

/// On a phone these pages go under the status bar themselves.
void _openPage(BuildContext context, Widget page) {
  final bool isTV = ProviderScope.containerOf(context, listen: false).read(isTvProvider);
  Navigator.of(context).push(tvRoute<void>(page, safeArea: isTV));
}

Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
  final bool confirmed = await showTvConfirm(
    context,
    title: t('Are you sure?'),
    message: t('Are you sure you want to log out?'),
    confirmLabel: t('Log out'),
  );
  if (confirmed) await ref.read(sessionProvider.notifier).logout();
}

class _Account extends ConsumerWidget {
  const _Account({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int premiumDays = profile.premiumDays ?? 0;
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 16,
            children: [
              ProfileAvatar(profile: profile),
              Column(
                children: [
                  Text(t('You'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                  Text(profile.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20)),
                ],
              ),
              if (premiumDays > 0) PremiumBadge(days: premiumDays),
            ],
          ),
        ),
        Expanded(
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.7,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  _ActionButton(
                    label: premiumDays > 0 ? t('Renew subscription') : t('Get subscription'),
                    icon: LucideIcons.star,
                    color: premiumColor,
                    onPressed: () => openLinkInBrowser(ref.read(apiProvider).paymentsLink),
                  ),
                  _ActionButton(
                    label: t('Downloads'),
                    icon: LucideIcons.download,
                    autofocus: true,
                    onPressed: () => openDownloads(context),
                  ),
                  _ActionButton(label: t('Comments'), icon: LucideIcons.messageSquareText, onPressed: () => openMyComments(context)),
                  _ActionButton(
                    label: t('View Profile'),
                    icon: LucideIcons.star,
                    onPressed: () => openLinkInBrowser(ref.read(apiProvider).profileLink(profile)),
                  ),
                  _ActionButton(
                    label: t('Log out'),
                    icon: LucideIcons.logOut,
                    onPressed: () => confirmLogout(context, ref),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The avatar of the user's own account, with the pattern around it if that is turned on.
class ProfileAvatar extends ConsumerWidget {
  const ProfileAvatar({super.key, required this.profile, this.size = 96});

  final Profile profile;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(configProvider.select((c) => c.flag('accountPattern')))) {
      return AccountAvatar(url: profile.avatar, size: size);
    }
    final bool isTV = ref.watch(isTvProvider);
    return LayoutBuilder(
      builder: (context, constraints) => Center(
        heightFactor: 1,
        child: AccountPattern(
          size: size,
          reach: constraints.maxWidth / 2,
          isPremium: (profile.premiumDays ?? 0) > 0,
          endless: !isTV,
          child: AccountAvatar(url: profile.avatar, size: size, hasBorder: false),
        ),
      ),
    );
  }
}

class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.url, this.size = 96, this.hasBorder = true});

  final String url;
  final double size;
  final bool hasBorder;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.backgroundLight,
        border: hasBorder ? Border.all(color: AppColors.text, width: 3) : null,
      ),
      child: ClipOval(
        child: url.isEmpty
            ? Image.asset('assets/images/no_avatar.png', fit: BoxFit.cover)
            : PosterImage(url: url, width: size, height: size, circle: true),
      ),
    );
  }
}

/// HDrezka Premium with the days left, on the site's purple gradient.
class PremiumBadge extends StatelessWidget {
  const PremiumBadge({super.key, required this.days, this.widthFactor = 0.7});

  final int days;
  final double widthFactor;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(24)),
          gradient: LinearGradient(
            begin: Alignment.bottomRight,
            end: Alignment.topLeft,
            colors: [Color(0xFFC383E1), premiumColor],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              right: 0,
              top: 4,
              child: Image.asset('assets/images/prem-content-logo.png', width: 80, height: 20),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                const Text(
                  'HDrezka Premium',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textOnContrast,
                  ),
                ),
                Text(
                  t('You have {{days}} days left.', {'days': '$days'}),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textOnContrast,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A full-width pill with an icon and a left-aligned label.
class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.color,
    this.autofocus = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? color;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onSelect: onPressed,
      builder: (context, focused) {
        final Color foreground = focused ? AppColors.textFocused : AppColors.text;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: focused ? AppColors.focused : color ?? AppColors.surfaceHigh,
            borderRadius: const BorderRadius.all(Radius.circular(99)),
          ),
          child: Row(
            spacing: 8,
            children: [
              Icon(icon, size: 20, color: foreground),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: foreground),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
