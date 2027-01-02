import 'dart:io';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'radar_service.dart';

/// Locally caches up to 24 real library poster thumbnails on device so the
/// Living Poster Mosaic intro renders randomized pure-art tiles on Frame 0
/// every time the app opens — even before LAN radar finishes reconnecting.
class SplashCacheService {
  static final SplashCacheService _instance = SplashCacheService._internal();
  factory SplashCacheService() => _instance;
  SplashCacheService._internal();

  static const int maxCachedPosters = 24;
  bool _syncing = false;

  Future<Directory?> _cacheDir() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'mflix_splash_posters'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Return all locally cached library poster files in fresh random order.
  Future<List<File>> getShuffledLocalPosters() async {
    final dir = await _cacheDir();
    if (dir == null) return const [];
    try {
      final files = <File>[];
      await for (final ent in dir.list()) {
        if (ent is File && ent.path.endsWith('.jpg')) {
          final len = await ent.length();
          if (len >= 1200) {
            files.add(ent);
          }
        }
      }
      files.shuffle(Random());
      return files;
    } catch (_) {
      return const [];
    }
  }

  /// Silently sync a compact set of real library posters in the background
  /// after catalog fetch succeeds (throttled to <= 8 downloads per session).
  Future<void> syncLibraryPosters(List<int> movieIds) async {
    if (_syncing || movieIds.isEmpty) return;
    final radar = RadarService();
    if (!radar.isOnline || radar.deviceToken == null || radar.deviceToken!.isEmpty) {
      return;
    }
    _syncing = true;
    try {
      final dir = await _cacheDir();
      if (dir == null) return;

      final uniqueIds = movieIds.where((id) => id > 0).toSet().toList();
      uniqueIds.shuffle(Random());
      final desired = uniqueIds.take(maxCachedPosters).toList();
      final desiredNames = desired.map((id) => 'p_$id.jpg').toSet();

      // Remove stale cached posters no longer in current catalog sample
      await for (final ent in dir.list()) {
        if (ent is File) {
          final name = p.basename(ent.path);
          if (!desiredNames.contains(name)) {
            try {
              await ent.delete();
            } catch (_) {}
          }
        }
      }

      int downloaded = 0;
      for (final id in desired) {
        if (downloaded >= 8) break;
        final target = File(p.join(dir.path, 'p_$id.jpg'));
        if (await target.exists() && await target.length() >= 1200) {
          continue;
        }
        try {
          final url = radar.getPosterUrl(id, type: 'poster');
          final resp = await http.get(
            Uri.parse(url),
            headers: {
              'X-MFlix-Token': radar.deviceToken ?? '',
              'X-Device-Id': radar.deviceId ?? '',
            },
          ).timeout(const Duration(seconds: 5));
          if (resp.statusCode == 200 && resp.bodyBytes.length >= 1200) {
            final tmp = File('${target.path}.tmp');
            await tmp.writeAsBytes(resp.bodyBytes, flush: true);
            await tmp.rename(target.path);
            downloaded++;
          }
        } catch (_) {}
      }
    } finally {
      _syncing = false;
    }
  }
}
