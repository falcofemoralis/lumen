import 'dart:io' show HttpDate;

import '../core/storage.dart';

/// A stored cookie. Same JSON shape as the `set-cookie-parser` objects the RN app keeps
/// in MMKV (`{name, value, expires, path, domain, ...}`), so jars carry over.
class StoredCookie {
  const StoredCookie({
    required this.name,
    required this.value,
    this.expires,
    this.path,
    this.domain,
    this.maxAge,
    this.secure,
    this.httpOnly,
    this.sameSite,
  });

  factory StoredCookie.fromJson(Map<String, Object?> json) => StoredCookie(
        name: json['name'] as String? ?? '',
        value: json['value'] as String? ?? '',
        expires: json['expires'] is String ? DateTime.tryParse(json['expires']! as String) : null,
        path: json['path'] as String?,
        domain: json['domain'] as String?,
        maxAge: (json['maxAge'] as num?)?.toInt(),
        secure: json['secure'] as bool?,
        httpOnly: json['httpOnly'] as bool?,
        sameSite: json['sameSite'] as String?,
      );

  /// Parses one `Set-Cookie` header value. Lenient on purpose (unlike dart:io's
  /// `Cookie.fromSetCookieValue`): the value is kept raw, as in the RN app.
  static StoredCookie? parse(String header) {
    final List<String> parts = header.split(';');
    final String pair = parts.first;
    final int eq = pair.indexOf('=');
    if (eq <= 0) return null;
    final String name = pair.substring(0, eq).trim();
    final String value = pair.substring(eq + 1).trim();
    if (name.isEmpty) return null;

    DateTime? expires;
    String? path;
    String? domain;
    int? maxAge;
    bool? secure;
    bool? httpOnly;
    String? sameSite;
    for (final String part in parts.skip(1)) {
      final int split = part.indexOf('=');
      final String key = (split == -1 ? part : part.substring(0, split)).trim().toLowerCase();
      final String attr = split == -1 ? '' : part.substring(split + 1).trim();
      switch (key) {
        case 'expires':
          try {
            expires = HttpDate.parse(attr);
          } catch (_) {
            expires = DateTime.tryParse(attr);
          }
        case 'max-age':
          maxAge = int.tryParse(attr);
        case 'path':
          path = attr;
        case 'domain':
          domain = attr;
        case 'secure':
          secure = true;
        case 'httponly':
          httpOnly = true;
        case 'samesite':
          sameSite = attr;
      }
    }
    // Max-Age wins over Expires (RFC 6265); stored as an expiry so it survives restarts.
    if (maxAge != null) {
      expires = DateTime.now().add(Duration(seconds: maxAge));
    }
    return StoredCookie(
      name: name,
      value: value,
      expires: expires,
      path: path,
      domain: domain,
      maxAge: maxAge,
      secure: secure,
      httpOnly: httpOnly,
      sameSite: sameSite,
    );
  }

  final String name;
  final String value;
  final DateTime? expires;
  final String? path;
  final String? domain;
  final int? maxAge;
  final bool? secure;
  final bool? httpOnly;
  final String? sameSite;

  bool get isExpired => expires != null && !expires!.isAfter(DateTime.now());

  Map<String, Object?> toJson() => {
        'name': name,
        'value': value,
        if (expires != null) 'expires': expires!.toUtc().toIso8601String(),
        if (path != null) 'path': path,
        if (domain != null) 'domain': domain,
        if (maxAge != null) 'maxAge': maxAge,
        if (secure != null) 'secure': secure,
        if (httpOnly != null) 'httpOnly': httpOnly,
        if (sameSite != null) 'sameSite': sameSite,
      };
}

typedef CookieMap = Map<String, StoredCookie>;

/// Per-hostname cookie jar persisted in MMKV, like the RN app's `CookiesManager`.
/// The app manages cookies itself: every request gets the jar's cookies for its host
/// and every response's `Set-Cookie` headers are merged back.
class CookieJar {
  CookieJar(StoreBox this._box);

  /// Kept only while the app runs.
  CookieJar.inMemory() : _box = null;

  final StoreBox? _box;
  final Map<String, CookieMap> _cache = {};

  CookieMap get(String hostname) {
    return _cache.putIfAbsent(hostname, () {
      final Map<String, Object?>? stored = _box?.loadMap(hostname);
      if (stored == null) return {};
      return {
        for (final MapEntry<String, Object?> entry in stored.entries)
          if (entry.value is Map)
            entry.key: StoredCookie.fromJson((entry.value! as Map).cast<String, Object?>()),
      };
    });
  }

  void set(String hostname, CookieMap cookies) {
    _cache[hostname] = cookies;
    _box?.save(hostname, {for (final c in cookies.entries) c.key: c.value.toJson()});
  }

  /// Drops the cookies with such a name, of every host.
  void removeWhere(bool Function(String name) test) {
    for (final String hostname in {..._cache.keys, ...?_box?.keys}) {
      final CookieMap cookies = get(hostname);
      final CookieMap left = {
        for (final e in cookies.entries)
          if (!test(e.key)) e.key: e.value,
      };
      if (left.length != cookies.length) set(hostname, left);
    }
  }

  void reset() {
    _box?.clear();
    _cache.clear();
  }

  /// Merges a response's `Set-Cookie` headers and drops expired cookies.
  void absorb(String hostname, List<String> setCookieHeaders) {
    if (setCookieHeaders.isEmpty) return;
    final CookieMap combined = {...get(hostname)};
    for (final String header in setCookieHeaders) {
      final StoredCookie? cookie = StoredCookie.parse(header);
      if (cookie != null) combined[cookie.name] = cookie;
    }
    combined.removeWhere((_, cookie) => cookie.isExpired);
    set(hostname, combined);
  }

  /// Seeds a cookie the server never sent (see RezkaApi.postComment).
  void seed(String hostname, String name, String value) {
    final CookieMap cookies = get(hostname);
    if (cookies[name]?.value == value) return;
    set(hostname, {...cookies, name: StoredCookie(name: name, value: value)});
  }

  String header(String hostname) => buildCookieHeader(get(hostname));
}

String buildCookieHeader(CookieMap cookies) =>
    cookies.entries.map((e) => '${e.key}=${e.value.value}').join('; ');

/// Splits a `Cookie` request header (`a=1; b=2`) into a name/value map; a value may
/// contain `=`, so only the first one separates.
Map<String, String> parseCookieHeader(String header) {
  final Map<String, String> cookies = {};
  for (final String part in header.split(';')) {
    final int separator = part.indexOf('=');
    if (separator <= 0) continue;
    final String name = part.substring(0, separator).trim();
    if (name.isNotEmpty) cookies[name] = part.substring(separator + 1).trim();
  }
  return cookies;
}
