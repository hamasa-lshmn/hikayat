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

part 'home/home_widgets.dart';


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
