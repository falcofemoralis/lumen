import '../api/models.dart';
import '../api/rezka/parsers.dart';
import '../core/local_library.dart' show normalizeFilmLink;

/// `/<type>/<genre>/<id>-<slug>.html`; the genre is missing in short links.
final RegExp _filmPath = RegExp(r'^(?:/[^/]+){1,2}/(\d+)-[^/]*\.html$');
final RegExp _helpPath = RegExp(r'^/help/[^/]+/?$');

const String _scheme = 'lumen://';
const String _filmPrefix = '${_scheme}film/';

/// Opens the app and nothing else (the logo of a home screen channel).
const String kHomeDeepLink = '${_scheme}home';

/// A link to a film page that always opens this app; https ones may end up in a browser.
String filmDeepLink(String link) => '$_filmPrefix${Uri.encodeComponent(normalizeFilmLink(link))}';

/// What a link the app was opened with leads to (RN Api/linking).
sealed class DeepLink {
  const DeepLink();
}

class FilmDeepLink extends DeepLink {
  const FilmDeepLink(this.link);

  /// Without a host: the page comes from whichever mirror is in use.
  final String link;

  /// All that is known before the page is loaded.
  FilmCard get card => FilmCard(
        id: _filmPath.firstMatch(link)?.group(1) ?? '',
        link: link,
        type: parseFilmType(link),
        poster: '',
        title: '',
        subtitle: '',
      );
}

/// The site's wrapper around a link to somewhere else.
class BrowserDeepLink extends DeepLink {
  const BrowserDeepLink(this.url);

  final String url;
}

/// Null for links the app has no page for.
DeepLink? parseDeepLink(String url) {
  if (url.startsWith(_scheme)) {
    if (!url.startsWith(_filmPrefix)) return null;
    try {
      return _film(Uri.decodeComponent(url.substring(_filmPrefix.length)));
    } catch (_) {
      // not encoded right
      return null;
    }
  }
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) return null;
  final String path = uri.path.replaceAll(RegExp('/{2,}'), '/');
  if (_helpPath.hasMatch(path)) {
    final String? target = parseHelpLink(path);
    final Uri? targetUri = target == null ? null : Uri.tryParse(target);
    // Only the web: the link came from outside the app.
    return targetUri != null && (targetUri.isScheme('https') || targetUri.isScheme('http'))
        ? BrowserDeepLink(target!)
        : null;
  }
  return _film(path);
}

FilmDeepLink? _film(String path) => _filmPath.hasMatch(path) ? FilmDeepLink(path) : null;
