import 'package:flutter/services.dart';

import '../api/models.dart';
import '../api/rezka/rezka_api.dart';
import 'i18n.dart';
import 'messages.dart';

const MethodChannel _channel = MethodChannel('lumen/link');

/// Opens [url] in another app (RN openLinkInBrowser). When nothing can open it - many TVs
/// have no browser - the link is copied instead and the user is told so.
Future<void> openLinkInBrowser(String url) async {
  bool opened = false;
  try {
    opened = await _channel.invokeMethod<bool>('open', url) ?? false;
  } on PlatformException {
    opened = false;
  }
  if (opened) return;
  await Clipboard.setData(ClipboardData(text: url));
  Messages.show(t('No app can open this link, so it was copied instead'), duration: const Duration(seconds: 4));
}

/// Offers a link to [film] to the phone's other apps.
Future<void> shareFilm(RezkaApi api, Film film) => shareText(t('Watch {{title}}:\n {{link}}', {
      'title': film.title,
      'link': api.shareLink(film),
    }));

/// Offers [text] to the phone's other apps.
Future<void> shareText(String text) async {
  try {
    await _channel.invokeMethod<void>('share', text);
  } on PlatformException catch (error) {
    Messages.error(error);
  }
}
