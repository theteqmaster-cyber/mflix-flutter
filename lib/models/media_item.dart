class Episode {
  final int id;
  final String title;
  final int season;
  final int episode;
  final String episodeTitle;
  final int runtime;
  final int fileSize;
  final double rating;
  final String? overview;
  final String? addedAt;

  Episode({
    required this.id,
    required this.title,
    required this.season,
    required this.episode,
    required this.episodeTitle,
    required this.runtime,
    required this.fileSize,
    required this.rating,
    this.overview,
    this.addedAt,
  });

  factory Episode.fromJson(Map<String, dynamic> json) {
    return Episode(
      id: json['id'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      season: json['season'] as int? ?? 1,
      episode: json['episode'] as int? ?? 1,
      episodeTitle: json['episode_title'] as String? ?? 'Episode ${json['episode'] ?? 1}',
      runtime: json['runtime'] as int? ?? 0,
      fileSize: json['file_size'] as int? ?? 0,
      rating: (json['rating'] as num?)?.toDouble() ?? 0.0,
      overview: json['overview'] as String?,
      addedAt: json['added_at'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'season': season,
    'episode': episode,
    'episode_title': episodeTitle,
    'runtime': runtime,
    'file_size': fileSize,
    'rating': rating,
    'overview': overview,
    'added_at': addedAt,
  };

  String get formattedSize {
    if (fileSize <= 0) return '';
    final mb = fileSize / (1024 * 1024);
    if (mb < 1000) {
      return '${mb.toStringAsFixed(1)} MB';
    }
    return '${(mb / 1024).toStringAsFixed(2)} GB';
  }

  String get formattedDuration {
    if (runtime <= 0) return '';
    // mflix.db stores runtime in minutes (e.g. 24 -> "24m", 98 -> "1h 38m")
    final h = runtime ~/ 60;
    final m = runtime % 60;
    if (h > 0) {
      return m > 0 ? '${h}h ${m}m' : '${h}h';
    }
    return '${m}m';
  }
}

class Series {
  final String seriesName;
  final String type;
  final int? year;
  final double? rating;
  final String? overview;
  final String? posterPath;
  final String? backdropPath;
  final String? genres;
  final int episodeCount;
  final List<Episode> episodes;

  Series({
    required this.seriesName,
    required this.type,
    this.year,
    this.rating,
    this.overview,
    this.posterPath,
    this.backdropPath,
    this.genres,
    required this.episodeCount,
    required this.episodes,
  });

  factory Series.fromJson(Map<String, dynamic> json) {
    final epList = (json['episodes'] as List<dynamic>? ?? [])
        .map((e) => Episode.fromJson(e as Map<String, dynamic>))
        .toList();
    return Series(
      seriesName: json['series_name'] as String? ?? 'Unknown Series',
      type: json['type'] as String? ?? 'anime',
      year: json['year'] as int?,
      rating: (json['rating'] as num?)?.toDouble(),
      overview: json['overview'] as String?,
      posterPath: json['poster_path'] as String?,
      backdropPath: json['backdrop_path'] as String?,
      genres: json['genres'] as String?,
      episodeCount: json['episode_count'] as int? ?? epList.length,
      episodes: epList,
    );
  }

  // Get distinct season numbers
  List<int> get seasons {
    final s = episodes.map((e) => e.season).toSet().toList();
    s.sort();
    return s.isEmpty ? [1] : s;
  }

  List<Episode> episodesForSeason(int season) {
    return episodes.where((e) => e.season == season).toList()
      ..sort((a, b) => a.episode.compareTo(b.episode));
  }
}

class Movie {
  final int id;
  final String title;
  final int? year;
  final double? rating;
  final String? overview;
  final String? posterPath;
  final String? backdropPath;
  final String? genres;
  final int runtime;
  final int fileSize;
  final String type;
  final String? addedAt;

  Movie({
    required this.id,
    required this.title,
    this.year,
    this.rating,
    this.overview,
    this.posterPath,
    this.backdropPath,
    this.genres,
    required this.runtime,
    required this.fileSize,
    required this.type,
    this.addedAt,
  });

  factory Movie.fromJson(Map<String, dynamic> json) {
    return Movie(
      id: json['id'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      year: json['year'] as int?,
      rating: (json['rating'] as num?)?.toDouble(),
      overview: json['overview'] as String?,
      posterPath: json['poster_path'] as String?,
      backdropPath: json['backdrop_path'] as String?,
      genres: json['genres'] as String?,
      runtime: json['runtime'] as int? ?? 0,
      fileSize: json['file_size'] as int? ?? 0,
      type: json['type'] as String? ?? 'movie',
      addedAt: json['added_at'] as String?,
    );
  }

  String get formattedSize {
    if (fileSize <= 0) return '';
    final mb = fileSize / (1024 * 1024);
    if (mb < 1000) return '${mb.toStringAsFixed(1)} MB';
    return '${(mb / 1024).toStringAsFixed(2)} GB';
  }

  String get formattedDuration {
    if (runtime <= 0) return '';
    final h = runtime ~/ 60;
    final m = runtime % 60;
    if (h > 0) {
      return m > 0 ? '${h}h ${m}m' : '${h}h';
    }
    return '${m}m';
  }
}

class ContinueWatchingItem {
  final int movieId;
  final String title;
  final String? seriesName;
  final int season;
  final int episode;
  final double position;
  final double duration;
  final String? posterPath;
  final String? backdropPath;
  final String type;
  final String updatedAt;

  ContinueWatchingItem({
    required this.movieId,
    required this.title,
    this.seriesName,
    required this.season,
    required this.episode,
    required this.position,
    required this.duration,
    this.posterPath,
    this.backdropPath,
    required this.type,
    required this.updatedAt,
  });

  factory ContinueWatchingItem.fromJson(Map<String, dynamic> json) {
    return ContinueWatchingItem(
      movieId: json['movie_id'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      seriesName: json['series_name'] as String?,
      season: json['season'] as int? ?? 1,
      episode: json['episode'] as int? ?? 1,
      position: (json['position'] as num?)?.toDouble() ?? 0.0,
      duration: (json['duration'] as num?)?.toDouble() ?? 0.0,
      posterPath: json['poster_path'] as String?,
      backdropPath: json['backdrop_path'] as String?,
      type: json['type'] as String? ?? 'anime',
      updatedAt: json['updated_at'] as String? ?? '',
    );
  }

  double get progressRatio {
    if (duration <= 0) return 0.0;
    final r = position / duration;
    return r.clamp(0.0, 1.0);
  }
}

class CachedVideoItem {
  final int movieId;
  final String title;
  final String? seriesName;
  final int season;
  final int episode;
  final String localPath;
  final int fileSize;
  final int lastOpenedAt;
  final int createdAt;

  CachedVideoItem({
    required this.movieId,
    required this.title,
    this.seriesName,
    required this.season,
    required this.episode,
    required this.localPath,
    required this.fileSize,
    required this.lastOpenedAt,
    required this.createdAt,
  });

  factory CachedVideoItem.fromMap(Map<String, dynamic> map) {
    return CachedVideoItem(
      movieId: map['movie_id'] as int,
      title: map['title'] as String,
      seriesName: map['series_name'] as String?,
      season: map['season'] as int? ?? 1,
      episode: map['episode'] as int? ?? 1,
      localPath: map['local_path'] as String,
      fileSize: map['file_size'] as int? ?? 0,
      lastOpenedAt: map['last_opened_at'] as int? ?? 0,
      createdAt: map['created_at'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
    'movie_id': movieId,
    'title': title,
    'series_name': seriesName,
    'season': season,
    'episode': episode,
    'local_path': localPath,
    'file_size': fileSize,
    'last_opened_at': lastOpenedAt,
    'created_at': createdAt,
  };

  String get formattedSize {
    if (fileSize <= 0) return '';
    final mb = fileSize / (1024 * 1024);
    if (mb < 1000) return '${mb.toStringAsFixed(1)} MB';
    return '${(mb / 1024).toStringAsFixed(2)} GB';
  }
}

