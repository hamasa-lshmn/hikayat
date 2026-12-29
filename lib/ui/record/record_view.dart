part of '../record_sheet.dart';

extension _RecordView on _RecordSheetState {
  Widget _buildRecordView(BuildContext context) {
    final l = LocaleScope.of(context);
    final isRecording = _phase == _RecordPhase.recording;
    final isReview = _phase == _RecordPhase.review;
    final isSaving = _phase == _RecordPhase.saving;

    return SingleChildScrollView(
      child: Padding(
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
              style: const TextStyle(
                fontFamily: Fonts.ruqaa,
                fontSize: 26,
                color: PaperInk.ink,
              ),
            ),
            const SizedBox(height: 18),
            if (_denied) ...[
              const Icon(Icons.mic_off_rounded, color: PaperInk.redPen, size: 34),
              const SizedBox(height: 10),
              Text(
                l.t('micDenied'),
                style: const TextStyle(
                    fontFamily: Fonts.ui, fontWeight: FontWeight.w600),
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
            if (_errorMsg != null) ...[
              Text(
                _errorMsg!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 13,
                  color: PaperInk.redPen,
                ),
              ),
              const SizedBox(height: 12),
            ],
            // Live / recorded waveform tape.
            SizedBox(
              height: 46,
              child: _peaks.isEmpty
                  ? Center(
                      child: Text(
                        isReview ? l.t('reviewStory') : l.t('tapToRecord'),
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
            if (isReview) ...[
              Semantics(
                button: true,
                label: _previewPlaying ? l.t('pause') : l.t('play'),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: isSaving ? null : _togglePreview,
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: PaperInk.printWhite,
                      border: Border.all(color: PaperInk.redPen, width: 2),
                    ),
                    child: Icon(
                      _previewPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 36,
                      color: PaperInk.redPen,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                l.t('reviewStory'),
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12.5,
                  color: PaperInk.inkSoft,
                ),
              ),
            ] else ...[
              Semantics(
                button: true,
                label: isRecording ? l.t('tapToStop') : l.t('record'),
                child: GestureDetector(
                  onTap: isSaving
                      ? null
                      : (isRecording ? _stopToReview : _start),
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isRecording ? PaperInk.redPen : Colors.transparent,
                      border: Border.all(color: PaperInk.redPen, width: 2.2),
                    ),
                    child: Icon(
                      isRecording
                          ? Icons.stop_rounded
                          : Icons.fiber_manual_record,
                      size: 38,
                      color: isRecording ? PaperInk.printWhite : PaperInk.redPen,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isRecording ? l.t('tapToStop') : l.t('record'),
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12.5,
                  color: PaperInk.inkSoft,
                ),
              ),
            ],
            const SizedBox(height: 18),
            TextField(
              controller: _title,
              enabled: !isSaving,
              decoration: InputDecoration(
                labelText: l.t('storyTitle'),
                hintText: l.t('storyTitleHint'),
                border: const UnderlineInputBorder(),
              ),
            ),
            const SizedBox(height: 18),
            if (isReview || isSaving) ...[
              InkButton(
                label: isSaving ? l.t('saving') : l.t('save'),
                icon: Icons.check_rounded,
                filled: true,
                onTap: isSaving ? null : _save,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: isSaving ? null : _discardAndRecordAgain,
                      child: Text(l.t('recordAgain')),
                    ),
                  ),
                  Expanded(
                    child: TextButton(
                      onPressed: isSaving ? null : _cancel,
                      child: Text(l.t('cancel')),
                    ),
                  ),
                ],
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: _cancel,
                      child: Text(l.t('cancel')),
                    ),
                  ),
                  if (isRecording)
                    Expanded(
                      child: TextButton(
                        onPressed: _stopToReview,
                        child: Text(
                          l.t('stop'),
                          style: const TextStyle(color: PaperInk.redPen),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _LivePainter extends CustomPainter {
  final List<int> peaks;
  _LivePainter(this.peaks);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 5 || size.height <= 0 || peaks.isEmpty) return;
    final paint = Paint()
      ..color = PaperInk.redPen
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final maxBars = (size.width / 5).floor();
    if (maxBars <= 0) return;
    final start = peaks.length > maxBars ? peaks.length - maxBars : 0;
    final shown = peaks.sublist(start);
    final step = size.width / maxBars;
    for (var i = 0; i < shown.length; i++) {
      final v = (shown[i] / 255).clamp(0.0, 1.0);
      final h = 2 + v * (size.height - 4);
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
