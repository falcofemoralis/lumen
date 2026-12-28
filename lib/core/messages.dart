import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/tv_button.dart';
import 'app_reload.dart';
import 'i18n.dart';

/// Toasts and the blocking error screen, reachable from code without a BuildContext
/// (the API layer), like the RN app's NotificationStore.
abstract final class Messages {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey();

  static bool _errorScreenShown = false;

  /// Suppresses toasts and the error screen, for work done with the app off screen.
  static bool silent = false;

  static const MethodChannel _toast = MethodChannel('lumen/toast');

  /// A native Android toast; a new one replaces the one on screen. Short is 2 s, so
  /// anything longer asked for gets the long (3.5 s) one.
  static void show(String message, {Duration duration = const Duration(seconds: 2)}) {
    if (silent || _errorScreenShown) return;
    _toast
        .invokeMethod<void>('show', {'message': message, 'long': duration > const Duration(seconds: 2)})
        .catchError((Object _) {});
  }

  static void hide() => _toast.invokeMethod<void>('hide').catchError((Object _) {});

  static void error(Object error) {
    show(describeError(error), duration: const Duration(seconds: 4));
  }

  /// Full-screen error for a site that answers with its own error page (maintenance,
  /// blocked region...). Shown once, however many requests ran into it; Retry
  /// starts the app's screens over.
  static void errorScreen({String? code, String? title, String? info}) {
    if (silent || _errorScreenShown) return;
    _errorScreenShown = true;
    navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (context) => _ErrorScreen(code: code, title: title, info: info),
      ),
    );
  }
}

/// A user-facing message for an exception.
String describeError(Object error) {
  final String text = error is Exception || error is Error ? '$error' : error.toString();
  return text.replaceFirst(RegExp(r'^(Exception|Error): '), '');
}

/// RN ErrorScreen.
class _ErrorScreen extends ConsumerWidget {
  const _ErrorScreen({this.code, this.title, this.info});

  final String? code;
  final String? title;
  final String? info;

  void _retry(BuildContext context, WidgetRef ref) {
    Messages._errorScreenShown = false;
    // Anything opened over the shell (the player, a dialog) came from the old screens too.
    Navigator.of(context).popUntil((route) => route.isFirst);
    ref.read(appReloadProvider.notifier).reload();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopScope(
      canPop: false,
      // There is nothing to go back to: Back leaves the app.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) SystemNavigator.pop();
      },
      child: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (code != null)
                Text(code!, style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Text(title ?? t('Something went wrong'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22)),
              if (info != null) ...[
                const SizedBox(height: 8),
                Text(info!, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: AppColors.textSecondary)),
              ],
              const SizedBox(height: 24),
              TvButton(label: t('Retry'), autofocus: true, onPressed: () => _retry(context, ref)),
            ],
          ),
        ),
      ),
    );
  }
}
