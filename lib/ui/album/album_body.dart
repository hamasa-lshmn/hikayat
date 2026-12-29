part of '../album.dart';

extension _AlbumBody on _AlbumPageState {
  Widget _buildAlbumBody(BuildContext context) {
    final l = LocaleScope.of(context);
    final album = _album;

    return Scaffold(
      floatingActionButton: album == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.small(
                  heroTag: 'story',
                  tooltip: l.t('tellStory'),
                  backgroundColor: PaperInk.printWhite,
                  foregroundColor: PaperInk.redPen,
                  onPressed: _recordAlbumStory,
                  child: const Icon(Icons.mic_none_rounded),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.extended(
                  heroTag: 'add',
                  backgroundColor: PaperInk.redPen,
                  foregroundColor: PaperInk.printWhite,
                  onPressed: _busy ? null : _addPhotos,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    l.t('addPhotos'),
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
      body: Paper(
        child: SafeArea(
          bottom: false,
          child: _loading || album == null
              ? const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                        strokeWidth: 1.6, color: PaperInk.inkFaint),
                  ),
                )
              : RefreshIndicator(
                  color: PaperInk.redPen,
                  backgroundColor: PaperInk.paper,
                  onRefresh: _onRefresh,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              IconButton(
                                tooltip: l.t('back'),
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(Icons.arrow_back_rounded),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      album.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: Fonts.ruqaa,
                                        fontSize: 30,
                                        height: 1.2,
                                        color: PaperInk.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        SideStamp(side: album.side, small: true),
                                        Text(
                                          '${l.photosCount(_photos.length)} · ${l.storiesCount(_totalStories)}',
                                          style: const TextStyle(
                                            fontFamily: Fonts.ui,
                                            fontSize: 11.5,
                                            color: PaperInk.inkSoft,
                                          ),
                                        ),
                                        if (album.isShared)
                                          _buildSyncChip(l, album),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (album.isShared)
                                IconButton(
                                  tooltip: l.t('inviteCodeTitle'),
                                  onPressed: _showInviteSheet,
                                  icon: const Icon(
                                    Icons.vpn_key_outlined,
                                    color: PaperInk.stampBlue,
                                  ),
                                ),
                              PopupMenuButton<String>(
                                tooltip: l.t('albumMenu'),
                                icon: const Icon(Icons.more_vert_rounded),
                                color: PaperInk.paper,
                                onSelected: (v) {
                                  if (v == 'invite') _showInviteSheet();
                                  if (v == 'members') _openMembers();
                                  if (v == 'share') _shareAlbum();
                                  if (v == 'export') _export();
                                  if (v == 'import') _receive();
                                  if (v == 'delete') _deleteAlbum();
                                },
                                itemBuilder: (ctx) => [
                                  if (album.isShared)
                                    PopupMenuItem(
                                      value: 'invite',
                                      child: Text(l.t('inviteCodeTitle')),
                                    ),
                                  if (album.isShared)
                                    PopupMenuItem(
                                      value: 'members',
                                      child: Text(l.t('members')),
                                    ),
                                  if (!album.isShared)
                                    PopupMenuItem(
                                      value: 'share',
                                      child: Text(l.t('shareAlbum')),
                                    ),
                                  PopupMenuItem(
                                    value: 'export',
                                    child: Text(l.t('shareOnWhatsapp')),
                                  ),
                                  PopupMenuItem(
                                    value: 'import',
                                    child: Text(l.t('receiveBox')),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text(
                                      l.t('delete'),
                                      style: const TextStyle(
                                          color: PaperInk.redPen),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showFirstHint)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 2, 18, 6),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                              decoration: BoxDecoration(
                                color: PaperInk.paperDeep.withValues(alpha: 0.7),
                                border: Border.all(color: PaperInk.paperEdge),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.touch_app_outlined,
                                      size: 20, color: PaperInk.redPen),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      l.t('firstPhotoHint'),
                                      style: const TextStyle(
                                        fontFamily: Fonts.ui,
                                        fontSize: 13,
                                        height: 1.6,
                                        color: PaperInk.ink,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      await AppScope.read(context)
                                          .repo
                                          .setSetting('hint_first_photo', '1');
                                      if (mounted) {
                                        _update(() => _showFirstHint = false);
                                      }
                                    },
                                    child: Text(l.t('gotIt')),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (_stories.isNotEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  l.t('storiesInAlbum'),
                                  style: const TextStyle(
                                    fontFamily: Fonts.ui,
                                    fontSize: 12,
                                    color: PaperInk.inkFaint,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                for (final s in _stories)
                                  StoryTape(
                                    key: ValueKey(s.id),
                                    story: s,
                                    deleteLabel: l.t('delete'),
                                    onDelete: () async {
                                      await Sync.deleteStory(
                                        repo: AppScope.read(context).repo,
                                        album: album,
                                        story: s,
                                      );
                                      if (mounted) {
                                        await _load(triggerSync: false);
                                      }
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (_photos.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 40),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.photo_outlined,
                                      size: 44, color: PaperInk.inkFaint),
                                  const SizedBox(height: 16),
                                  Text(
                                    l.t('emptyAlbum'),
                                    style: const TextStyle(
                                      fontFamily: Fonts.ruqaa,
                                      fontSize: 22,
                                      color: PaperInk.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    l.t('emptyAlbumShort'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: Fonts.ui,
                                      fontSize: 13.5,
                                      height: 1.7,
                                      color: PaperInk.inkSoft,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  InkButton(
                                    label: l.t('addFromPhone'),
                                    icon: Icons.add_photo_alternate_outlined,
                                    filled: true,
                                    onTap: _busy ? null : _addPhotos,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
                          sliver: SliverGrid(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 14,
                              crossAxisSpacing: 14,
                              childAspectRatio: 0.86,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (context, i) {
                                final p = _photos[i];
                                return _PhotoTile(
                                  photo: p,
                                  hasStory: _photosWithStories.contains(p.id),
                                  angle: (i.isEven ? -1 : 1) * 0.012,
                                  onTap: () async {
                                    await Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => PhotoPage(
                                          photoId: p.id,
                                          photoIds: _photos
                                              .map((e) => e.id)
                                              .toList(),
                                        ),
                                      ),
                                    );
                                    if (mounted) {
                                      await _load(triggerSync: false);
                                    }
                                  },
                                );
                              },
                              childCount: _photos.length,
                            ),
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
