import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../i18n.dart';
import '../theme.dart';

/// Coordinates voice story playback so only one tape plays at a time.
class StoryAudioHub {
  static Future<void> Function()? _activePause;

  static Future<void> claim(Future<void> Function() pauseFn) async {
    final prev = _activePause;
    if (prev != null && !identical(prev, pauseFn)) {
      _activePause = null;
      try {
        await prev();
      } catch (_) {}
    }
    _activePause = pauseFn;
  }

  static void release(Future<void> Function() pauseFn) {
    if (identical(_activePause, pauseFn)) {
      _activePause = null;
    }
  }
}

/// Paper, tape, ink. Nothing on this screen is a Material card.
class Paper extends StatelessWidget {
  final Widget child;
  const Paper({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _PaperPainter(), isComplex: false),
        ),
        child,
      ],
    );
  }
}

class _PaperPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = PaperInk.paper;
    canvas.drawRect(Offset.zero & size, bg);

    final r = math.Random(7);
    final fibre = Paint()
      ..color = PaperInk.paperEdge.withValues(alpha: 0.35)
      ..strokeWidth = 0.7;
    for (var i = 0; i < 160; i++) {
      final x = r.nextDouble() * size.width;
      final y = r.nextDouble() * size.height;
      final len = 4 + r.nextDouble() * 22;
      final dx = (r.nextDouble() - 0.5) * 6;
      canvas.drawLine(Offset(x, y), Offset(x + dx, y + len), fibre);
    }

    final vignette = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 1.1,
        colors: [Colors.transparent, PaperInk.paperDeep.withValues(alpha: 0.55)],
        stops: const [0.55, 1],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, vignette);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A strip of clear tape holding a photo or a label down.
class TapeStrip extends StatelessWidget {
  final double width;
  final double height;
  final double angle;
  const TapeStrip({
    super.key,
    this.width = 74,
    this.height = 22,
    this.angle = -0.06,
  });

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angle,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xFFEFE6CE).withValues(alpha: 0.85),
          border: Border.all(color: const Color(0xFFD9CDAF), width: 0.6),
        ),
      ),
    );
  }
}

/// The rubber stamp on a box: which side of the family it belongs to.
class SideStamp extends StatelessWidget {
  final String side;
  final bool small;
  const SideStamp({super.key, required this.side, this.small = false});

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final label = switch (side) {
      'paternal' => l.t('sidePaternal'),
      'maternal' => l.t('sideMaternal'),
      _ => l.t('sideFamily'),
    };
    final color = switch (side) {
      'paternal' => PaperInk.stampBlue,
      'maternal' => PaperInk.redPen,
      _ => PaperInk.inkSoft,
    };
    return Transform.rotate(
      angle: -0.12,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: small ? 7 : 10,
          vertical: small ? 3 : 5,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: color.withValues(alpha: 0.75), width: 1.2),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: Fonts.ui,
            fontWeight: FontWeight.w600,
            fontSize: small ? 10 : 12,
            letterSpacing: 0.2,
            color: color.withValues(alpha: 0.9),
          ),
        ),
      ),
    );
  }
}

/// A photograph printed on paper.
class PrintFrame extends StatelessWidget {
  final String path;
  final double angle;
  final Widget? footer;
  final Widget? badge;
  final VoidCallback? onTap;
  final String? semanticsLabel;

  const PrintFrame({
    super.key,
    required this.path,
    this.angle = 0,
    this.footer,
    this.badge,
    this.onTap,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
      decoration: BoxDecoration(
        color: PaperInk.printWhite,
        boxShadow: [
          BoxShadow(
            color: PaperInk.ink.withValues(alpha: 0.18),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (c, e, s) => Container(
                    color: PaperInk.paperDeep,
                    alignment: Alignment.center,
                    child: const Icon(Icons.broken_image_outlined,
                        color: PaperInk.inkFaint),
                  ),
                ),
                if (badge != null)
                  PositionedDirectional(
                    top: 6,
                    end: 6,
                    child: badge!,
                  ),
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
              child: footer!,
            )
          else
            const SizedBox(height: 10),
        ],
      ),
    );

    return Semantics(
      button: onTap != null,
      label: semanticsLabel,
      child: GestureDetector(
        onTap: onTap,
        child: Transform.rotate(angle: angle, child: content),
      ),
    );
  }
}

/// A voice story, drawn as a tape: real peaks, lazy-loaded audio player,
/// single-active playback coordination, tap-to-seek scrubbing, and confirmed delete.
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
class InkButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;
  const InkButton({
    super.key,
    required this.label,
    required this.icon,
    this.onTap,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final fg = filled
        ? PaperInk.printWhite
        : (disabled ? PaperInk.inkFaint : PaperInk.redPen);
    final bg = filled
        ? (disabled ? PaperInk.inkFaint : PaperInk.redPen)
        : Colors.transparent;
    final borderColor = disabled ? PaperInk.inkFaint : PaperInk.redPen;

    return Semantics(
      button: true,
      enabled: !disabled,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(3),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: bg,
                border: Border.all(color: borderColor, width: 1.6),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: Fonts.ui,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
