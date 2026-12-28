import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/i18n.dart';
import '../core/network.dart';
import '../tv/tv_focus_region.dart';
import 'login_form.dart';
import 'tv_button.dart';

/// Covers a page with "Network error" while there is no connection (RN Page). The page
/// stays built underneath, so it is where the user left it once the connection is back;
/// lists that failed meanwhile load again by themselves (see [reconnectProvider]).
class OfflineGate extends ConsumerStatefulWidget {
  const OfflineGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<OfflineGate> createState() => _OfflineGateState();
}

class _OfflineGateState extends ConsumerState<OfflineGate> {
  final FocusNode _gateNode = FocusNode(
    debugLabel: 'offline-gate',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final FocusNode _retryNode = FocusNode(debugLabel: 'offline:retry');

  /// What was focused in the page when the block came up.
  FocusNode? _before;
  bool _checking = false;

  /// Null before the first build.
  bool? _offline;

  @override
  void dispose() {
    _gateNode.dispose();
    _retryNode.dispose();
    super.dispose();
  }

  /// Focus follows the swap only if it was in this page (or nowhere yet), never out of
  /// the drawer or a dialog. Called from the build that makes the swap, so that what is
  /// done after the frame finds the new content in place.
  void _onOfflineChanged(bool offline) {
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    if (!_gateNode.hasFocus && primary is! FocusScopeNode?) return;
    if (offline) _before = primary is FocusScopeNode ? null : primary;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (offline) {
        _retryNode.requestFocus();
        return;
      }
      final FocusNode? before = _before;
      _before = null;
      if (before?.parent != null && before!.canRequestFocus) {
        before.requestFocus();
      } else {
        // Nothing to focus while the page loads: its content takes focus as it arrives.
        context.findAncestorStateOfType<TvFocusRegionState>()?.requestEntry();
      }
    });
  }

  Future<void> _retry() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      await ref.read(networkProvider.notifier).retry();
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool offline = ref.watch(offlineProvider);
    if (offline != (_offline ?? false)) _onOfflineChanged(offline);
    _offline = offline;
    return Focus(
      focusNode: _gateNode,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: offline,
            child: ExcludeFocus(excluding: offline, child: widget.child),
          ),
          if (offline)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InfoBlock(
                      icon: LucideIcons.globeX,
                      title: t('Network error'),
                      subtitle: t(
                        'Network request failed. Please check your internet connection and try again.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    // The check can take seconds; the button keeps its place and focus.
                    Opacity(
                      opacity: _checking ? 0.5 : 1,
                      child: TvButton(
                        label: t('Retry'),
                        icon: LucideIcons.refreshCw,
                        focusNode: _retryNode,
                        onPressed: _retry,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
