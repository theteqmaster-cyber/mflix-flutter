import 'dart:async';
import 'package:flutter/material.dart';
import '../models/media_item.dart';
import '../services/radar_service.dart';
import '../services/splash_cache_service.dart';
import 'pair_screen.dart';
import 'player_screen.dart';
import 'qr_scan_screen.dart';
import 'series_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final RadarService _radar = RadarService();

  bool _isLoading = true;
  String? _error;

  List<dynamic> _featured = [];
  List<ContinueWatchingItem> _continueWatching = [];
  List<Series> _seriesList = [];
  List<Movie> _movies = [];

  int _heroPageIndex = 0;
  final PageController _heroPageController = PageController(viewportFraction: 0.94);

  // Search
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  StreamSubscription<bool>? _statusSub;

  @override
  void initState() {
    super.initState();
    _loadData();
    _statusSub = _radar.onStatusChange.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _heroPageController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    if (_radar.deviceToken == null || _radar.deviceToken!.isEmpty) {
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const PairScreen()),
        );
      }
      return;
    }

    if (!_radar.isOnline) {
      await _radar.discoverGateway();
    }

    final catalog = await _radar.fetchCatalog();
    if (catalog != null && catalog['ok'] == true) {
      final feat = catalog['featured'] as List<dynamic>? ?? [];
      final cw = (catalog['continue_watching'] as List<dynamic>? ?? [])
          .map((e) => ContinueWatchingItem.fromJson(e as Map<String, dynamic>))
          .toList();
      final series = (catalog['series'] as List<dynamic>? ?? [])
          .map((e) => Series.fromJson(e as Map<String, dynamic>))
          .toList();
      final movs = (catalog['movies'] as List<dynamic>? ?? [])
          .map((e) => Movie.fromJson(e as Map<String, dynamic>))
          .toList();

      if (mounted) {
        setState(() {
          _featured = feat;
          _continueWatching = cw;
          _seriesList = series;
          _movies = movs;
          _heroPageIndex = 0;
          _isLoading = false;
        });
      }

      // Silently cache real library posters for next launch's randomized Living Poster Mosaic intro
      final posterIds = <int>[
        for (final s in series)
          if (s.episodes.isNotEmpty) s.episodes.first.id,
        for (final m in movs) m.id,
      ];
      unawaited(SplashCacheService().syncLibraryPosters(posterIds));
    } else if (_radar.lastAuthRejected) {
      await _radar.clearToken();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device pairing expired — scan PC QR or enter password to reconnect.'),
            backgroundColor: Color(0xFFE50914),
          ),
        );
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const PairScreen()),
        );
      }
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'MFlix Gateway unreachable on local Wi-Fi. Pull down or tap Retry.';
        });
      }
    }
  }

  Future<void> _openQrReconnect() async {
    final res = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (!mounted) return;
    if (res != null && res['ok'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Connected to MFlix Gateway (${_radar.gatewayIp})'),
          backgroundColor: const Color(0xFF059669),
        ),
      );
      await _loadData();
    }
  }

  void _showGatewaySheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF141624),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: !_radar.isOnline
                          ? Colors.redAccent
                          : (_radar.isCloudFallback ? Colors.amber : Colors.greenAccent),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      !_radar.isOnline
                          ? 'Gateway Offline'
                          : (_radar.isCloudFallback
                              ? 'Cloud Fallback Active'
                              : 'LAN Gateway: ${_radar.gatewayIp}'),
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              if (_radar.wifiSsid != null && _radar.wifiSsid!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'PC Wi-Fi: ${_radar.wifiSsid}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE50914),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openQrReconnect();
                  },
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Scan PC QR to Connect / Re-bind', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _radar.discoverGateway();
                    if (mounted) await _loadData();
                  },
                  icon: const Icon(Icons.radar_rounded, size: 18),
                  label: const Text('Auto-Discover Local Wi-Fi', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0B10),
      appBar: _buildAppBar(),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFE50914)),
              ),
            )
          : RefreshIndicator(
              color: const Color(0xFFE50914),
              backgroundColor: const Color(0xFF161824),
              onRefresh: _loadData,
              child: _isSearching ? _buildSearchResults() : _buildMainContent(),
            ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF0A0B10),
      elevation: 0,
      title: _isSearching
          ? TextField(
              controller: _searchController,
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                hintText: 'Search series, episodes, movies...',
                hintStyle: TextStyle(color: Colors.white38),
                border: InputBorder.none,
              ),
              onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
            )
          : Row(
              children: [
                Image.asset(
                  'assets/images/logo.png',
                  height: 28,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 8),
                const Text(
                  'MFLIX',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: _showGatewaySheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: _radar.isCloudFallback
                          ? Colors.amber.withValues(alpha: 0.16)
                          : const Color(0xFF161824),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _radar.isCloudFallback
                            ? Colors.amber.withValues(alpha: 0.45)
                            : Colors.white10,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: !_radar.isOnline
                                ? Colors.redAccent
                                : (_radar.isCloudFallback ? Colors.amber : Colors.greenAccent),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          !_radar.isOnline
                              ? 'Offline'
                              : (_radar.isCloudFallback ? 'Cloud Fallback' : '${_radar.gatewayIp}'),
                          style: TextStyle(
                            color: _radar.isCloudFallback ? Colors.amberAccent : Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 12,
                          color: _radar.isCloudFallback ? Colors.amberAccent : Colors.white54,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
      actions: [
        IconButton(
          icon: Icon(_isSearching ? Icons.close : Icons.search, color: Colors.white),
          onPressed: () {
            setState(() {
              _isSearching = !_isSearching;
              if (!_isSearching) {
                _searchController.clear();
                _searchQuery = '';
              }
            });
          },
        ),
      ],
    );
  }

  Widget _buildMainContent() {
    final hasAnyMedia = _seriesList.isNotEmpty || _movies.isNotEmpty;

    return ListView(
      children: [
        if (_radar.isOnline && _radar.isCloudFallback)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                const Icon(Icons.cloud_outlined, color: Colors.amberAccent, size: 20),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'CLOUD FALLBACK (notak.mphathisi.com) — Direct LAN blocked. Streaming active uncapped.',
                    style: TextStyle(color: Colors.amberAccent, fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: _openQrReconnect,
                  child: const Text('Scan QR', style: TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 11.5)),
                ),
                TextButton(
                  onPressed: () async {
                    await _radar.discoverGateway();
                    if (mounted) setState(() {});
                  },
                  child: const Text('Retry LAN', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11.5)),
                ),
              ],
            ),
          ),

        if (_error != null)
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.wifi_off, color: Colors.redAccent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: _openQrReconnect,
                  child: const Text('Scan QR', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
                TextButton(
                  onPressed: () async {
                    await _radar.discoverGateway();
                    _loadData();
                  },
                  child: const Text('Retry', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),

        // 1. Featured Spotlight Carousel
        if (_featured.isNotEmpty) ...[
          _buildHeroCarousel(),
          const SizedBox(height: 18),
        ],

        // 2. Continue Watching Shelf
        if (_continueWatching.isNotEmpty) ...[
          _buildSectionHeader('Continue Watching', icon: Icons.history),
          _buildContinueWatchingShelf(),
          const SizedBox(height: 24),
        ],

        // 3. Series & Anime Grid
        if (_seriesList.isNotEmpty) ...[
          _buildSectionHeader('Series & Anime (${_seriesList.length})', icon: Icons.video_collection),
          _buildSeriesGrid(),
          const SizedBox(height: 24),
        ],

        // 4. Standalone Movies Shelf / Grid
        if (_movies.isNotEmpty) ...[
          _buildSectionHeader('Movies (${_movies.length})', icon: Icons.local_movies),
          _buildMoviesGrid(),
          const SizedBox(height: 24),
        ],

        if (_error == null && !hasAnyMedia)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 60),
            child: Column(
              children: [
                const Icon(Icons.movie_creation_outlined, size: 56, color: Colors.white24),
                const SizedBox(height: 16),
                const Text(
                  'No Approved Playable Titles Yet',
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Approve staged videos in MFlix web Staging Queue to stream them here cleanly over Wi-Fi.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),

        const SizedBox(height: 32),
      ],
    );
  }

  Widget _buildSectionHeader(String title, {IconData? icon, String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: const Color(0xFFE50914)),
                const SizedBox(width: 8),
              ],
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          if (subtitle != null)
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
        ],
      ),
    );
  }

  Widget _buildHeroCarousel() {
    return Column(
      children: [
        SizedBox(
          height: 340,
          child: PageView.builder(
            controller: _heroPageController,
            itemCount: _featured.length,
            onPageChanged: (idx) => setState(() => _heroPageIndex = idx),
            itemBuilder: (context, index) => _buildHeroCard(_featured[index]),
          ),
        ),
        if (_featured.length > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_featured.length, (idx) {
              final active = idx == _heroPageIndex;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: active ? 20 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: active ? const Color(0xFFE50914) : Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }

  Widget _buildHeroCard(dynamic item) {
    final title = item['series_name'] ?? item['title'] ?? 'Featured';
    final overview = item['overview'] ?? '';
    final rating = (item['rating'] as num?)?.toDouble() ?? 0.0;
    final hasEpisodes = item['episodes'] != null && (item['episodes'] as List).isNotEmpty;
    final firstEpisodeId = hasEpisodes ? item['episodes'][0]['id'] : (item['id'] ?? 0);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              _radar.getPosterUrl(firstEpisodeId, type: 'backdrop'),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                color: const Color(0xFF1E2030),
                child: const Center(child: Icon(Icons.movie, size: 64, color: Colors.white24)),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.18),
                    Colors.black.withValues(alpha: 0.45),
                    Colors.black.withValues(alpha: 0.95),
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (rating > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.amber, width: 0.8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.star, size: 12, color: Colors.amber),
                          const SizedBox(width: 4),
                          Text(
                            rating.toStringAsFixed(1),
                            style: const TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (overview.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      overview,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.74),
                        fontSize: 12,
                        height: 1.3,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFE50914),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.play_arrow, size: 20),
                    label: Text(hasEpisodes ? 'Watch Series' : 'Stream Movie', style: const TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      if (hasEpisodes) {
                        final series = _seriesList.firstWhere(
                          (s) => s.seriesName == title,
                          orElse: () => Series.fromJson(item as Map<String, dynamic>),
                        );
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => SeriesDetailScreen(series: series)),
                        ).then((_) => _loadData());
                      } else {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PlayerScreen(
                              movieId: firstEpisodeId,
                              title: title,
                            ),
                          ),
                        ).then((_) => _loadData());
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContinueWatchingShelf() {
    return SizedBox(
      height: 170,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _continueWatching.length,
        itemBuilder: (context, index) {
          final item = _continueWatching[index];
          return Container(
            width: 220,
            margin: const EdgeInsets.only(right: 14),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PlayerScreen(
                      movieId: item.movieId,
                      title: item.title,
                      seriesName: item.seriesName,
                      season: item.season,
                      episode: item.episode,
                      initialPosition: item.position,
                    ),
                  ),
                ).then((_) => _loadData());
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        Image.network(
                          _radar.getPosterUrl(item.movieId, type: 'backdrop'),
                          height: 120,
                          width: 220,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            height: 120,
                            width: 220,
                            color: const Color(0xFF1E2030),
                            child: const Icon(Icons.movie, color: Colors.white24),
                          ),
                        ),
                        Positioned.fill(
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.play_arrow, color: Colors.white, size: 24),
                            ),
                          ),
                        ),
                        LinearProgressIndicator(
                          value: item.progressRatio,
                          backgroundColor: Colors.black45,
                          valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFE50914)),
                          minHeight: 4,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.seriesName != null ? '${item.seriesName} E${item.episode}' : item.title,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPosterPlaceholder(IconData icon) {
    return Container(
      color: const Color(0xFF141827),
      child: Center(child: Icon(icon, size: 30, color: Colors.white24)),
    );
  }

  Widget _buildSeriesGrid() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 0.65,
          crossAxisSpacing: 9,
          mainAxisSpacing: 11,
        ),
        itemCount: _seriesList.length,
        itemBuilder: (context, index) {
          final s = _seriesList[index];
          final firstEp = s.episodes.isNotEmpty ? s.episodes.first : null;
          final typeTag = s.type.toUpperCase();

          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => SeriesDetailScreen(series: s)),
                ).then((_) => _loadData());
              },
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (firstEp != null)
                        Image.network(
                          _radar.getPosterUrl(firstEp.id, type: 'poster'),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _buildPosterPlaceholder(Icons.video_library),
                        )
                      else
                        _buildPosterPlaceholder(Icons.video_library),

                      // Unified Top-Left Glass Pill (zero overlap!)
                      Positioned(
                        top: 5,
                        left: 5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xCC090C16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.7),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                typeTag,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              Text(
                                ' • ${s.episodeCount}',
                                style: const TextStyle(
                                  color: Color(0xFFFB7185),
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Compact Rating Top-Right
                      if (s.rating != null && s.rating! > 0)
                        Positioned(
                          top: 5,
                          right: 5,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.8),
                            decoration: BoxDecoration(
                              color: const Color(0xCC090C16),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Colors.amber.withValues(alpha: 0.45), width: 0.7),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star, size: 8.5, color: Colors.amber),
                                const SizedBox(width: 2),
                                Text(
                                  s.rating!.toStringAsFixed(0),
                                  style: const TextStyle(
                                    color: Colors.amber,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // Borderless Bottom Cinema Scrim Title Inside Poster
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(7, 26, 7, 7),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Color(0xF205070D),
                                Color(0xBA05070D),
                                Color(0x2405070D),
                                Colors.transparent,
                              ],
                              stops: [0.0, 0.48, 0.80, 1.0],
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                s.seriesName,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.15,
                                  shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                '${s.episodeCount} ${s.episodeCount == 1 ? 'Ep' : 'Eps'}${s.year != null ? ' • ${s.year}' : ''}',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMoviesGrid() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 0.65,
          crossAxisSpacing: 9,
          mainAxisSpacing: 11,
        ),
        itemCount: _movies.length,
        itemBuilder: (context, index) {
          final m = _movies[index];
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PlayerScreen(
                      movieId: m.id,
                      title: m.title,
                    ),
                  ),
                ).then((_) => _loadData());
              },
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        _radar.getPosterUrl(m.id, type: 'poster'),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _buildPosterPlaceholder(Icons.movie),
                      ),
                      if (m.year != null)
                        Positioned(
                          top: 5,
                          left: 5,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xCC090C16),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.7),
                            ),
                            child: Text(
                              '${m.year}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      if (m.rating != null && m.rating! > 0)
                        Positioned(
                          top: 5,
                          right: 5,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.8),
                            decoration: BoxDecoration(
                              color: const Color(0xCC090C16),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Colors.amber.withValues(alpha: 0.45), width: 0.7),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star, size: 8.5, color: Colors.amber),
                                const SizedBox(width: 2),
                                Text(
                                  m.rating!.toStringAsFixed(0),
                                  style: const TextStyle(
                                    color: Colors.amber,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(7, 26, 7, 7),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Color(0xF205070D),
                                Color(0xBA05070D),
                                Color(0x2405070D),
                                Colors.transparent,
                              ],
                              stops: [0.0, 0.48, 0.80, 1.0],
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                m.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.15,
                                  shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (m.formattedDuration.isNotEmpty) ...[
                                const SizedBox(height: 1.5),
                                Text(
                                  m.formattedDuration,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSearchResults() {
    final filteredSeries = _seriesList.where((s) {
      return s.seriesName.toLowerCase().contains(_searchQuery) ||
          (s.genres?.toLowerCase().contains(_searchQuery) ?? false);
    }).toList();

    final filteredMovies = _movies.where((m) {
      return m.title.toLowerCase().contains(_searchQuery) ||
          (m.genres?.toLowerCase().contains(_searchQuery) ?? false);
    }).toList();

    final filteredEpisodes = <Map<String, dynamic>>[];
    for (final s in _seriesList) {
      for (final ep in s.episodes) {
        if (ep.title.toLowerCase().contains(_searchQuery) ||
            ep.episodeTitle.toLowerCase().contains(_searchQuery)) {
          filteredEpisodes.add({'series': s, 'episode': ep});
        }
      }
    }

    if (filteredSeries.isEmpty && filteredMovies.isEmpty && filteredEpisodes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off, size: 54, color: Colors.white24),
            const SizedBox(height: 12),
            Text(
              'No matches found for "$_searchQuery"',
              style: const TextStyle(color: Colors.white54, fontSize: 14),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (filteredSeries.isNotEmpty) ...[
          const Text(
            'Series Matches',
            style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...filteredSeries.map((s) => ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: s.episodes.isNotEmpty
                      ? Image.network(
                          _radar.getPosterUrl(s.episodes.first.id, type: 'poster'),
                          width: 44,
                          height: 60,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(Icons.movie, color: Colors.white24),
                        )
                      : const Icon(Icons.movie, color: Colors.white24),
                ),
                title: Text(s.seriesName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                subtitle: Text('${s.episodeCount} episodes', style: const TextStyle(color: Colors.white54)),
                trailing: const Icon(Icons.arrow_forward_ios, color: Colors.white38, size: 14),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => SeriesDetailScreen(series: s)),
                  ).then((_) => _loadData());
                },
              )),
          const SizedBox(height: 16),
        ],
        if (filteredMovies.isNotEmpty) ...[
          const Text(
            'Movie Matches',
            style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...filteredMovies.map((m) => ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    _radar.getPosterUrl(m.id, type: 'poster'),
                    width: 44,
                    height: 60,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.local_movies, color: Colors.white24),
                  ),
                ),
                title: Text(m.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                subtitle: Text(m.year != null ? '${m.year}' : 'Movie', style: const TextStyle(color: Colors.white54)),
                trailing: const Icon(Icons.play_arrow, color: Color(0xFFE50914)),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PlayerScreen(movieId: m.id, title: m.title),
                    ),
                  ).then((_) => _loadData());
                },
              )),
          const SizedBox(height: 16),
        ],
        if (filteredEpisodes.isNotEmpty) ...[
          const Text(
            'Episode Matches',
            style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...filteredEpisodes.map((item) {
            final Series s = item['series'];
            final Episode ep = item['episode'];
            return ListTile(
              leading: const Icon(Icons.play_circle_outline, color: Color(0xFFE50914)),
              title: Text(ep.episodeTitle, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: Text(s.seriesName, style: const TextStyle(color: Colors.white54)),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PlayerScreen(
                      movieId: ep.id,
                      title: ep.title,
                      seriesName: s.seriesName,
                      season: ep.season,
                      episode: ep.episode,
                    ),
                  ),
                ).then((_) => _loadData());
              },
            );
          }),
        ],
      ],
    );
  }
}
