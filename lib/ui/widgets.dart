import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../i18n.dart';
import '../theme.dart';

part 'story_tape.dart';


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
