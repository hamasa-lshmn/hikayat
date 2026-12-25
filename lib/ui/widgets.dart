import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../i18n.dart';
import '../theme.dart';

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
  final VoidCallback? onTap;
  const PrintFrame({
    super.key,
    required this.path,
    this.angle = 0,
    this.footer,
    this.onTap,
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
            child: Image.file(
              File(path),
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              errorBuilder: (c, e, s) => Container(
                color: PaperInk.paperDeep,
                alignment: Alignment.center,
                child: const Icon(Icons.broken_image_outlined, color: PaperInk.inkFaint),
              ),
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

    return GestureDetector(
      onTap: onTap,
      child: Transform.rotate(angle: angle, child: content),
    );
  }
}

/// A voice story, drawn as a tape: real peaks, real position.
class StoryTape extends StatefulWidget {
  final Story story;
  final String? deleteLabel;
  final VoidCallback? onDelete;
  const StoryTape({super.key, required this.story, this.onDelete, this.deleteLabel});

  @override
  State<StoryTape> createState() => _StoryTapeState();
}

class _StoryTapeState extends State<StoryTape> {
  late final AudioPlayer _player = AudioPlayer();
  bool _playing = false;
  Duration _pos = Duration.zero;
  Duration _total = Duration.zero;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final path = await _abs();
      final d = await _player.setFilePath(path);
      if (mounted) setState(() => _total = d ?? Duration(milliseconds: widget.story.durationMs));
      _player.positionStream.listen((p) {
        if (mounted) setState(() => _pos = p);
      });
      _player.playerStateStream.listen((s) {
        if (!mounted) return;
        setState(() => _playing = s.playing && s.processingState != ProcessingState.completed);
        if (s.processingState == ProcessingState.completed) {
          _player.seek(Duration.zero);
          _player.pause();
        }
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<String> _abs() => Db.abs(widget.story.audioRelPath);

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final story = widget.story;
    final totalMs = _total.inMilliseconds > 0 ? _total.inMilliseconds : story.durationMs;
    final progress = totalMs <= 0 ? 0.0 : (_pos.inMilliseconds / totalMs).clamp(0.0, 1.0);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
      decoration: BoxDecoration(
        color: PaperInk.paperDeep.withValues(alpha: 0.55),
        border: Border.all(color: PaperInk.paperEdge),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: _failed
                ? null
                : () async {
                    if (_playing) {
                      await _player.pause();
                    } else {
                      await _player.play();
                    }
                  },
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: PaperInk.redPen, width: 1.6),
              ),
              child: Icon(
                _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: PaperInk.redPen,
                size: 26,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  story.title?.isNotEmpty == true
                      ? story.title!
                      : (story.recordedBy == null
                          ? l.t('albumStory')
                          : '${l.t('addedBy')} ${story.recordedBy}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: Fonts.naskh,
                    fontSize: 16,
                    color: PaperInk.ink,
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 26,
                  child: CustomPaint(
                    painter: _PeaksPainter(story.peaks, progress),
                    size: Size.infinite,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _fmt(totalMs),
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
              tooltip: widget.deleteLabel,
              onPressed: widget.onDelete,
              icon: const Icon(Icons.close_rounded, size: 18, color: PaperInk.inkFaint),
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
    final data = peaks;
    final paint = Paint()..strokeWidth = 2.4;
    final paintDone = Paint()
      ..strokeWidth = 2.4
      ..color = PaperInk.redPen;
    paint.color = PaperInk.inkFaint.withValues(alpha: 0.55);

    if (data == null || data.isEmpty) {
      // No peaks stored (imported without them): a straight tape line.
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

/// A red-pen outlined button, used for the two main actions.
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: filled ? PaperInk.redPen : Colors.transparent,
            border: Border.all(color: PaperInk.redPen, width: 1.6),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: filled ? PaperInk.printWhite : PaperInk.redPen),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontFamily: Fonts.ui,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  color: filled ? PaperInk.printWhite : PaperInk.redPen,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
