import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../app.dart';
import '../data/models.dart';
import '../data/storage.dart';
import '../i18n.dart';
import '../theme.dart';
import 'widgets.dart';

part 'record/record_view.dart';


enum _RecordPhase { idle, recording, review, saving }

class RecordSheet extends StatefulWidget {
  final Album album;
  final Photo? photo;
  const RecordSheet({super.key, required this.album, this.photo});

  @override
  State<RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends State<RecordSheet> {
  static const int _minDurationMs = 500;

  final AudioRecorder _rec = AudioRecorder();
  final TextEditingController _title = TextEditingController();
  final Stopwatch _watch = Stopwatch();
  StreamSubscription<Amplitude>? _amp;
  Timer? _ticker;

  AudioPlayer? _previewPlayer;
  StreamSubscription<PlayerState>? _previewSub;
  bool _previewPlaying = false;

  _RecordPhase _phase = _RecordPhase.idle;
  bool _denied = false;
  String? _errorMsg;
  String? _tempPath;
  bool _saved = false;
  int _ms = 0;
  final List<int> _peaks = [];

  Future<void> _pausePreviewFromHub() async {
    try {
      await _previewPlayer?.pause();
    } catch (_) {}
    if (mounted) setState(() => _previewPlaying = false);
  }

  @override
  void dispose() {
    _amp?.cancel();
    _ticker?.cancel();
    _disposePreview();
    if (_phase == _RecordPhase.recording) {
      unawaited(_rec.cancel().catchError((_) {}));
    }
    unawaited(_rec.dispose());
    _title.dispose();
    if (!_saved && _tempPath != null) {
      _deleteTempFile(_tempPath!);
    }
    super.dispose();
  }

  void _disposePreview() {
    StoryAudioHub.release(_pausePreviewFromHub);
    _previewSub?.cancel();
    _previewSub = null;
    final p = _previewPlayer;
    _previewPlayer = null;
    _previewPlaying = false;
    if (p != null) {
      unawaited(p.dispose());
    }
  }

  void _deleteTempFile(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  Future<void> _start() async {
    final l = LocaleScope.read(context);
    _disposePreview();
    if (_tempPath != null) {
      _deleteTempFile(_tempPath!);
      _tempPath = null;
    }

    final ok = await _rec.hasPermission();
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _denied = true;
        _errorMsg = null;
      });
      return;
    }

    final tmp = await getTemporaryDirectory();
    if (!mounted) return;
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
      if (!mounted) return;
      setState(() {
        _denied = false;
        _errorMsg = l.t('recordFailed');
      });
      return;
    }
    if (!mounted) {
      unawaited(_rec.cancel().catchError((_) {}));
      _deleteTempFile(path);
      return;
    }

    _tempPath = path;
    _peaks.clear();
    _ms = 0;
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
      _phase = _RecordPhase.recording;
      _denied = false;
      _errorMsg = null;
    });
  }

  /// Step 1 -> Step 2: stop recording and enter review mode so the user can
  /// listen back and add or edit the title before saving.
  Future<void> _stopToReview() async {
    final l = LocaleScope.read(context);
    _ticker?.cancel();
    _ticker = null;
    _watch.stop();
    await _amp?.cancel();
    _amp = null;

    String? path;
    try {
      path = await _rec.stop();
    } catch (_) {}
    if (!mounted) {
      if (path != null) _deleteTempFile(path);
      return;
    }

    final elapsed = _watch.elapsedMilliseconds;
    final resolvedPath = path ?? _tempPath;
    if (resolvedPath == null || !File(resolvedPath).existsSync()) {
      setState(() {
        _phase = _RecordPhase.idle;
        _errorMsg = l.t('recordFailed');
      });
      return;
    }
    if (elapsed < _minDurationMs) {
      _deleteTempFile(resolvedPath);
      _tempPath = null;
      _peaks.clear();
      setState(() {
        _ms = 0;
        _phase = _RecordPhase.idle;
        _errorMsg = l.t('recordingTooShort');
      });
      return;
    }

    _tempPath = resolvedPath;
    setState(() {
      _ms = elapsed;
      _phase = _RecordPhase.review;
      _errorMsg = null;
    });
  }

  Future<void> _togglePreview() async {
    final path = _tempPath;
    if (path == null || !File(path).existsSync()) return;
    if (_previewPlaying) {
      await _previewPlayer?.pause();
      StoryAudioHub.release(_pausePreviewFromHub);
      if (mounted) setState(() => _previewPlaying = false);
      return;
    }
    try {
      var player = _previewPlayer;
      if (player == null) {
        player = AudioPlayer();
        _previewPlayer = player;
        await player.setFilePath(path);
        _previewSub = player.playerStateStream.listen((s) {
          if (!mounted) return;
          final playing =
              s.playing && s.processingState != ProcessingState.completed;
          setState(() => _previewPlaying = playing);
          if (s.processingState == ProcessingState.completed) {
            StoryAudioHub.release(_pausePreviewFromHub);
            unawaited(player!.seek(Duration.zero));
            unawaited(player.pause());
          }
        });
      }
      await StoryAudioHub.claim(_pausePreviewFromHub);
      await player.play();
    } catch (_) {
      if (mounted) setState(() => _previewPlaying = false);
    }
  }

  Future<void> _save() async {
    final path = _tempPath;
    if (path == null || _phase == _RecordPhase.saving) return;
    _disposePreview();
    setState(() => _phase = _RecordPhase.saving);

    final myName = AppScope.read(context).myName;
    final story = await Storage.buildStory(
      audioPath: path,
      album: widget.album,
      photoId: widget.photo?.id,
      title: _title.text,
      durationMs: _ms > 0 ? _ms : _watch.elapsedMilliseconds,
      peaks: Uint8List.fromList(_peaks),
      myName: myName,
    );
    if (!mounted) return;
    if (story == null) {
      setState(() {
        _phase = _RecordPhase.review;
        _errorMsg = LocaleScope.read(context).t('recordFailed');
      });
      return;
    }
    _saved = true;
    _tempPath = null;
    Navigator.of(context).pop(story);
  }

  Future<void> _discardAndRecordAgain() async {
    _disposePreview();
    if (_tempPath != null) {
      _deleteTempFile(_tempPath!);
      _tempPath = null;
    }
    _peaks.clear();
    setState(() {
      _ms = 0;
      _phase = _RecordPhase.idle;
      _errorMsg = null;
    });
  }

  Future<void> _cancel() async {
    if (_phase == _RecordPhase.saving) return;
    _disposePreview();
    if (_phase == _RecordPhase.recording) {
      _ticker?.cancel();
      await _amp?.cancel();
      try {
        await _rec.cancel();
      } catch (_) {}
    }
    if (_tempPath != null) {
      _deleteTempFile(_tempPath!);
      _tempPath = null;
    }
    if (mounted) Navigator.of(context).pop();
  }

  String get _time {
    final s = (_ms / 1000).floor();
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => _buildRecordView(context);
}
