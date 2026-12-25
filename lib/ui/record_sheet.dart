import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../app.dart';
import '../data/models.dart';
import '../data/storage.dart';
import '../i18n.dart';
import '../theme.dart';
import 'widgets.dart';

class RecordSheet extends StatefulWidget {
  final Album album;
  final Photo? photo;
  const RecordSheet({super.key, required this.album, this.photo});

  @override
  State<RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends State<RecordSheet> {
  final AudioRecorder _rec = AudioRecorder();
  final TextEditingController _title = TextEditingController();
  final Stopwatch _watch = Stopwatch();
  StreamSubscription? _amp;
  Timer? _ticker;

  bool _recording = false;
  bool _saving = false;
  bool _denied = false;
  int _ms = 0;
  final List<int> _peaks = [];

  @override
  void dispose() {
    _amp?.cancel();
    _ticker?.cancel();
    _rec.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_recording) {
      await _stopAndSave();
    } else {
      await _start();
    }
  }

  Future<void> _start() async {
    final ok = await _rec.hasPermission();
    if (!ok) {
      setState(() => _denied = true);
      return;
    }
    final tmp = await getTemporaryDirectory();
    final path = p.join(
      tmp.path,
      'rec-${DateTime.now().millisecondsSinceEpoch}.m4a',
    );
    try {
      await _rec.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          numChannels: 1,
          sampleRate: 44100,
        ),
        path: path,
      );
    } catch (_) {
      setState(() => _denied = true);
      return;
    }
    _peaks.clear();
    _watch
      ..reset()
      ..start();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (mounted) setState(() => _ms = _watch.elapsedMilliseconds);
    });
    _amp = _rec.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((a) {
      final v = ((a.current + 50) / 50).clamp(0.0, 1.0);
      if (mounted) setState(() => _peaks.add((v * 255).round()));
    });
    setState(() {
      _recording = true;
      _denied = false;
    });
  }

  Future<void> _stopAndSave() async {
    setState(() => _saving = true);
    _ticker?.cancel();
    _watch.stop();
    await _amp?.cancel();
    String? path;
    try {
      path = await _rec.stop();
    } catch (_) {}
    if (!mounted) return;
    if (path == null) {
      setState(() {
        _saving = false;
        _recording = false;
      });
      return;
    }
    final story = await Storage.buildStory(
      audioPath: path,
      album: widget.album,
      photoId: widget.photo?.id,
      title: _title.text,
      durationMs: _watch.elapsedMilliseconds,
      peaks: Uint8List.fromList(_peaks),
      myName: AppScope.of(context).myName,
    );
    if (!mounted) return;
    if (story == null) {
      setState(() {
        _saving = false;
        _recording = false;
      });
      return;
    }
    Navigator.of(context).pop(story);
  }

  String get _time {
    final s = (_ms / 1000).floor();
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 22,
        right: 22,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 42, height: 4, color: PaperInk.paperEdge),
          const SizedBox(height: 18),
          Text(
            widget.photo == null ? l.t('albumStory') : l.t('photoStory'),
            style: const TextStyle(fontFamily: Fonts.ruqaa, fontSize: 26, color: PaperInk.ink),
          ),
          const SizedBox(height: 18),
          if (_denied) ...[
            const Icon(Icons.mic_off_rounded, color: PaperInk.redPen, size: 34),
            const SizedBox(height: 10),
            Text(
              l.t('micDenied'),
              style: const TextStyle(fontFamily: Fonts.ui, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              l.t('micDeniedHint'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 13,
                height: 1.6,
                color: PaperInk.inkSoft,
              ),
            ),
            const SizedBox(height: 14),
          ],
          // Live level: real amplitude, drawn as a tape while recording.
          SizedBox(
            height: 46,
            child: _peaks.isEmpty
                ? Center(
                    child: Text(
                      l.t('tapToRecord'),
                      style: const TextStyle(
                        fontFamily: Fonts.ui,
                        fontSize: 13,
                        color: PaperInk.inkFaint,
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: _LivePainter(List<int>.from(_peaks)),
                    size: Size.infinite,
                  ),
          ),
          const SizedBox(height: 8),
          Text(
            _time,
            style: const TextStyle(
              fontFamily: Fonts.ui,
              fontSize: 20,
              color: PaperInk.ink,
            ),
          ),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: _saving ? null : _toggle,
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _recording ? PaperInk.redPen : Colors.transparent,
                border: Border.all(color: PaperInk.redPen, width: 2.2),
              ),
              child: Icon(
                _recording ? Icons.stop_rounded : Icons.fiber_manual_record,
                size: 38,
                color: _recording ? PaperInk.printWhite : PaperInk.redPen,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _recording ? l.t('tapToStop') : l.t('record'),
            style: const TextStyle(fontFamily: Fonts.ui, fontSize: 12.5, color: PaperInk.inkSoft),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _title,
            enabled: !_recording,
            decoration: InputDecoration(
              labelText: l.t('storyTitle'),
              hintText: l.t('storyTitleHint'),
              border: const UnderlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _saving
                      ? null
                      : () async {
                          if (_recording) {
                            _ticker?.cancel();
                            await _amp?.cancel();
                            try {
                              await _rec.cancel();
                            } catch (_) {}
                          }
                          if (mounted) Navigator.of(context).pop();
                        },
                  child: Text(l.t('cancel')),
                ),
              ),
              if (_recording)
                Expanded(
                  child: TextButton(
                    onPressed: _saving ? null : _stopAndSave,
                    child: Text(
                      _saving ? l.t('saving') : l.t('save'),
                      style: const TextStyle(color: PaperInk.redPen),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LivePainter extends CustomPainter {
  final List<int> peaks;
  _LivePainter(this.peaks);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = PaperInk.redPen
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final maxBars = (size.width / 5).floor();
    final start = peaks.length > maxBars ? peaks.length - maxBars : 0;
    final shown = peaks.sublist(start);
    final step = size.width / maxBars;
    for (var i = 0; i < shown.length; i++) {
      final v = (shown[i] / 255).clamp(0.0, 1.0);
      final h = (2 + v * (size.height - 4));
      final x = size.width - (shown.length - i) * step;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LivePainter old) => true;
}
