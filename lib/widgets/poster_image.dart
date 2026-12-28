import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';

/// Network image (or a file, when [url] is a path) decoded at the size it is shown at, not at the file's size: the main
/// thing that keeps memory and decode time low on weak TV boxes.
class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.url,
    required this.width,
    required this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.circle = false,
  });

  final String url;
  final double width;
  final double height;
  final BorderRadius borderRadius;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final Widget image = url.startsWith('/')
        ? Image.file(
            File(url),
            width: width,
            height: height,
            fit: BoxFit.cover,
            cacheWidth: (width * dpr).round(),
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          )
        : CachedNetworkImage(
            imageUrl: url,
            width: width,
            height: height,
            fit: BoxFit.cover,
            memCacheWidth: (width * dpr).round(),
            fadeInDuration: const Duration(milliseconds: 120),
            errorWidget: (_, _, _) => const SizedBox.shrink(),
          );
    // Stays under the image: as a placeholder it would be gone the moment the image starts to
    // fade in, and the page's background would flash through.
    final Widget filled = ColoredBox(color: AppColors.thumbnail, child: image);
    return SizedBox(
      width: width,
      height: height,
      child: circle
          ? ClipOval(child: filled)
          : ClipRRect(borderRadius: borderRadius, child: filled),
    );
  }
}
