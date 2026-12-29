part of 'widgets.dart';

class StoryTape extends StatefulWidget {
  final Story story;
  final String? deleteLabel;
  final VoidCallback? onDelete;
  const StoryTape({
    super.key,
    required this.story,
    this.onDelete,
    this.deleteLabel,
  });

  @override
  State<StoryTape> createState() => _StoryTapeState();
}

class _StoryTapeState extends State<StoryTape> {
  AudioPlayer? _player;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;
  bool _loaded = false;
  bool _loading = false;
  bool _playing = false;
  Duration _pos = Duration.zero;
  Duration _total = Duration.zero;
  bool _failed = false;

  Future<void> _pauseFromHub() async {
    final p = _player;
    if (p != null) {
      try {
        await p.pause();
      } catch (_) {}
    }
    if (mounted) {
      setState(() => _playing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _total = Duration(milliseconds: widget.story.durationMs);
  }

  @override
  void didUpdateWidget(covariant StoryTape oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story.id != widget.story.id ||
        oldWidget.story.audioRelPath != widget.story.audioRelPath) {
      _teardownPlayer();
      _pos = Duration.zero;
      _total = Duration(milliseconds: widget.story.durationMs);
      _failed = false;
      _playing = false;
    }
  }

  void _teardownPlayer() {
    StoryAudioHub.release(_pauseFromHub);
    _posSub?.cancel();
    _posSub = null;
    _stateSub?.cancel();
    _stateSub = null;
    final p = _player;
    _player = null;
    _loaded = false;
    _loading = false;
    if (p != null) {
      unawaited(p.dispose());
    }
  }

  Future<bool> _ensureLoaded() async {
    if (_loaded && _player != null) return true;
    if (_loading) return false;
    _loading = true;
    try {
      final path = await Db.abs(widget.story.audioRelPath);
      if (!File(path).existsSync()) {
        if (mounted) setState(() => _failed = true);
        return false;
      }
      final player = AudioPlayer();
      _player = player;
      final d = await player.setFilePath(path);
      if (!mounted) {
        await player.dispose();
        _player = null;
        return false;
      }
      _posSub = player.positionStream.listen((p) {
        if (mounted) setState(() => _pos = p);
      });
      _stateSub = player.playerStateStream.listen((s) {
        if (!mounted) return;
        final isPlaying =
            s.playing && s.processingState != ProcessingState.completed;
        setState(() => _playing = isPlaying);
        if (s.processingState == ProcessingState.completed) {
          StoryAudioHub.release(_pauseFromHub);
          unawaited(player.seek(Duration.zero));
          unawaited(player.pause());
        }
      });
      setState(() {
        _total = d ?? Duration(milliseconds: widget.story.durationMs);
        _loaded = true;
        _failed = false;
      });
      return true;
    } catch (_) {
      _teardownPlayer();
      if (mounted) setState(() => _failed = true);
      return false;
    } finally {
      _loading = false;
    }
  }

  Future<void> _togglePlay() async {
    if (_failed) return;
    if (_playing) {
      await _player?.pause();
      StoryAudioHub.release(_pauseFromHub);
      return;
    }
    final ok = await _ensureLoaded();
    if (!ok || !mounted) return;
    await StoryAudioHub.claim(_pauseFromHub);
    try {
      await _player?.play();
    } catch (_) {
      StoryAudioHub.release(_pauseFromHub);
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _seekToFraction(double fraction) async {
    if (_failed) return;
    final clamped = fraction.clamp(0.0, 1.0);
    final totalMs =
        _total.inMilliseconds > 0 ? _total.inMilliseconds : widget.story.durationMs;
    if (totalMs <= 0) return;
    final target = Duration(milliseconds: (totalMs * clamped).round());
    setState(() => _pos = target);
    final ok = await _ensureLoaded();
    if (!ok || !mounted) return;
    try {
      await _player?.seek(target);
    } catch (_) {}
  }

  Future<void> _confirmDelete() async {
    final onDelete = widget.onDelete;
    if (onDelete == null) return;
    final l = LocaleScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaperInk.paper,
        title: Text(l.t('deleteStory')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              l.t('delete'),
              style: const TextStyle(color: PaperInk.redPen),
            ),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      _teardownPlayer();
      onDelete();
    }
  }

  @override
  void dispose() {
    _teardownPlayer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final story = widget.story;
    final totalMs =
        _total.inMilliseconds > 0 ? _total.inMilliseconds : story.durationMs;
    final progress =
        totalMs <= 0 ? 0.0 : (_pos.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final hasTitle = story.title != null && story.title!.trim().isNotEmpty;
    final hasRecorder =
        story.recordedBy != null && story.recordedBy!.trim().isNotEmpty;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
      decoration: BoxDecoration(
        color: PaperInk.paperDeep.withValues(alpha: 0.55),
        border: Border.all(color: PaperInk.paperEdge),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            enabled: !_failed,
            label: _failed
                ? l.t('audioMissing')
                : (_playing ? l.t('pause') : l.t('play')),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _failed ? null : _togglePlay,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _failed ? PaperInk.inkFaint : PaperInk.redPen,
                    width: 1.6,
                  ),
                ),
                child: Icon(
                  _failed
                      ? Icons.error_outline_rounded
                      : (_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  color: _failed ? PaperInk.inkFaint : PaperInk.redPen,
                  size: 26,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasTitle
                      ? story.title!
                      : (hasRecorder
                          ? '${l.t('addedBy')} ${story.recordedBy}'
                          : l.t('albumStory')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: Fonts.naskh,
                    fontSize: 16,
                    color: PaperInk.ink,
                  ),
                ),
                if (hasTitle && hasRecorder) ...[
                  const SizedBox(height: 1),
                  Text(
                    '${l.t('addedBy')} ${story.recordedBy}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontSize: 11.5,
                      color: PaperInk.inkFaint,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                if (_failed)
                  Text(
                    l.t('audioMissing'),
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontSize: 12,
                      color: PaperInk.redPen,
                    ),
                  )
                else
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final w = constraints.maxWidth;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) {
                            if (w > 0) _seekToFraction(d.localPosition.dx / w);
                          },
                          onHorizontalDragUpdate: (d) {
                            if (w > 0) _seekToFraction(d.localPosition.dx / w);
                          },
                          child: SizedBox(
                            height: 28,
                            child: CustomPaint(
                              painter: _PeaksPainter(story.peaks, progress),
                              size: Size.infinite,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  _playing || _pos > Duration.zero
                      ? '${_fmt(_pos.inMilliseconds)} / ${_fmt(totalMs)}'
                      : _fmt(totalMs),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 11,
                    color: PaperInk.inkFaint,
                  ),
                ),
              ],
            ),
          ),
          if (widget.onDelete != null)
            IconButton(
              tooltip: widget.deleteLabel ?? l.t('delete'),
              onPressed: _confirmDelete,
              icon: const Icon(Icons.close_rounded,
                  size: 20, color: PaperInk.inkFaint),
            ),
        ],
      ),
    );
  }

  static String _fmt(int ms) {
    final s = (ms / 1000).round();
    final m = s ~/ 60;
    final r = s % 60;
    return '$m:${r.toString().padLeft(2, '0')}';
  }
}

class _PeaksPainter extends CustomPainter {
  final List<int>? peaks;
  final double progress;
  _PeaksPainter(this.peaks, this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final data = peaks;
    final paint = Paint()..strokeWidth = 2.4;
    final paintDone = Paint()
      ..strokeWidth = 2.4
      ..color = PaperInk.redPen;
    paint.color = PaperInk.inkFaint.withValues(alpha: 0.55);

    if (data == null || data.isEmpty) {
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        Paint()
          ..color = PaperInk.inkFaint.withValues(alpha: 0.35)
          ..strokeWidth = 1.4,
      );
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width * progress, size.height / 2),
        Paint()
          ..color = PaperInk.redPen
          ..strokeWidth = 1.8,
      );
      return;
    }

    final bars = math.min(data.length, (size.width / 4).floor());
    if (bars <= 0) return;
    final step = size.width / bars;
    for (var i = 0; i < bars; i++) {
      final idx = (i * data.length / bars).floor();
      final v = (data[idx] / 255).clamp(0.0, 1.0);
      final h = math.max(2.0, v * size.height);
      final x = i * step + step / 2;
      final done = (i / bars) <= progress;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        done ? paintDone : paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PeaksPainter old) =>
      old.progress != progress || old.peaks != peaks;
}

/// A red-pen outlined button, used for the main actions.
