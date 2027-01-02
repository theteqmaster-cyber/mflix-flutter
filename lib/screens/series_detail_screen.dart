import 'package:flutter/material.dart';
import '../models/media_item.dart';
import '../services/radar_service.dart';
import '../services/system_service.dart';
import 'player_screen.dart';

class SeriesDetailScreen extends StatefulWidget {
  final Series series;

  const SeriesDetailScreen({super.key, required this.series});

  @override
  State<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends State<SeriesDetailScreen> {
  late int _selectedSeason;

  @override
  void initState() {
    super.initState();
    final seasons = widget.series.seasons;
    _selectedSeason = seasons.isNotEmpty ? seasons.first : 1;
  }

  void _playEpisode(Episode ep, List<Episode> seasonEpisodes) {
    final idx = seasonEpisodes.indexWhere((e) => e.id == ep.id);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          movieId: ep.id,
          title: ep.title,
          seriesName: widget.series.seriesName,
          season: ep.season,
          episode: ep.episode,
          playlist: seasonEpisodes,
          playlistIndex: idx >= 0 ? idx : 0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final seasons = widget.series.seasons;
    final seasonEpisodes = widget.series.episodesForSeason(_selectedSeason);
    final firstEpisode = widget.series.episodes.isNotEmpty ? widget.series.episodes.first : null;

    return Scaffold(
      backgroundColor: const Color(0xFF0F1018),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: const Color(0xFF0F1018),
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
              onPressed: () => Navigator.of(context).pop(),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (firstEpisode != null)
                    Image.network(
                      RadarService().getPosterUrl(firstEpisode.id, type: 'backdrop'),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: const Color(0xFF1E2030),
                        child: const Center(
                          child: Icon(Icons.movie, size: 64, color: Colors.white24),
                        ),
                      ),
                    )
                  else
                    Container(
                      color: const Color(0xFF1E2030),
                      child: const Center(
                        child: Icon(Icons.movie, size: 64, color: Colors.white24),
                      ),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.3),
                          Colors.transparent,
                          const Color(0xFF0F1018),
                        ],
                        stops: const [0.0, 0.5, 1.0],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.series.seriesName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (widget.series.rating != null && widget.series.rating! > 0) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.amber, width: 0.8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star, size: 12, color: Colors.amber),
                              const SizedBox(width: 4),
                              Text(
                                widget.series.rating!.toStringAsFixed(1),
                                style: const TextStyle(
                                  color: Colors.amber,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (widget.series.year != null) ...[
                        Text(
                          '${widget.series.year}',
                          style: const TextStyle(color: Colors.white60, fontSize: 13),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE50914).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${widget.series.episodeCount} EPISODES',
                          style: const TextStyle(
                            color: Color(0xFFE50914),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (widget.series.overview != null && widget.series.overview!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      widget.series.overview!,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 13,
                        height: 1.4,
                      ),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 20),

                  if (firstEpisode != null)
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE50914),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.play_arrow, size: 26),
                        label: Text(
                          'Stream ${firstEpisode.episodeTitle}',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        onPressed: () => _playEpisode(firstEpisode, seasonEpisodes.isNotEmpty ? seasonEpisodes : widget.series.episodes),
                      ),
                    ),
                  const SizedBox(height: 24),

                  if (seasons.length > 1) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: seasons.map((s) {
                          final isSelected = s == _selectedSeason;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text('Season $s'),
                              selected: isSelected,
                              onSelected: (_) => setState(() => _selectedSeason = s),
                              selectedColor: const Color(0xFFE50914),
                              backgroundColor: const Color(0xFF1E2030),
                              labelStyle: TextStyle(
                                color: isSelected ? Colors.white : Colors.white70,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  const Text(
                    'Episodes',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),

          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final ep = seasonEpisodes[index];

                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF161824),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Image.network(
                            RadarService().getPosterUrl(ep.id, type: 'poster'),
                            width: 54,
                            height: 72,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              width: 54,
                              height: 72,
                              color: Colors.white12,
                              child: const Icon(Icons.movie, color: Colors.white24),
                            ),
                          ),
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(4),
                            child: const Icon(Icons.play_arrow, size: 20, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    title: Text(
                      ep.episodeTitle,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        [
                          'S${ep.season.toString().padLeft(2, '0')}E${ep.episode.toString().padLeft(2, '0')}',
                          if (ep.formattedDuration.isNotEmpty) ep.formattedDuration,
                          if (ep.formattedSize.isNotEmpty) ep.formattedSize,
                        ].join(' • '),
                        style: const TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.open_in_new, color: Colors.orangeAccent, size: 20),
                      tooltip: 'Open in VLC / External Player',
                      onPressed: () async {
                        await SystemService.openInExternalPlayer(
                          url: RadarService().getStreamUrl(ep.id),
                          title: ep.title,
                          isLocal: false,
                        );
                      },
                    ),
                    onTap: () => _playEpisode(ep, seasonEpisodes),
                  ),
                );
              },
              childCount: seasonEpisodes.length,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}
