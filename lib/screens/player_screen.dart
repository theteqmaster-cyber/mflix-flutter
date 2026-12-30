import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../services/radar_service.dart';
import '../services/system_service.dart';

class PlayerScreen extends StatefulWidget {
  final int movieId;
  final String title;
  final String? seriesName;
  final int season;
  final int episode;
  final double? initialPosition;

  const PlayerScreen({
    super.key,
    required this.movieId,
    required this.title,
    this.seriesName,
    this.season = 1,
    this.episode = 1,
    this.initialPosition,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _hasError = false;
  String _errorMessage = '';
  bool _isLocalFile = false;
  String _effectiveUrl = '';

  // Controls overlay visibility
  bool _showControls = true;
  Timer? _hideControlsTimer;
  Timer? _progressSyncTimer;

  // Gesture State
  double _brightness = 0.5;
  bool _isShowingBrightnessHud = false;
  Timer? _brightnessHudTimer;

  bool _isScrubbing = false;
  double _scrubOffsetSeconds = 0.0;
  Duration _scrubTargetTime = Duration.zero;

  // Aspect Ratio mode: 0: Contain/Fit, 1: Cover/Zoom, 2: Stretch
  int _aspectRatioMode = 0;
  double _playbackSpeed = 1.0;

  // Ripple feedback for double-tap
  String? _rippleFeedback;
  Timer? _rippleTimer;

  @override
  void initState() {
    super.initState();
    // Enter immersive landscape fullscreen
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemService.setKeepScreenOn(true);

    _initPlayer();
  }

  Future<void> _initPlayer() async {
    try {
      _isLocalFile = false;
      _effectiveUrl = RadarService().getStreamUrl(widget.movieId);
      _controller = VideoPlayerController.networkUrl(
        Uri.parse(_effectiveUrl),
        httpHeaders: {
          'X-MFlix-Token': RadarService().deviceToken ?? '',
          'X-Device-Id': RadarService().deviceId ?? '',
        },
      );

      await _controller!.initialize();

      // Seek to initial position if provided
      if (widget.initialPosition != null && widget.initialPosition! > 5) {
        await _controller!.seekTo(Duration(seconds: widget.initialPosition!.toInt()));
      }

      _controller!.addListener(_onPlayerStateChanged);
      await _controller!.play();

      // Fetch initial brightness
      _brightness = await SystemService.getScreenBrightness();

      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
        _scheduleControlsHide();
      }

      // Sync progress every 5 seconds
      _progressSyncTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        _syncWatchProgress();
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = e.toString();
        });
      }
    }
  }

  void _onPlayerStateChanged() {
    if (mounted) setState(() {});
  }

  void _syncWatchProgress() {
    if (_controller == null || !_isInitialized) return;
    final pos = _controller!.value.position.inSeconds.toDouble();
    final dur = _controller!.value.duration.inSeconds.toDouble();
    if (pos > 0 && dur > 0) {
      RadarService().syncProgress(
        movieId: widget.movieId,
        position: pos,
        duration: dur,
      );
    }
  }

  void _scheduleControlsHide() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _controller?.value.isPlaying == true) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) {
      _scheduleControlsHide();
    }
  }

  void _handleDoubleTap(TapDownDetails details, BoxConstraints constraints) {
    final x = details.localPosition.dx;
    final width = constraints.maxWidth;
    if (_controller == null || !_isInitialized) return;

    final currentPos = _controller!.value.position;
    final totalDuration = _controller!.value.duration;

    if (x < width * 0.4) {
      // Rewind 10s
      final target = currentPos - const Duration(seconds: 10);
      _controller!.seekTo(target < Duration.zero ? Duration.zero : target);
      _showRippleFeedback('-10s');
    } else if (x > width * 0.6) {
      // Forward 10s
      final target = currentPos + const Duration(seconds: 10);
      _controller!.seekTo(target > totalDuration ? totalDuration : target);
      _showRippleFeedback('+10s');
    } else {
      // Center tap -> toggle play/pause
      if (_controller!.value.isPlaying) {
        _controller!.pause();
      } else {
        _controller!.play();
      }
    }
  }

  void _showRippleFeedback(String text) {
    _rippleTimer?.cancel();
    setState(() {
      _rippleFeedback = text;
    });
    _rippleTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _rippleFeedback = null);
    });
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details, BoxConstraints constraints) {
    // Left side vertical drag: Screen Brightness
    final delta = -details.primaryDelta! / constraints.maxHeight;
    _brightness = (_brightness + delta).clamp(0.05, 1.0);
    SystemService.setScreenBrightness(_brightness);

    _brightnessHudTimer?.cancel();
    setState(() {
      _isShowingBrightnessHud = true;
    });
    _brightnessHudTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _isShowingBrightnessHud = false);
    });
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    if (_controller == null || !_isInitialized) return;
    _isScrubbing = true;
    _scrubOffsetSeconds = 0.0;
    _scrubTargetTime = _controller!.value.position;
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details, BoxConstraints constraints) {
    if (!_isScrubbing || _controller == null) return;
    // Scrub sensitivity: 1 full width swipe = +/- 90 seconds
    final ratio = details.primaryDelta! / constraints.maxWidth;
    _scrubOffsetSeconds += ratio * 90;

    final current = _controller!.value.position.inSeconds;
    final total = _controller!.value.duration.inSeconds;
    final targetSec = (current + _scrubOffsetSeconds).clamp(0, total.toDouble()).toInt();

    setState(() {
      _scrubTargetTime = Duration(seconds: targetSec);
    });
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (!_isScrubbing || _controller == null) return;
    _isScrubbing = false;
    _controller!.seekTo(_scrubTargetTime);
    setState(() {});
    _scheduleControlsHide();
  }

  void _cyclePlaybackSpeed() {
    final speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    final nextIdx = (speeds.indexOf(_playbackSpeed) + 1) % speeds.length;
    final newSpeed = speeds[nextIdx];
    _controller?.setPlaybackSpeed(newSpeed);
    setState(() {
      _playbackSpeed = newSpeed;
    });
  }

  void _cycleAspectRatio() {
    setState(() {
      _aspectRatioMode = (_aspectRatioMode + 1) % 3;
    });
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    final seconds = d.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _syncWatchProgress();
    _hideControlsTimer?.cancel();
    _progressSyncTimer?.cancel();
    _brightnessHudTimer?.cancel();
    _rippleTimer?.cancel();

    _controller?.removeListener(_onPlayerStateChanged);
    _controller?.dispose();

    SystemService.setKeepScreenOn(false);
    SystemService.setScreenBrightness(-1.0); // Reset to system brightness

    // Restore portrait orientations and system bars
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (_hasError) {
            return _buildErrorView();
          }

          if (!_isInitialized || _controller == null) {
            return _buildLoadingView();
          }

          final videoSize = _controller!.value.size;
          final videoAspect = videoSize.width > 0 && videoSize.height > 0
              ? videoSize.width / videoSize.height
              : (16 / 9);

          Widget videoWidget = VideoPlayer(_controller!);

          if (_aspectRatioMode == 0) {
            // Fit / Contain
            videoWidget = Center(
              child: AspectRatio(
                aspectRatio: videoAspect,
                child: videoWidget,
              ),
            );
          } else if (_aspectRatioMode == 1) {
            // Zoom / Cover (21:9 crop)
            videoWidget = SizedBox.expand(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: videoSize.width,
                  height: videoSize.height,
                  child: videoWidget,
                ),
              ),
            );
          } else {
            // Stretch
            videoWidget = SizedBox.expand(
              child: FittedBox(
                fit: BoxFit.fill,
                child: SizedBox(
                  width: videoSize.width,
                  height: videoSize.height,
                  child: videoWidget,
                ),
              ),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              // Main Video Surface
              videoWidget,

              // Gesture Detector Layer
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTapDown: (details) => _handleDoubleTap(details, constraints),
                onVerticalDragUpdate: (details) => _handleVerticalDragUpdate(details, constraints),
                onHorizontalDragStart: _handleHorizontalDragStart,
                onHorizontalDragUpdate: (details) => _handleHorizontalDragUpdate(details, constraints),
                onHorizontalDragEnd: _handleHorizontalDragEnd,
                child: Container(color: Colors.transparent),
              ),

              // Ripple Skip Feedback overlay
              if (_rippleFeedback != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      _rippleFeedback!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ),

              // Brightness HUD
              if (_isShowingBrightnessHud)
                Positioned(
                  left: 32,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.brightness_6, color: Colors.amberAccent, size: 24),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 120,
                            width: 8,
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: LinearProgressIndicator(
                                value: _brightness,
                                backgroundColor: Colors.white24,
                                valueColor: const AlwaysStoppedAnimation<Color>(Colors.amberAccent),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '${(_brightness * 100).toInt()}%',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Scrub Target HUD
              if (_isScrubbing)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE50914)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatDuration(_scrubTargetTime),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_scrubOffsetSeconds >= 0 ? "+" : ""}${_scrubOffsetSeconds.toInt()}s',
                          style: TextStyle(
                            color: _scrubOffsetSeconds >= 0 ? Colors.greenAccent : Colors.redAccent,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // Cinema Controls Overlay
              AnimatedOpacity(
                opacity: _showControls ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 250),
                child: IgnorePointer(
                  ignoring: !_showControls,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.7),
                          Colors.transparent,
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.85),
                        ],
                        stops: const [0.0, 0.25, 0.75, 1.0],
                      ),
                    ),
                    child: SafeArea(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _buildTopBar(),
                          _buildCenterControls(),
                          _buildBottomBar(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 22),
            onPressed: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.seriesName != null && widget.seriesName!.isNotEmpty)
                  Text(
                    '${widget.seriesName} • S${widget.season} E${widget.episode}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                Text(
                  widget.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          // Storage badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _isLocalFile ? Colors.green.withValues(alpha: 0.2) : Colors.red.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: _isLocalFile ? Colors.greenAccent : Colors.redAccent,
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isLocalFile ? Icons.offline_pin : Icons.wifi_tethering,
                  size: 13,
                  color: _isLocalFile ? Colors.greenAccent : Colors.redAccent,
                ),
                const SizedBox(width: 4),
                Text(
                  _isLocalFile ? 'SMART CACHE' : 'LAN DIRECT',
                  style: TextStyle(
                    color: _isLocalFile ? Colors.greenAccent : Colors.redAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Open in External Player button (VLC / MX Player)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white38),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.open_in_new, size: 16, color: Colors.orangeAccent),
            label: const Text(
              'External (VLC)',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
            onPressed: () {
              SystemService.openInExternalPlayer(
                url: _effectiveUrl,
                title: widget.title,
                isLocal: _isLocalFile,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCenterControls() {
    final isPlaying = _controller?.value.isPlaying == true;
    final isBuffering = _controller?.value.isBuffering == true;

    return Center(
      child: isBuffering
          ? const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFE50914)),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  iconSize: 42,
                  icon: const Icon(Icons.replay_10, color: Colors.white),
                  onPressed: () {
                    final target = _controller!.value.position - const Duration(seconds: 10);
                    _controller!.seekTo(target < Duration.zero ? Duration.zero : target);
                    _scheduleControlsHide();
                  },
                ),
                const SizedBox(width: 32),
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFE50914).withValues(alpha: 0.9),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFE50914).withValues(alpha: 0.4),
                        blurRadius: 16,
                        spreadRadius: 2,
                      )
                    ],
                  ),
                  child: IconButton(
                    iconSize: 52,
                    icon: Icon(
                      isPlaying ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                    ),
                    onPressed: () {
                      if (isPlaying) {
                        _controller!.pause();
                      } else {
                        _controller!.play();
                      }
                      _scheduleControlsHide();
                    },
                  ),
                ),
                const SizedBox(width: 32),
                IconButton(
                  iconSize: 42,
                  icon: const Icon(Icons.forward_10, color: Colors.white),
                  onPressed: () {
                    final target = _controller!.value.position + const Duration(seconds: 10);
                    _controller!.seekTo(target);
                    _scheduleControlsHide();
                  },
                ),
              ],
            ),
    );
  }

  Widget _buildBottomBar() {
    final pos = _controller?.value.position ?? Duration.zero;
    final dur = _controller?.value.duration ?? Duration.zero;
    final maxSec = dur.inSeconds > 0 ? dur.inSeconds.toDouble() : 1.0;
    final curSec = pos.inSeconds.toDouble().clamp(0.0, maxSec);

    final aspectLabels = ['Fit', 'Zoom', 'Stretch'];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Seek Bar
          Row(
            children: [
              Text(
                _formatDuration(pos),
                style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3.5,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                    activeTrackColor: const Color(0xFFE50914),
                    inactiveTrackColor: Colors.white24,
                    thumbColor: const Color(0xFFE50914),
                    overlayColor: const Color(0xFFE50914).withValues(alpha: 0.3),
                  ),
                  child: Slider(
                    value: curSec,
                    min: 0.0,
                    max: maxSec,
                    onChanged: (val) {
                      _controller?.seekTo(Duration(seconds: val.toInt()));
                    },
                    onChangeEnd: (val) {
                      _scheduleControlsHide();
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _formatDuration(dur),
                style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          // Actions bar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  TextButton.icon(
                    onPressed: _cyclePlaybackSpeed,
                    icon: const Icon(Icons.speed, size: 16, color: Colors.white70),
                    label: Text(
                      '${_playbackSpeed}x',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _cycleAspectRatio,
                    icon: const Icon(Icons.aspect_ratio, size: 16, color: Colors.white70),
                    label: Text(
                      aspectLabels[_aspectRatioMode],
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              Text(
                _isLocalFile ? '⚡ Local Flash Playback (0ms lag)' : '📡 Smart LAN Range Buffer',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingView() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFE50914)),
          ),
          const SizedBox(height: 16),
          Text(
            'Buffering ${widget.title}...',
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent, size: 54),
            const SizedBox(height: 16),
            const Text(
              'Playback Encountered an Error',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
              textAlign: TextAlign.center,
              maxLines: 3,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white12,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                  onPressed: () {
                    setState(() {
                      _hasError = false;
                      _isInitialized = false;
                    });
                    _initPlayer();
                  },
                ),
                const SizedBox(width: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE50914),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open in VLC'),
                  onPressed: () {
                    SystemService.openInExternalPlayer(
                      url: _effectiveUrl,
                      title: widget.title,
                      isLocal: _isLocalFile,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

