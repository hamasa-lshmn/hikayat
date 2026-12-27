import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../data/db.dart';
import '../data/repo.dart';
import '../data/storage.dart';
import '../i18n.dart';
import '../theme.dart';
import 'about.dart';
import 'album.dart';
import 'join_page.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<AlbumCard> _cards = const [];
  int _totalPhotos = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final cards = await repo.albumCards();
    final photos = await repo.totalPhotos();
    if (!mounted) return;
    setState(() {
      _cards = cards;
      _totalPhotos = photos;
      _loading = false;
    });
  }

  Future<void> _openAlbum(String albumId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AlbumPage(albumId: albumId)),
    );
    if (mounted) await _load();
  }

  Future<void> _newBox() async {
    final l = LocaleScope.read(context);
    final result = await showModalBottomSheet<({String title, String side})>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => const NewBoxSheet(),
    );
    if (result == null || !mounted) return;
    if (result.title.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('albumNameEmpty'))));
      return;
    }
    await AppScope.read(context)
        .repo
        .createAlbum(title: result.title, side: result.side);
    if (mounted) await _load();
  }

  Future<void> _import() async {
    final l = LocaleScope.read(context);
    final picked = await FilePicker.pickFile(type: FileType.any);
    final path = picked?.path;
    if (path == null) return;
    try {
      final res = await Storage.importPackage(path);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l.importedSummary(res.photosAdded, res.storiesAdded)),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('importFailed'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final state = AppScope.of(context);

    return Scaffold(
      body: Paper(
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.t('appName'),
                              style: const TextStyle(
                                fontFamily: Fonts.ruqaa,
                                fontSize: 40,
                                height: 1.1,
                                color: PaperInk.ink,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    l.t('tagline'),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: Fonts.ui,
                                      fontSize: 13,
                                      color: PaperInk.inkSoft,
                                      letterSpacing: 1.4,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 26,
                                  height: 2,
                                  color: PaperInk.redPen,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: l.t('sharedAlbum'),
                        onPressed: () async {
                          await Navigator.of(context).push<bool>(
                            MaterialPageRoute(builder: (_) => const JoinPage()),
                          );
                          if (mounted) await _load();
                        },
                        icon: const Icon(Icons.group_outlined),
                      ),
                      IconButton(
                        onPressed: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const AboutPage()),
                          );
                          if (mounted) await _load();
                        },
                        icon: const Icon(Icons.more_horiz_rounded),
                        tooltip: l.t('settings'),
                      ),
                    ],
                  ),
                ),
              ),
              if (!_loading && _totalPhotos == 0 && _cards.isNotEmpty)
                SliverToBoxAdapter(
                  child: _StartHere(
                    l: l,
                    onOpen: () => _openAlbum(_cards.first.album.id),
                  ),
                ),
              if (_loading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: PaperInk.inkFaint,
                      ),
                    ),
                  ),
                )
              else if (_cards.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyBox(l: l, onNew: _newBox, onImport: _import),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  sliver: SliverList.separated(
                    itemCount: _cards.length,
                    separatorBuilder: (c, i) => const SizedBox(height: 14),
                    itemBuilder: (context, i) => _Envelope(
                      card: _cards[i],
                      index: i,
                      onTap: () => _openAlbum(_cards[i].album.id),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 26),
                  child: Column(
                    children: [
                      InkButton(
                        label: l.t('newBox'),
                        icon: Icons.add_rounded,
                        filled: true,
                        onTap: _newBox,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton.icon(
                              onPressed: _import,
                              icon: const Icon(Icons.download_rounded, size: 18),
                              label: Text(l.t('receiveBox')),
                              style: TextButton.styleFrom(
                                  foregroundColor: PaperInk.inkSoft),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              state.myName ?? '',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: Fonts.naskh,
                                fontSize: 14,
                                color: PaperInk.inkFaint,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyBox extends StatelessWidget {
  final L l;
  final VoidCallback onNew;
  final VoidCallback onImport;
  const _EmptyBox({required this.l, required this.onNew, required this.onImport});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 34),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 120,
              height: 92,
              decoration: BoxDecoration(
                color: PaperInk.paperDeep,
                border: Border.all(color: PaperInk.paperEdge),
              ),
              child: Center(
                child: Transform.rotate(
                  angle: -0.04,
                  child: const Icon(Icons.photo_album_outlined,
                      size: 40, color: PaperInk.inkFaint),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              l.t('noAlbums'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Fonts.ruqaa,
                fontSize: 24,
                color: PaperInk.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l.t('noAlbumsHint'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 14,
                height: 1.7,
                color: PaperInk.inkSoft,
              ),
            ),
            const SizedBox(height: 22),
            InkButton(
                label: l.t('newBox'),
                icon: Icons.add_rounded,
                filled: true,
                onTap: onNew),
            const SizedBox(height: 8),
            TextButton(onPressed: onImport, child: Text(l.t('importBox'))),
          ],
        ),
      ),
    );
  }
}

/// One album, drawn as a photo envelope with a taped label.
/// Uses directional positioning so cover thumbnail and title never overlap in RTL,
/// and flexible minHeight so large accessibility font scales never overflow.
class _Envelope extends StatelessWidget {
  final AlbumCard card;
  final int index;
  final VoidCallback onTap;
  const _Envelope({required this.card, required this.index, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final angle = (index.isEven ? -1 : 1) * (0.008 + (index % 3) * 0.004);
    final cover = card.coverThumb;
    final stats =
        '${l.photosCount(card.photoCount)} · ${l.storiesCount(card.storyCount)}';

    return Semantics(
      button: true,
      label: '${card.album.title}, $stats',
      child: GestureDetector(
        onTap: onTap,
        child: Transform.rotate(
          angle: angle,
          child: Container(
            constraints: const BoxConstraints(minHeight: 128),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [PaperInk.manila, PaperInk.manilaDeep],
              ),
              boxShadow: [
                BoxShadow(
                  color: PaperInk.ink.withValues(alpha: 0.22),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Stack(
              children: [
                // envelope flap
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 42,
                  child: CustomPaint(painter: _FlapPainter()),
                ),
                if (cover != null)
                  PositionedDirectional(
                    start: 14,
                    bottom: 12,
                    child: _Thumb(path: cover, l: l),
                  ),
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    cover != null ? 96 : 16,
                    26,
                    16,
                    22,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Transform.rotate(
                        angle: 0.01,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                          decoration: BoxDecoration(
                            color: PaperInk.printWhite,
                            boxShadow: [
                              BoxShadow(
                                color: PaperInk.ink.withValues(alpha: 0.12),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  card.album.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: Fonts.naskh,
                                    fontSize: 19,
                                    color: PaperInk.ink,
                                  ),
                                ),
                              ),
                              if (card.album.isShared) ...[
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.group_outlined,
                                  size: 16,
                                  color: PaperInk.stampBlue,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SideStamp(side: card.album.side, small: true),
                          Text(
                            stats,
                            style: const TextStyle(
                              fontFamily: Fonts.ui,
                              fontSize: 11.5,
                              color: PaperInk.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                PositionedDirectional(
                  end: 10,
                  bottom: 8,
                  child: Transform.rotate(
                    angle: 0.08,
                    child: const TapeStrip(width: 54, height: 16),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final String path;
  final L l;
  const _Thumb({required this.path, required this.l});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _abs(),
      builder: (context, snap) {
        final p = snap.data;
        return Transform.rotate(
          angle: -0.05,
          child: Container(
            width: 68,
            height: 82,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: PaperInk.printWhite,
              boxShadow: [
                BoxShadow(
                  color: PaperInk.ink.withValues(alpha: 0.2),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: p == null
                ? const SizedBox.shrink()
                : Image.file(
                    File(p),
                    fit: BoxFit.cover,
                    errorBuilder: (c, e, s) => const SizedBox.shrink(),
                  ),
          ),
        );
      },
    );
  }

  Future<String> _abs() => Db.abs(path);
}

class _FlapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = PaperInk.ink.withValues(alpha: 0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _StartHere extends StatelessWidget {
  final L l;
  final VoidCallback onOpen;
  const _StartHere({required this.l, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
          color: PaperInk.printWhite,
          border: Border.all(
            color: PaperInk.redPen.withValues(alpha: 0.5),
            width: 1.2,
          ),
          borderRadius: BorderRadius.circular(3),
          boxShadow: [
            BoxShadow(
              color: PaperInk.ink.withValues(alpha: 0.12),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.t('startHere'),
                    style: const TextStyle(
                      fontFamily: Fonts.ruqaa,
                      fontSize: 23,
                      color: PaperInk.ink,
                    ),
                  ),
                ),
                const TapeStrip(width: 46, height: 14, angle: 0.05),
              ],
            ),
            const SizedBox(height: 10),
            for (final k in const ['step1', 'step2', 'step3'])
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Text(
                  l.t(k),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 13.5,
                    height: 1.7,
                    color: PaperInk.inkSoft,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            InkButton(
              label: l.t('openFirstBox'),
              icon: Icons.folder_open_rounded,
              filled: true,
              onTap: onOpen,
            ),
          ],
        ),
      ),
    );
  }
}

class NewBoxSheet extends StatefulWidget {
  const NewBoxSheet({super.key});

  @override
  State<NewBoxSheet> createState() => _NewBoxSheetState();
}

class _NewBoxSheetState extends State<NewBoxSheet> {
  final _title = TextEditingController();
  String _side = 'paternal';

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 22,
          bottom: MediaQuery.of(context).viewInsets.bottom + 22,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.t('newBoxTitle'),
              style: const TextStyle(
                fontFamily: Fonts.ruqaa,
                fontSize: 26,
                color: PaperInk.ink,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              autofocus: true,
              decoration: InputDecoration(
                labelText: l.t('titleField'),
                hintText: l.t('titleHint'),
                border: const UnderlineInputBorder(),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              l.t('side'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 13,
                color: PaperInk.inkSoft,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final s in const ['paternal', 'maternal', 'family'])
                  ChoiceChip(
                    label: Text(switch (s) {
                      'paternal' => l.t('sidePaternal'),
                      'maternal' => l.t('sideMaternal'),
                      _ => l.t('sideFamily'),
                    }),
                    selected: _side == s,
                    onSelected: (_) => setState(() => _side = s),
                    selectedColor: PaperInk.paperDeep,
                    backgroundColor: PaperInk.printWhite,
                    side: const BorderSide(color: PaperInk.paperEdge),
                    labelStyle:
                        const TextStyle(fontFamily: Fonts.ui, fontSize: 13),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            InkButton(
              label: l.t('create'),
              icon: Icons.check_rounded,
              filled: true,
              onTap: () => Navigator.of(context)
                  .pop((title: _title.text, side: _side)),
            ),
          ],
        ),
      ),
    );
  }
}
