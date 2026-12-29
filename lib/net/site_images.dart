import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../core/config.dart';

/// Where the site's images are taken from. It keeps them on a host of their own, which some
/// networks block while the site itself opens. The mirrors have the same files at the same
/// paths: an image that one of the two does not give is asked of the other. Which is asked
/// first is a setting, until it turns out not to work.
///
/// Images are known by the site's own address everywhere, also in the cache: only the request
/// goes elsewhere.
class SiteImages {
  SiteImages({required this.api, required this.isFromMirror});

  final RezkaApi api;

  /// The setting.
  final bool Function() isFromMirror;

  static final RegExp _imageHost = RegExp(r'^static[.\w-]*rezka[.\w-]*$');

  /// What was found to work, for as long as the setting stays and the app runs.
  ({bool setting, bool mirror})? _found;

  bool get isMirrorFirst {
    final bool setting = isFromMirror();
    final found = _found;
    return found != null && found.setting == setting ? found.mirror : setting;
  }

  void _remember({required bool mirror}) => _found = (setting: isFromMirror(), mirror: mirror);

  /// The address of [url] on the mirror. Null for what is not on the image host: preview
  /// frames, paths of files and the like.
  String? _onMirror(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !_imageHost.hasMatch(uri.host)) return null;
    final Uri mirror = Uri.parse(api.provider);
    return uri.replace(scheme: mirror.scheme, host: mirror.host, port: mirror.port).toString();
  }

  /// The address to give to who loads [url] without this app: the system, mostly.
  String resolve(String url) => isMirrorFirst ? _onMirror(url) ?? url : url;

  /// The mirror may check for robots, unlike the host of the images.
  Map<String, String> get mirrorHeaders => api.headers(includeCookies: true);
}

final Provider<SiteImages> siteImagesProvider = Provider<SiteImages>(
  (ref) => SiteImages(
    api: ref.watch(apiProvider),
    isFromMirror: () => ref.read(configProvider).flag('imagesFromMirror'),
  ),
);

class SiteImageService extends FileService {
  SiteImageService(
    this.images, {
    FileService? service,
    this.patience = const Duration(seconds: 5),
    this.lastPatience = const Duration(seconds: 30),
  }) : _service = service ?? HttpFileService();

  final SiteImages images;
  final FileService _service;

  /// How long a host may be silent before the other one is asked: a blocked one often just
  /// never answers. The last resort gets longer, for the network may only be slow.
  final Duration patience;
  final Duration lastPatience;

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    final String? onMirror = images._onMirror(url);
    if (onMirror == null) return _service.get(url, headers: headers);

    Future<FileServiceResponse> ask({required bool mirror, required Duration patience}) => mirror
        ? _load(onMirror, {...?headers, ...images.mirrorHeaders}, patience)
        : _load(url, headers, patience);

    final bool mirrorFirst = images.isMirrorFirst;
    FileServiceResponse? refused;
    Object? failure;
    StackTrace? trace;
    try {
      final response = await ask(mirror: mirrorFirst, patience: patience);
      // An image the site does not have is not on its mirrors either.
      if (_isImage(response) || (response.statusCode == 404 && !mirrorFirst)) return response;
      refused = response;
    } catch (error, stack) {
      failure = error;
      trace = stack;
    }

    try {
      final response = await ask(mirror: !mirrorFirst, patience: lastPatience);
      if (_isImage(response)) {
        // One missing file says nothing about the host.
        if (refused?.statusCode != 404) images._remember(mirror: !mirrorFirst);
        return response;
      }
    } catch (_) {
      // What the first one had to say matters more.
    }
    if (refused != null) {
      // Never into the cache, where it would pass for the image for days.
      if (refused.statusCode == 200) throw StateError('Not an image: $url');
      return refused;
    }
    Error.throwWithStackTrace(failure!, trace!);
  }

  /// Read to the end: some networks let a connection begin, and cut it a few kilobytes later.
  Future<FileServiceResponse> _load(String url, Map<String, String>? headers, Duration patience) async {
    final Future<FileServiceResponse> asked = _service.get(url, headers: headers);
    final FileServiceResponse response = await asked.timeout(patience, onTimeout: () {
      // Nobody waits for it any more.
      asked.then((late) => late.content.listen(null).cancel(), onError: (_) {}).ignore();
      throw TimeoutException('No answer', patience);
    });
    final BytesBuilder bytes = BytesBuilder(copy: false);
    await response.content.timeout(patience).forEach(bytes.add);
    return _LoadedResponse(response, bytes.takeBytes());
  }

  /// And not a page put in its place, by the network or by a robot check.
  static bool _isImage(FileServiceResponse response) =>
      response.statusCode == 304 ||
      response.statusCode == 200 && !const {'.html', '.htm'}.contains(response.fileExtension);
}

class _LoadedResponse implements FileServiceResponse {
  _LoadedResponse(this._response, this._bytes);

  final FileServiceResponse _response;
  final Uint8List _bytes;

  @override
  Stream<List<int>> get content => Stream.value(_bytes);

  @override
  int? get contentLength => _bytes.length;

  @override
  int get statusCode => _response.statusCode;

  @override
  DateTime get validTill => _response.validTill;

  @override
  String? get eTag => _response.eTag;

  @override
  String get fileExtension => _response.fileExtension;
}

/// The cache every image of the app goes through, in place of the package's own.
class SiteImageCache extends CacheManager with ImageCacheManager {
  SiteImageCache(SiteImages images)
      : super(Config(DefaultCacheManager.key, fileService: SiteImageService(images)));

  static void install(SiteImages images) =>
      CachedNetworkImageProvider.defaultCacheManager = SiteImageCache(images);
}
