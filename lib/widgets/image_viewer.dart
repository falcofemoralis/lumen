import 'package:cached_network_image/cached_network_image.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app/routes.dart';
import 'phone_header.dart';

/// Shows an image over the whole screen, to be zoomed by pinching or a double tap (RN
/// ThemedImageModal).
void showImageViewer(BuildContext context, String url) {
  if (url.isEmpty) return;
  Navigator.of(context, rootNavigator: true)
      .push(tvRoute<void>(_ImageViewer(url: url), safeArea: false));
}

class _ImageViewer extends StatefulWidget {
  const _ImageViewer({required this.url});

  final String url;

  @override
  State<_ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<_ImageViewer> {
  final TransformationController _transform = TransformationController();
  Offset _tap = Offset.zero;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    const double scale = 2.5;
    _transform.value = _transform.value.isIdentity()
        ? (Matrix4.identity()
          ..translateByDouble(-_tap.dx * (scale - 1), -_tap.dy * (scale - 1), 0, 1)
          ..scaleByDouble(scale, scale, 1, 1))
        : Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onDoubleTapDown: (details) => _tap = details.localPosition,
            onDoubleTap: _toggleZoom,
            child: InteractiveViewer(
              transformationController: _transform,
              maxScale: 4,
              child: CachedNetworkImage(
                imageUrl: widget.url,
                fit: BoxFit.contain,
                width: double.infinity,
                height: double.infinity,
                placeholder: (_, _) => const Center(
                  child: CircularProgressIndicator(color: Color(0xFFE3E3E3)),
                ),
                errorWidget: (_, _, _) => const Center(
                  child: Icon(LucideIcons.imageOff, size: 48, color: Color(0xFFE3E3E3)),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.topLeft,
            child: SafeArea(
              minimum: const EdgeInsets.all(8),
              child: PhoneRoundButton(
                icon: LucideIcons.arrowLeft,
                label: MaterialLocalizations.of(context).backButtonTooltip,
                color: const Color(0xFF383838),
                iconColor: const Color(0xFFE3E3E3),
                onTap: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
