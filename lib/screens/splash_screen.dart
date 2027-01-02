import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../services/radar_service.dart';
import '../services/splash_cache_service.dart';
import 'home_screen.dart';
import 'pair_screen.dart';

/// Canvas-0% Pure-Art Living Poster Mosaic Curtain Intro for MFlix Mobile APK.
/// Renders 4 tilted, freshly shuffled rows of real cached library posters gliding
/// behind ultra-transparent curtains (zero center box/text clutter), then parts
/// the curtains smoothly into HomeScreen.
class SplashScreen extends StatefulWidget {
  final bool autoNavigate;

  const SplashScreen({super.key, this.autoNavigate = true});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _marqueeCtrl;
  late final AnimationController _curtainCtrl;
  late final Animation<double> _curtainSlide;
  late final Animation<double> _mosaicFade;

  List<List<File>> _posterRows = const [];
  bool _hasPosters = false;
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();
    _marqueeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    )..repeat();

    _curtainCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 580),
    );
    _curtainSlide = CurvedAnimation(
      parent: _curtainCtrl,
      curve: Curves.easeInOutCubic,
    );
    _mosaicFade = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _curtainCtrl,
        curve: const Interval(0.25, 1.0, curve: Curves.easeOut),
      ),
    );

    _loadRandomMosaicAndBootstrap();
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _marqueeCtrl.dispose();
    _curtainCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRandomMosaicAndBootstrap() async {
    final start = DateTime.now();

    // 1. Load locally cached real posters immediately (freshly randomized every open!)
    final cached = await SplashCacheService().getShuffledLocalPosters();
    if (mounted && cached.isNotEmpty) {
      final rng = Random();
      final rows = <List<File>>[];
      for (int r = 0; r < 4; r++) {
        final pool = List<File>.from(cached)..shuffle(rng);
        while (pool.length < 8) {
          pool.addAll(cached);
        }
        rows.add(pool.take(10).toList());
      }
      setState(() {
        _posterRows = rows;
        _hasPosters = true;
      });
    }

    if (!widget.autoNavigate) return;

    // 2. Discover local gateway in parallel while the user enjoys the moving art
    final radar = RadarService();
    await radar.init();
    if (!mounted) return;

    final minHoldMs = _hasPosters ? 1250 : 900;
    final elapsed = DateTime.now().difference(start).inMilliseconds;
    final remaining = (minHoldMs - elapsed).clamp(0, minHoldMs);

    _navTimer = Timer(Duration(milliseconds: remaining), () async {
      if (!mounted) return;
      await _curtainCtrl.forward();
      if (!mounted) return;
      final next = (radar.deviceToken != null && radar.deviceToken!.isNotEmpty)
          ? const HomeScreen()
          : const PairScreen();
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          pageBuilder: (_, _, _) => next,
          transitionDuration: const Duration(milliseconds: 280),
          transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
        ),
      );
    });
  }

  Widget _buildPosterRow(List<File> tiles, int rowIndex) {
    const double tileW = 104;
    const double tileH = 156;
    const double gap = 10;
    final double loopWidth = tiles.length * (tileW + gap);
    final bool moveRight = rowIndex.isOdd;
    final double speedMult = 1.0 + (rowIndex % 2) * 0.14;

    return AnimatedBuilder(
      animation: _marqueeCtrl,
      builder: (context, child) {
        final progress = (_marqueeCtrl.value * speedMult) % 1.0;
        final dx = moveRight ? (-loopWidth + progress * loopWidth) : (-progress * loopWidth);
        return Transform.translate(
          offset: Offset(dx, 0),
          child: child,
        );
      },
      child: OverflowBox(
        maxWidth: double.infinity,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int dup = 0; dup < 2; dup++)
              for (final file in tiles)
                Container(
                  width: tileW,
                  height: tileH,
                  margin: const EdgeInsets.only(right: gap),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    color: const Color(0xFF111827),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      file,
                      fit: BoxFit.cover,
                      cacheWidth: 260,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;

    return Scaffold(
      backgroundColor: const Color(0xFF06080F),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_hasPosters)
            // Pure-art 4-row tilted randomized living poster mosaic
            AnimatedBuilder(
              animation: _curtainCtrl,
              builder: (context, child) {
                final scale = 1.12 + (_curtainSlide.value * 0.12);
                return Opacity(
                  opacity: (_mosaicFade.value * 0.94).clamp(0.0, 1.0),
                  child: Transform.rotate(
                    angle: -0.12 * (1.0 - _curtainSlide.value * 0.5),
                    child: Transform.scale(
                      scale: scale,
                      child: child,
                    ),
                  ),
                );
              },
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < _posterRows.length; i++) ...[
                    SizedBox(
                      height: 156,
                      width: double.infinity,
                      child: _buildPosterRow(_posterRows[i], i),
                    ),
                    if (i < _posterRows.length - 1) const SizedBox(height: 10),
                  ],
                ],
              ),
            )
          else
            // Minimal first-launch fallback before first catalog sync caches posters
            Center(
              child: Image.asset(
                'assets/images/logo.png',
                width: 72,
                height: 72,
                fit: BoxFit.contain,
              ),
            ),

          // Ultra-transparent minimal-blur curtains that part smoothly left & right
          if (_hasPosters)
            AnimatedBuilder(
              animation: _curtainSlide,
              builder: (context, _) {
                final offset = _curtainSlide.value * (screenW * 0.54);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: -offset,
                      width: screenW * 0.5,
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 1.8, sigmaY: 1.8),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  const Color(0xFF06080F).withValues(alpha: 0.34),
                                  const Color(0xFF06080F).withValues(alpha: 0.08),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: -offset,
                      width: screenW * 0.5,
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 1.8, sigmaY: 1.8),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerRight,
                                end: Alignment.centerLeft,
                                colors: [
                                  const Color(0xFF06080F).withValues(alpha: 0.34),
                                  const Color(0xFF06080F).withValues(alpha: 0.08),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),

          // Soft edge-only vignette keeping center crystal clear
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _mosaicFade,
              builder: (_, _) => Opacity(
                opacity: _mosaicFade.value,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 0.95,
                      colors: [
                        Colors.transparent,
                        const Color(0xFF06080F).withValues(alpha: 0.42),
                      ],
                      stops: const [0.42, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
