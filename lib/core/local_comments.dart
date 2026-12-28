import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import 'providers.dart';
import 'storage.dart';

/// A comment the user posted, kept on the device (RN LocalCommentInterface): the site
/// offers no way to read back what an account has written.
class LocalComment {
  const LocalComment({
    required this.id,
    required this.filmId,
    required this.link,
    required this.poster,
    required this.title,
    required this.text,
    required this.createdAt,
    this.replyToUsername,
  });

  factory LocalComment.fromJson(Map<String, Object?> json) => LocalComment(
        id: '${json['id'] ?? ''}',
        filmId: '${json['filmId'] ?? ''}',
        link: json['link'] as String? ?? '',
        poster: json['poster'] as String? ?? '',
        title: json['title'] as String? ?? '',
        text: json['text'] as String? ?? '',
        replyToUsername: json['replyToUsername'] as String?,
        createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String filmId;
  final String link;
  final String poster;
  final String title;

  /// The raw text that was sent, BBCode tags and all.
  final String text;
  final String? replyToUsername;

  /// Milliseconds since the epoch.
  final int createdAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'filmId': filmId,
        'link': link,
        'poster': poster,
        'title': title,
        'text': text,
        'replyToUsername': ?replyToUsername,
        'createdAt': createdAt,
      };
}

/// The user's own comments, newest first: `localComments` in the `comments` storage,
/// like the RN Util/LocalComments.
class LocalCommentsNotifier extends Notifier<List<LocalComment>> {
  static const String _key = 'localComments';

  StoreBox get _box => ref.read(storageProvider).comments;

  @override
  List<LocalComment> build() {
    final Object? stored = _box.load(_key);
    return [
      if (stored is List)
        for (final Object? item in stored)
          if (item is Map) LocalComment.fromJson(item.cast<String, Object?>()),
    ];
  }

  void _save(List<LocalComment> items) {
    state = items;
    _box.save(_key, [for (final LocalComment c in items) c.toJson()]);
  }

  /// Records a comment the site has just accepted.
  void add(Film film, String text, {String? replyToUsername}) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    _save([
      LocalComment(
        // The timestamp keeps the pair unique, the random part tells apart two in a ms.
        id: '$now-${Random().nextInt(1 << 32).toRadixString(36)}',
        filmId: film.id,
        link: film.link,
        poster: film.poster,
        title: film.title,
        text: text,
        replyToUsername: replyToUsername,
        createdAt: now,
      ),
      ...state,
    ]);
  }

  /// Forgets a comment here; it stays on the site.
  void remove(String id) => _save([for (final c in state) if (c.id != id) c]);
}

final NotifierProvider<LocalCommentsNotifier, List<LocalComment>> localCommentsProvider =
    NotifierProvider<LocalCommentsNotifier, List<LocalComment>>(LocalCommentsNotifier.new);
