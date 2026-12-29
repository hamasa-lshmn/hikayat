import 'package:flutter/material.dart';

import '../../i18n.dart';
import '../../theme.dart';

class PhotoCaptionDialog extends StatefulWidget {
  final String initialText;
  const PhotoCaptionDialog({super.key, required this.initialText});
  @override
  State<PhotoCaptionDialog> createState() => PhotoCaptionDialogState();
}

class PhotoCaptionDialogState extends State<PhotoCaptionDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return AlertDialog(
      backgroundColor: PaperInk.paper,
      title: Text(l.t('photoCaption')),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        maxLines: 3,
        decoration: InputDecoration(hintText: l.t('captionHint')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.t('cancel'))),
        TextButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: Text(l.t('save'))),
      ],
    );
  }
}

class PhotoDateDialog extends StatefulWidget {
  final int? initialMs;
  const PhotoDateDialog({super.key, this.initialMs});

  @override
  State<PhotoDateDialog> createState() => PhotoDateDialogState();
}

class PhotoDateDialogState extends State<PhotoDateDialog> {
  late final TextEditingController _day;
  late final TextEditingController _month;
  late final TextEditingController _year;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ms = widget.initialMs;
    final d = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    _day = TextEditingController(text: d == null ? '' : '${d.day}');
    _month = TextEditingController(text: d == null ? '' : '${d.month}');
    _year = TextEditingController(text: d == null ? '' : '${d.year}');
  }

  @override
  void dispose() {
    _day.dispose();
    _month.dispose();
    _year.dispose();
    super.dispose();
  }

  void _save() {
    final d = int.tryParse(_day.text.trim());
    final m = int.tryParse(_month.text.trim());
    final y = int.tryParse(_year.text.trim());
    if (d == null || m == null || y == null) {
      setState(() => _error = LocaleScope.read(context).t('dateHint'));
      return;
    }
    if (m < 1 || m > 12 || d < 1 || d > 31 || y < 1800 || y > 2200) {
      setState(() => _error = LocaleScope.read(context).t('dateHint'));
      return;
    }
    Navigator.pop(context, '$d-$m-$y');
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    Widget field(TextEditingController c, String label, int max) => Expanded(
          child: TextField(
            controller: c,
            keyboardType: TextInputType.number,
            maxLength: max,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: Fonts.ui, fontSize: 17),
            decoration: InputDecoration(
              labelText: label,
              counterText: '',
              labelStyle: const TextStyle(fontFamily: Fonts.ui, fontSize: 12),
            ),
          ),
        );
    return AlertDialog(
      backgroundColor: PaperInk.paper,
      title: Text(l.t('editDate')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.t('dateHint'),
            style: const TextStyle(
              fontFamily: Fonts.ui,
              fontSize: 12.5,
              height: 1.6,
              color: PaperInk.inkSoft,
            ),
          ),
          const SizedBox(height: 14),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                field(_day, l.t('day'), 2),
                const SizedBox(width: 8),
                field(_month, l.t('month'), 2),
                const SizedBox(width: 8),
                field(_year, l.t('year'), 4),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 11.5,
                color: PaperInk.redPen,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: Text(
            l.t('clearDate'),
            style: const TextStyle(color: PaperInk.inkSoft),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.t('cancel')),
        ),
        TextButton(onPressed: _save, child: Text(l.t('save'))),
      ],
    );
  }
}
