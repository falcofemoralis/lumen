import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n.dart';
import '../core/messages.dart';
import '../downloads/downloads.dart';
import 'tv_dialog.dart';

/// Puts the downloads from before a reinstall back on the list, asking for the permission it
/// takes to see them. Without it those the app may see are looked for.
Future<void> findLostDownloads(BuildContext context, WidgetRef ref) async {
  // Read now: the page may be left meanwhile.
  final DownloadsNotifier downloads = ref.read(downloadsProvider.notifier);
  if (!await canReadAllFiles() && context.mounted) {
    final bool allowed = await showTvConfirm(
      context,
      title: t('Find downloads'),
      message: t(
        'Android hides files downloaded before the app was reinstalled. '
        'To find them, allow Lumen access to all files on the next screen.',
      ),
      confirmLabel: t('Allow'),
    );
    if (allowed) await canReadAllFiles(ask: true);
  }
  final int found = await downloads.find();
  Messages.show(
    found > 0
        ? t('Files found: {{count}}', {'count': found})
        : t('No other downloads were found'),
  );
}
