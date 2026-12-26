import 'dart:io';

import 'package:flutter/material.dart';

import '../app.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../i18n.dart';
import '../theme.dart';
import 'record_sheet.dart';
import 'widgets.dart';

class PhotoPage extends StatefulWidget {
  final String photoId;
  const PhotoPage({super.key, required this.photoId});

  @override
  State<PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<PhotoPage> {
  Photo? _photo;
  Album? _album;
  List<Story> _stories = const [];
  String? _absPath;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    final photo = await state.repo.photo(widget.photoId);
    if (photo == null) return;
    final album = await state.repo.album(photo.albumId);
    final stories = await state.repo.storiesOnPhoto(photo.id);
    final abs = await Db.abs(photo.relPath);
    if (!mounted) return;
    setState(() {
      _photo = photo;
      _album = album;
      _stories = stories;
      _absPath = abs;
    });
  }

  Future<void> _editCaption() async {
    final l = LocaleScope.of(context);
    final photo = _photo;
    if (photo == null) return;
    final ctrl = TextEditingController(text: photo.caption ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaperInk.paper,
        title: Text(l.t('photoCaption')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(hintText: l.t('captionHint')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(l.t('save')),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    await AppScope.of(context).repo.setCaption(photo.id, text.trim());
    await _load();
  }

  Future<void> _record() async {
    final album = _album;
    final photo = _photo;
    if (album == null || photo == null) return;
    final story = await showModalBottomSheet<Story>(
      context: context,
      isScrollControlled: true,
      builder: (_) => RecordSheet(album: album, photo: photo),
    );
    if (story == null || !mounted) return;
    await AppScope.of(context).repo.insertStory(story);
    await _load();
  }

  Future<void> _delete() async {
    final l = LocaleScope.of(context);
    final photo = _photo;
    if (photo == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaperInk.paper,
        title: Text(l.t('deletePhoto')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.t('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.t('delete'), style: const TextStyle(color: PaperInk.redPen)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AppScope.of(context).repo.deletePhoto(photo.id);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final photo = _photo;

    return Scaffold(
      body: Paper(
        child: SafeArea(
          child: photo == null
              ? const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 1.6, color: PaperInk.inkFaint),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: _delete,
                          icon: const Icon(Icons.delete_outline_rounded, color: PaperInk.inkFaint),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: PaperInk.printWhite,
                          boxShadow: [
                            BoxShadow(
                              color: PaperInk.ink.withValues(alpha: 0.2),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: _absPath == null
                              ? Container(color: PaperInk.paperDeep)
                              : Image.file(File(_absPath!), fit: BoxFit.cover),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: _editCaption,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              photo.caption?.isNotEmpty == true
                                  ? photo.caption!
                                  : l.t('photoCaption'),
                              style: TextStyle(
                                fontFamily: Fonts.naskh,
                                fontSize: 17,
                                height: 1.6,
                                color: photo.caption?.isNotEmpty == true
                                    ? PaperInk.ink
                                    : PaperInk.inkFaint,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.edit_outlined, size: 17, color: PaperInk.inkFaint),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _dateLabel(photo, l),
                      style: const TextStyle(
                        fontFamily: Fonts.ui,
                        fontSize: 12,
                        color: PaperInk.inkFaint,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Text(
                          l.t('storiesOn'),
                          style: const TextStyle(
                            fontFamily: Fonts.ui,
                            fontSize: 12,
                            letterSpacing: 0.6,
                            color: PaperInk.inkFaint,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Container(height: 1, color: PaperInk.paperEdge)),
                      ],
                    ),
                    if (_stories.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Text(
                          l.t('noStoryOnPhoto'),
                          style: const TextStyle(
                            fontFamily: Fonts.ui,
                            fontSize: 13,
                            height: 1.7,
                            color: PaperInk.inkSoft,
                          ),
                        ),
                      )
                    else
                      for (final s in _stories)
                        StoryTape(
                          story: s,
                          deleteLabel: l.t('delete'),
                          onDelete: () async {
                            await AppScope.of(context).repo.deleteStory(s.id);
                            await _load();
                          },
                        ),
                    const SizedBox(height: 18),
                    InkButton(
                      label: l.t('tellStoryBtn'),
                      icon: Icons.mic_none_rounded,
                      filled: true,
                      onTap: _record,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  String _dateLabel(Photo photo, L l) {
    final ms = photo.takenAt;
    if (ms == null) return l.t('noDate');
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final two = (int n) => n.toString().padLeft(2, '0');
    return '${l.t('takenOn')}: ${two(d.day)}/${two(d.month)}/${d.year}';
  }
}
