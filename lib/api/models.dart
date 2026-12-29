/// API models, ported from the RN app's src/type/*.interface.ts.
library;

enum FilmType {
  film,
  series,
  cartoon,
  anime,
  tvShow;

  /// The English label key of the RN app (FilmCard.config.ts), for `t()`.
  String get labelKey => switch (this) {
        FilmType.film => 'Movie',
        FilmType.series => 'Serial',
        FilmType.cartoon => 'Cartoon',
        FilmType.anime => 'Anime',
        FilmType.tvShow => 'TV Show',
      };

  /// The RN app's name of the type, in stored films.
  String get storedName => this == FilmType.tvShow ? 'TV_SHOW' : name.toUpperCase();

  static FilmType fromStored(Object? stored) =>
      values.firstWhere((t) => t.storedName == stored, orElse: () => film);
}

class FilmCard {
  const FilmCard({
    required this.id,
    required this.link,
    required this.type,
    required this.poster,
    required this.title,
    required this.subtitle,
    this.info,
    this.isPendingRelease = false,
  });

  /// As the RN app stores a card (local bookmarks).
  factory FilmCard.fromJson(Map<String, Object?> json) => FilmCard(
        id: '${json['id'] ?? ''}',
        link: json['link'] as String? ?? '',
        type: FilmType.fromStored(json['type']),
        poster: json['poster'] as String? ?? '',
        title: json['title'] as String? ?? '',
        subtitle: json['subtitle'] as String? ?? '',
        info: json['info'] as String?,
        isPendingRelease: json['isPendingRelease'] == true,
      );

  final String id;
  final String link;
  final FilmType type;
  final String poster;
  final String title;
  final String subtitle;
  final String? info;
  final bool isPendingRelease;

  Map<String, Object?> toJson() => {
        'id': id,
        'link': link,
        'type': type.storedName,
        'poster': poster,
        'title': title,
        'subtitle': subtitle,
        'info': ?info,
        if (isPendingRelease) 'isPendingRelease': true,
      };

  FilmCard copyWith({String? info}) => FilmCard(
        id: id,
        link: link,
        type: type,
        poster: poster,
        title: title,
        subtitle: subtitle,
        info: info ?? this.info,
        isPendingRelease: isPendingRelease,
      );
}

class FilmList {
  const FilmList({required this.films, required this.totalPages});

  static const FilmList empty = FilmList(films: [], totalPages: 1);

  final List<FilmCard> films;
  final int totalPages;
}

class CollectionItem {
  const CollectionItem({required this.name, required this.link});

  final String name;
  final String link;
}

class InfoListItem {
  const InfoListItem({required this.name, required this.link, this.position});

  final String name;
  final String link;
  final String? position;
}

class Rating {
  const Rating({
    required this.text,
    required this.name,
    required this.rating,
    required this.votes,
    this.link,
  });

  final String text;
  final String name;

  /// 0..10
  final double rating;
  final int votes;
  final String? link;
}

class ActorCard {
  const ActorCard({
    required this.name,
    required this.photo,
    this.link,
    this.job,
    this.isDirector = false,
  });

  final String name;
  final String photo;
  final String? link;
  final String? job;
  final bool isDirector;
}

class ScheduleItem {
  const ScheduleItem({
    required this.id,
    required this.name,
    required this.episodeName,
    required this.date,
    this.episodeNameOriginal,
    this.releaseDate,
    this.isReleased = false,
    this.isWatched = false,
  });

  final String id;
  final String name;
  final String episodeName;
  final String? episodeNameOriginal;
  final String date;
  final String? releaseDate;
  final bool isReleased;
  final bool isWatched;

  ScheduleItem withWatched(bool isWatched) => ScheduleItem(
        id: id,
        name: name,
        episodeName: episodeName,
        episodeNameOriginal: episodeNameOriginal,
        date: date,
        releaseDate: releaseDate,
        isReleased: isReleased,
        isWatched: isWatched,
      );
}

class Schedule {
  const Schedule({required this.name, required this.items});

  final String name;
  final List<ScheduleItem> items;
}

class FranchiseItem {
  const FranchiseItem({
    required this.name,
    required this.year,
    required this.rating,
    required this.link,
  });

  final String name;
  final String year;
  final String rating;
  final String link;
}

class VoiceRating {
  const VoiceRating({required this.title, required this.rating, this.img});

  final String title;
  final double rating;
  final String? img;
}

class Bookmark {
  const Bookmark({required this.id, required this.title, this.filmList, this.isBookmarked});

  final String id;
  final String title;
  final FilmList? filmList;
  final bool? isBookmarked;
}

class FilmStream {
  const FilmStream({required this.url, required this.quality});

  final String url;
  final String quality;
}

class Subtitle {
  const Subtitle({
    required this.name,
    required this.languageCode,
    required this.url,
    required this.isDefault,
  });

  final String name;
  final String languageCode;
  final String url;
  final bool isDefault;
}

class FilmVideo {
  const FilmVideo({required this.streams, this.subtitles = const [], this.storyboardUrl});

  final List<FilmStream> streams;
  final List<Subtitle> subtitles;
  final String? storyboardUrl;
}

class Episode {
  const Episode({required this.name, required this.episodeId, this.video});

  final String name;
  final String episodeId;

  /// Offline video (downloads).
  final FilmVideo? video;
}

class Season {
  const Season({
    required this.name,
    required this.seasonId,
    required this.episodes,
    this.isOnlyEpisodes = false,
  });

  final String name;
  final String seasonId;
  final List<Episode> episodes;
  final bool isOnlyEpisodes;
}

/// Seasons of a voice plus the last watched position the page marks.
class SeasonsInfo {
  const SeasonsInfo({required this.seasons, this.lastSeasonId, this.lastEpisodeId});

  final List<Season> seasons;
  final String? lastSeasonId;
  final String? lastEpisodeId;
}

class FilmVoice {
  const FilmVoice({
    required this.id,
    required this.identifier,
    required this.title,
    required this.isCamrip,
    required this.isDirector,
    required this.isAds,
    required this.isPremium,
    required this.isActive,
    this.img,
    this.premiumIcon,
    this.seasons = const [],
    this.video,
    this.lastSeasonId,
    this.lastEpisodeId,
  });

  final String id;

  /// voice id + flags; unique even when one translator has several variants.
  final String identifier;
  final String title;
  final String? img;
  final String? premiumIcon;
  final List<Season> seasons;
  final FilmVideo? video;
  final String isCamrip;
  final String isDirector;
  final String isAds;
  final bool isPremium;
  final String? lastSeasonId;
  final String? lastEpisodeId;
  final bool isActive;

  FilmVoice copyWith({
    String? identifier,
    List<Season>? seasons,
    String? lastSeasonId,
    String? lastEpisodeId,
    FilmVideo? video,
    bool? isActive,
  }) =>
      FilmVoice(
        id: id,
        identifier: identifier ?? this.identifier,
        title: title,
        img: img,
        premiumIcon: premiumIcon,
        seasons: seasons ?? this.seasons,
        video: video ?? this.video,
        isCamrip: isCamrip,
        isDirector: isDirector,
        isAds: isAds,
        isPremium: isPremium,
        lastSeasonId: lastSeasonId ?? this.lastSeasonId,
        lastEpisodeId: lastEpisodeId ?? this.lastEpisodeId,
        isActive: isActive ?? this.isActive,
      );

  FilmVoice withSeasons(SeasonsInfo info) => copyWith(
        seasons: info.seasons,
        lastSeasonId: info.lastSeasonId,
        lastEpisodeId: info.lastEpisodeId,
      );
}

class Film {
  const Film({
    required this.id,
    required this.link,
    required this.type,
    required this.title,
    required this.poster,
    required this.voices,
    required this.hasVoices,
    required this.hasSeasons,
    this.originalTitle,
    this.releaseDate,
    this.countries = const [],
    this.genres = const [],
    this.largePoster,
    this.ratings = const [],
    this.mainRating,
    this.ratingScale,
    this.description,
    this.actors = const [],
    this.directors = const [],
    this.duration,
    this.age,
    this.schedule = const [],
    this.franchise = const [],
    this.related = const [],
    this.bookmarks,
    this.includedIn = const [],
    this.fromCollections = const [],
    this.voiceRating = const [],
    this.isPendingRelease = false,
    this.isRestricted = false,
    this.isRatingPosted = false,
  });

  final String id;
  final String link;
  final FilmType type;
  final String title;
  final String poster;
  final String? originalTitle;
  final String? releaseDate;
  final List<CollectionItem> countries;
  final List<CollectionItem> genres;
  final String? largePoster;
  final List<Rating> ratings;
  final Rating? mainRating;
  final int? ratingScale;
  final String? description;
  final List<ActorCard> actors;
  final List<ActorCard> directors;
  final String? duration;
  final String? age;
  final List<Schedule> schedule;
  final List<FranchiseItem> franchise;
  final List<FilmCard> related;

  /// Unknown (null) when the page was requested as the second account or a guest.
  final List<Bookmark>? bookmarks;
  final List<InfoListItem> includedIn;
  final List<InfoListItem> fromCollections;
  final List<VoiceRating> voiceRating;

  /// Player data. Movie: one voice with `video`; series: voices with seasons.
  final List<FilmVoice> voices;
  final bool hasVoices;
  final bool hasSeasons;

  final bool isPendingRelease;
  final bool isRestricted;
  final bool isRatingPosted;

  Film withVoices(List<FilmVoice> voices) => copyWith(voices: voices);

  Film withBookmarks(List<Bookmark> bookmarks) => copyWith(bookmarks: bookmarks);

  Film copyWith({
    List<FilmVoice>? voices,
    List<Bookmark>? bookmarks,
    List<Schedule>? schedule,
    Rating? mainRating,
    bool? isRatingPosted,
  }) => Film(
        id: id,
        link: link,
        type: type,
        title: title,
        poster: poster,
        voices: voices ?? this.voices,
        hasVoices: hasVoices,
        hasSeasons: hasSeasons,
        originalTitle: originalTitle,
        releaseDate: releaseDate,
        countries: countries,
        genres: genres,
        largePoster: largePoster,
        ratings: ratings,
        mainRating: mainRating ?? this.mainRating,
        ratingScale: ratingScale,
        description: description,
        actors: actors,
        directors: directors,
        duration: duration,
        age: age,
        schedule: schedule ?? this.schedule,
        franchise: franchise,
        related: related,
        bookmarks: bookmarks ?? this.bookmarks,
        includedIn: includedIn,
        fromCollections: fromCollections,
        voiceRating: voiceRating,
        isPendingRelease: isPendingRelease,
        isRestricted: isRestricted,
        isRatingPosted: isRatingPosted ?? this.isRatingPosted,
      );
}

class MenuItem {
  const MenuItem({
    required this.id,
    required this.title,
    required this.path,
    this.key,
    this.variables = const {},
    this.isHidden = false,
  });

  final String id;
  final String title;
  final String path;

  /// CSS selector of the part of the page that holds the list.
  final String? key;
  final Map<String, String> variables;
  final bool isHidden;
}

class SortingOption {
  const SortingOption({required this.label, required this.value});

  final String label;
  final String value;
}

class Profile {
  const Profile({
    required this.id,
    required this.name,
    required this.email,
    required this.avatar,
    this.premiumDays,
  });

  factory Profile.fromJson(Map<String, Object?> json) => Profile(
        id: '${json['id'] ?? ''}',
        name: json['name'] as String? ?? '',
        email: json['email'] as String? ?? '',
        avatar: json['avatar'] as String? ?? '',
        premiumDays: (json['premiumDays'] as num?)?.toInt(),
      );

  final String id;
  final String name;
  final String email;
  final String avatar;
  final int? premiumDays;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'avatar': avatar,
        'premiumDays': ?premiumDays,
      };
}

/// Stored as JSON like the RN NotificationItemInterface (the film card is left out:
/// the stored copies only need the link).
class NotificationItem {
  const NotificationItem({required this.name, required this.link, this.film, this.info});

  factory NotificationItem.fromJson(Map<String, Object?> json) => NotificationItem(
        name: json['name'] as String? ?? '',
        link: json['link'] as String? ?? '',
        info: json['info'] as String?,
      );

  final String name;
  final String link;
  final FilmCard? film;
  final String? info;

  Map<String, Object?> toJson() => {'name': name, 'link': link, 'info': ?info};
}

class NotificationGroup {
  const NotificationGroup({required this.date, required this.items});

  factory NotificationGroup.fromJson(Map<String, Object?> json) => NotificationGroup(
        date: json['date'] as String? ?? '',
        items: _jsonList(json['items'], NotificationItem.fromJson),
      );

  final String date;
  final List<NotificationItem> items;

  Map<String, Object?> toJson() => {
        'date': date,
        'items': [for (final NotificationItem i in items) i.toJson()],
      };
}

List<T> _jsonList<T>(Object? json, T Function(Map<String, Object?>) fromJson) => [
      if (json is List)
        for (final Object? e in json)
          if (e is Map) fromJson(e.cast<String, Object?>()),
    ];

/// Cached as JSON like the RN UserDataInterface.
class UserData {
  const UserData({required this.notifications, required this.updates, this.premiumDays});

  factory UserData.fromJson(Map<String, Object?> json) => UserData(
        notifications: _jsonList(json['notifications'], NotificationGroup.fromJson),
        updates: _jsonList(json['updates'], NotificationGroup.fromJson),
        premiumDays: (json['premiumDays'] as num?)?.toInt(),
      );

  /// Tracked series updates of the account.
  final List<NotificationGroup> notifications;

  /// All series updates of the day (for the local library mode).
  final List<NotificationGroup> updates;
  final int? premiumDays;

  Map<String, Object?> toJson() => {
        'notifications': [for (final NotificationGroup g in notifications) g.toJson()],
        'updates': [for (final NotificationGroup g in updates) g.toJson()],
        'premiumDays': ?premiumDays,
      };
}

class RecentItem {
  const RecentItem({
    required this.id,
    required this.link,
    required this.image,
    required this.date,
    required this.name,
    required this.isWatched,
    this.info,
    this.additionalInfo,
  });

  final String id;
  final String link;
  final String image;
  final String date;
  final String name;
  final String? info;
  final String? additionalInfo;
  final bool isWatched;
}

class Paginated<T> {
  const Paginated({required this.items, required this.totalPages});

  final List<T> items;
  final int totalPages;
}

class ActorRole {
  const ActorRole({required this.role, required this.films, this.info});

  final String role;
  final String? info;
  final List<FilmCard> films;
}

class Actor {
  const Actor({
    required this.name,
    required this.originalName,
    required this.photo,
    required this.roles,
    this.careers = const [],
    this.dob,
    this.birthPlace,
    this.height,
  });

  final String name;
  final String originalName;
  final String photo;
  final List<String> careers;
  final String? dob;
  final String? birthPlace;
  final String? height;
  final List<ActorRole> roles;
}

class ContentCollection {
  const ContentCollection({
    required this.id,
    required this.title,
    required this.image,
    required this.url,
    required this.amount,
  });

  final String id;
  final String title;
  final String image;
  final String url;
  final int amount;
}

class SearchableCategoryItem {
  const SearchableCategoryItem({required this.name, required this.value});

  final String name;
  final String value;
}

class SearchableCategory {
  const SearchableCategory({required this.name, required this.genres, required this.years});

  final String name;
  final List<SearchableCategoryItem> genres;
  final List<SearchableCategoryItem> years;
}

enum CommentTextType { regular, spoiler, bold, inclined, underline, crossed, lineBreak }

class CommentText {
  const CommentText({required this.type, required this.text});

  final CommentTextType type;
  final String text;
}

class Comment {
  const Comment({
    required this.id,
    required this.avatar,
    required this.username,
    required this.text,
    required this.date,
    required this.indent,
    required this.likes,
    required this.isDisabled,
  });

  final String id;
  final String avatar;
  final String username;
  final List<CommentText> text;
  final String date;
  final int indent;
  final int likes;
  final bool isDisabled;
}

class ApiResult {
  const ApiResult({required this.success, required this.message});

  final bool success;
  final String message;
}

class RatingResult {
  const RatingResult({required this.num, required this.votes});

  final double num;
  final int votes;
}

class LikeResult {
  const LikeResult({required this.count, required this.isPlus});

  final int count;
  final bool isPlus;
}
