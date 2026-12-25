import 'package:dio/dio.dart';

import '../core/i18n.dart';
import 'anubis.dart';
import 'cloudflare.dart';
import 'cookies.dart';

typedef Variables = Map<String, String>;

class HttpException implements Exception {
  HttpException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A 404. Listings use it for "nothing here" (empty filter, page past the end).
class NotFoundException extends HttpException {
  NotFoundException(super.message);
}

class NetworkException extends HttpException {
  NetworkException(super.message);
}

/// The URL for [query] on [base] with [variables] as query parameters. Absolute
/// queries (the site's own hrefs) keep their host.
String formatUri(String query, Variables variables, String base) {
  final String uri = query.contains('http') ? query : '$base$query';
  if (variables.isEmpty) return uri;
  final String params = variables.entries
      .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
      .join('&');
  return '$uri${uri.contains('?') ? '&' : '?'}$params';
}

/// HTTP client of the app (port of src/util/Fetch + src/util/Request).
///
/// Cookies are managed by the app, per host: the request gets the jar's cookies, the
/// response's Set-Cookie headers go back into it. A bot check (Anubis or Cloudflare)
/// standing in for the content is passed once and the request transparently re-sent.
class LumenHttp {
  LumenHttp({required this.mainJar, required this.cloudflare}) {
    anubis = Anubis(jar: mainJar, dio: dio);
  }

  final CookieJar mainJar;
  final Cloudflare cloudflare;
  late final Anubis anubis;

  final Dio dio = Dio(
    BaseOptions(
      responseType: ResponseType.plain,
      // Statuses are handled here, not thrown by dio.
      validateStatus: (_) => true,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  static bool _isBotCheckCookie(String name) =>
      Cloudflare.isCloudflareCookie(name) || name.contains('anubis');

  /// A bot check is passed once per device and its clearance lands in the main jar;
  /// another jar (second account) only holds a session, so it borrows the clearances.
  String _requestCookies(String hostname, CookieJar jar) {
    if (identical(jar, mainJar)) return mainJar.header(hostname);
    final CookieMap clearances = {
      for (final e in mainJar.get(hostname).entries)
        if (_isBotCheckCookie(e.key)) e.key: e.value,
    };
    return buildCookieHeader({...jar.get(hostname), ...clearances});
  }

  /// Sends a request. [body] is a builder because a request may be re-sent after a
  /// bot check, and a multipart body can only be sent once.
  Future<Response<String>> send(
    String url, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Object? Function()? body,
    String? contentType,
    CookieJar? jar,
    CancelToken? cancelToken,
    bool retried = false,
    int redirects = 0,
  }) async {
    final String hostname = Uri.parse(url).host;
    final CookieJar cookieJar = jar ?? mainJar;
    final String cookie = _requestCookies(hostname, cookieJar);

    final Response<String> response;
    try {
      response = await dio.request<String>(
        url,
        data: body?.call(),
        cancelToken: cancelToken,
        options: Options(
          method: method,
          // Followed below: dart:io drops the Cookie header when a redirect changes the
          // scheme, and the site does redirect https to http (see [_redirectTarget]).
          followRedirects: false,
          contentType: contentType,
          headers: {...headers, if (cookie.isNotEmpty) 'Cookie': cookie},
        ),
      );
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel) rethrow;
      throw NetworkException(
        t('Network request failed. Please check your internet connection and try again.'),
      );
    }

    cookieJar.absorb(hostname, response.headers['set-cookie'] ?? const []);

    final Uri? target = _redirectTarget(url, response);
    if (target != null && redirects < _maxRedirects) {
      // 307 / 308 repeat the request as it was; the others continue with a GET.
      final bool keep = response.statusCode == 307 || response.statusCode == 308;
      return send(
        target.toString(),
        method: keep ? method : 'GET',
        headers: headers,
        body: keep ? body : null,
        contentType: keep ? contentType : null,
        jar: jar,
        cancelToken: cancelToken,
        retried: retried,
        redirects: redirects + 1,
      );
    }

    if (!retried) {
      final String text = response.data ?? '';
      final String? userAgent = headers['User-Agent'];
      Future<Response<String>> resend(Map<String, String> newHeaders) => send(
            url,
            method: method,
            headers: newHeaders,
            body: body,
            contentType: contentType,
            jar: jar,
            cancelToken: cancelToken,
            retried: true,
          );

      if (Anubis.isChallenge(text) && await anubis.solve(url, text, userAgent)) {
        return resend(headers);
      }
      if (Cloudflare.isChallenge(text, response.statusCode ?? 0, response.headers.value('cf-mitigated')) &&
          await cloudflare.solve(url, userAgent)) {
        // The clearance is bound to the user agent that earned it, which may differ from
        // the one these headers were built with.
        final String? clearanceAgent = cloudflare.clearanceUserAgent(hostname);
        return resend({...headers, 'User-Agent': ?clearanceAgent ?? userAgent});
      }
    }
    return response;
  }

  static const int _maxRedirects = 5;

  /// Where a 3xx response points, or null. The site's nginx adds a missing trailing
  /// slash with a redirect to plain http (`/continue` -> `http://.../continue/`); on the
  /// same host it stays on https, so the session cookies are not sent in the clear (and
  /// the answer is not an anonymous page that logs the account out).
  static Uri? _redirectTarget(String url, Response<String> response) {
    final int status = response.statusCode ?? 0;
    if (status < 300 || status >= 400 || status == 304) return null;
    final String? location = response.headers.value('location');
    if (location == null || location.isEmpty) return null;
    final Uri from = Uri.parse(url);
    final Uri to = from.resolve(location);
    if (from.scheme == 'https' && to.scheme == 'http' && to.host == from.host) {
      return to.replace(scheme: 'https');
    }
    return to;
  }

  static String _checked(Response<String> response) {
    switch (response.statusCode) {
      case 500:
      case 503:
        throw HttpException(response.statusMessage ?? 'Server error ${response.statusCode}');
      case 403:
        throw HttpException(t('You are blocked'));
      case 404:
        throw NotFoundException(t('Not found'));
    }
    return response.data ?? '';
  }

  Future<String> get(
    String query,
    String base,
    Map<String, String> headers, {
    Variables params = const {},
    CookieJar? jar,
    CancelToken? cancelToken,
  }) async {
    final Response<String> response = await send(
      formatUri(query, params, base),
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json', ...headers},
      jar: jar,
      cancelToken: cancelToken,
    );
    return _checked(response);
  }

  Future<String> postFormData(
    String query,
    String base,
    Map<String, String> headers,
    Variables form, {
    CookieJar? jar,
  }) async {
    final Response<String> response = await send(
      formatUri(query, const {}, base),
      method: 'POST',
      headers: headers,
      body: () => FormData.fromMap(form),
      jar: jar,
    );
    return _checked(response);
  }

  Future<String> postEncoded(
    String query,
    String base,
    Map<String, String> headers,
    Variables form,
  ) async {
    final Response<String> response = await send(
      formatUri(query, const {}, base),
      method: 'POST',
      headers: {'Accept': 'application/json', ...headers},
      contentType: Headers.formUrlEncodedContentType,
      body: () => form.entries
          .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
          .join('&'),
    );
    return _checked(response);
  }
}
