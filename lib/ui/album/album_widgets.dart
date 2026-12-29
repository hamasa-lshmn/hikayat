part of '../album.dart';

class _PhotoTile extends StatelessWidget {
  final Photo photo;
  final bool hasStory;
  final double angle;
  final VoidCallback onTap;
  const _PhotoTile({
    required this.photo,
    required this.hasStory,
    required this.angle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return FutureBuilder<String>(
      future: Db.abs(photo.thumbRelPath ?? photo.relPath),
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) return const SizedBox.shrink();
        return PrintFrame(
          path: path,
          angle: angle,
          onTap: onTap,
          semanticsLabel: hasStory
              ? '${photo.caption ?? l.t('photos')} · ${l.t('photoHasStories')}'
              : photo.caption,
          badge: hasStory
              ? Semantics(
                  label: l.t('photoHasStories'),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: PaperInk.redPen.withValues(alpha: 0.92),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: PaperInk.ink.withValues(alpha: 0.25),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.mic_rounded,
                      size: 15,
                      color: PaperInk.printWhite,
                    ),
                  ),
                )
              : null,
          footer: photo.caption == null || photo.caption!.isEmpty
              ? null
              : Text(
                  photo.caption!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: Fonts.naskh,
                    fontSize: 13,
                    color: PaperInk.inkSoft,
                  ),
                ),
        );
      },
    );
  }
}

class _InviteCodeSheet extends StatefulWidget {
  final Album album;
  final Future<void> Function(String newCode) onCodeRotated;
  const _InviteCodeSheet({
    required this.album,
    required this.onCodeRotated,
  });

  @override
  State<_InviteCodeSheet> createState() => _InviteCodeSheetState();
}

class _InviteCodeSheetState extends State<_InviteCodeSheet> {
  late String _code;
  bool _rotating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _code = widget.album.inviteCode ?? '';
  }

  Future<void> _copy() async {
    if (_code.isEmpty) return;
    final l = LocaleScope.read(context);
    await Clipboard.setData(ClipboardData(text: _code));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('codeCopied'))));
  }

  Future<void> _share() async {
    if (_code.isEmpty) return;
    final l = LocaleScope.read(context);
    await SharePlus.instance.share(
      ShareParams(
        text: '${widget.album.title}\n${l.t('inviteCode')}: $_code',
      ),
    );
  }

  Future<void> _rotate() async {
    final token = widget.album.cloudToken;
    if (token == null || _rotating || !Cloud.configured) return;
    final l = LocaleScope.read(context);
    setState(() {
      _rotating = true;
      _error = null;
    });
    try {
      final rotated = await Cloud.rotateCode(token);
      final formatted = formatInviteCode(rotated.inviteCode);
      await widget.onCodeRotated(formatted);
      if (!mounted) return;
      setState(() {
        _code = formatted;
        _rotating = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('codeRotated'))));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _rotating = false;
        _error = l.t('joinFailed');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 22,
        right: 22,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 26,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(width: 42, height: 4, color: PaperInk.paperEdge),
          ),
          const SizedBox(height: 16),
          Text(
            l.t('inviteCodeTitle'),
            style: const TextStyle(
              fontFamily: Fonts.ruqaa,
              fontSize: 25,
              color: PaperInk.ink,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: PaperInk.printWhite,
              border:
                  Border.all(color: PaperInk.redPen.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.t('yourCode'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 12,
                    color: PaperInk.inkFaint,
                  ),
                ),
                const SizedBox(height: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    _code.isEmpty ? '—' : _code,
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 4,
                      color: PaperInk.ink,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l.t('codeShareHint'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 12.5,
                    height: 1.6,
                    color: PaperInk.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: InkButton(
                  label: l.t('copyCode'),
                  icon: Icons.copy_rounded,
                  onTap: _code.isEmpty ? null : _copy,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkButton(
                  label: l.t('shareCode'),
                  icon: Icons.share_outlined,
                  filled: true,
                  onTap: _code.isEmpty ? null : _share,
                ),
              ),
            ],
          ),
          if (widget.album.isOwner && Cloud.configured) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: _rotating ? null : _rotate,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(_rotating ? l.t('saving') : l.t('rotateCode')),
            ),
            Text(
              l.t('rotateCodeHint'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 11.5,
                color: PaperInk.inkFaint,
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                color: PaperInk.redPen,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
