import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../data/cloud.dart';
import '../data/repo.dart';
import '../i18n.dart';
import '../theme.dart';
import '../ui/widgets.dart';
import 'about.dart';
import 'server_config_banner.dart';

/// Joining or creating a shared family album: one code, one name, nothing else.
class JoinPage extends StatefulWidget {
  const JoinPage({super.key});

  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> {
  final _code = TextEditingController();
  final _title = TextEditingController();
  late final TextEditingController _name;
  String _side = 'family';
  bool _busy = false;
  bool _changed = false;
  String? _createdCode;
  String? _createdTitle;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: AppScope.read(context).myName ?? '');
  }

  @override
  void dispose() {
    _code.dispose();
    _title.dispose();
    _name.dispose();
    super.dispose();
  }

  String _errorMessage(Object err, L l) {
    if (err is CloudException) {
      return switch (err.code) {
        'code' => l.t('joinBadCode'),
        'expired' => l.t('joinExpired'),
        'removed' => l.t('joinRemoved'),
        'already_member' => l.t('joinAlreadyMember'),
        'not_configured' => l.t('cloudNotConfigured'),
        _ => l.t('joinFailed'),
      };
    }
    return l.t('joinFailed');
  }

  Future<void> _join() async {
    final l = LocaleScope.read(context);
    final state = AppScope.read(context);
    if (!Cloud.configured) {
      setState(() => _error = l.t('cloudNotConfigured'));
      return;
    }
    final code = _code.text.trim();
    final name = _name.text.trim();
    if (code.isEmpty || name.isEmpty) {
      setState(() => _error = l.t('joinNeedsBoth'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pubkey = await state.repo.deviceKey();
      final session = await Cloud.join(code: code, name: name, pubkey: pubkey);
      final existing = await state.repo.findAlbumByRemoteId(session.albumId);
      if (existing != null) {
        await state.repo.updateAlbumCloud(
          existing.id,
          cloudToken: session.token,
          inviteCode: session.inviteCode,
          isOwner: session.isOwner,
          title: session.title,
          side: session.side,
        );
      } else {
        await state.repo.createAlbum(
          title: session.title,
          side: session.side,
          inviteCode: session.inviteCode,
          remoteId: session.albumId,
          cloudToken: session.token,
          isOwner: session.isOwner,
        );
      }
      _changed = true;
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _errorMessage(e, l);
      });
    }
  }

  Future<void> _create() async {
    final l = LocaleScope.read(context);
    final state = AppScope.read(context);
    if (!Cloud.configured) {
      setState(() => _error = l.t('cloudNotConfigured'));
      return;
    }
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = l.t('joinNeedsName'));
      return;
    }
    final requestedTitle = _title.text.trim().isEmpty
        ? switch (_side) {
            'paternal' => l.t('sidePaternal'),
            'maternal' => l.t('sideMaternal'),
            _ => l.t('appName'),
          }
        : _title.text.trim();

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pubkey = await state.repo.deviceKey();
      final session = await Cloud.createAlbum(
        name: name,
        pubkey: pubkey,
        title: requestedTitle,
        side: _side,
      );
      final formattedCode = formatInviteCode(session.inviteCode);
      await state.repo.createAlbum(
        title: session.title,
        side: session.side,
        inviteCode: formattedCode,
        remoteId: session.albumId,
        cloudToken: session.token,
        isOwner: true,
      );
      _changed = true;
      if (!mounted) return;
      setState(() {
        _busy = false;
        _createdCode = formattedCode;
        _createdTitle = session.title;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _errorMessage(e, l);
      });
    }
  }

  Future<void> _copyCode() async {
    final code = _createdCode;
    if (code == null || code.isEmpty) return;
    final l = LocaleScope.read(context);
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('codeCopied'))));
  }

  Future<void> _shareCode() async {
    final code = _createdCode;
    if (code == null || code.isEmpty) return;
    final l = LocaleScope.read(context);
    await SharePlus.instance.share(
      ShareParams(
        text: '${_createdTitle ?? l.t('appName')}\n${l.t('inviteCode')}: $code',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final configured = Cloud.configured;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_changed);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.t('sharedAlbum')),
          leading: IconButton(
            tooltip: l.t('back'),
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(_changed),
          ),
        ),
        body: Paper(
          child: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 48),
              children: [
                if (!configured)
                  ServerConfigBanner(
                    onConfigured: () => setState(() => _error = null),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: PaperInk.paperDeep.withValues(alpha: 0.55),
                      border: Border.all(color: PaperInk.paperEdge),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_done_outlined,
                            size: 18, color: PaperInk.stampBlue),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l.t('familyServerConnected'),
                            style: const TextStyle(
                              fontFamily: Fonts.ui,
                              fontSize: 12.5,
                              color: PaperInk.stampBlue,
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => const AboutPage()),
                            );
                            if (mounted) setState(() {});
                          },
                          child: Text(
                            l.t('changeServer'),
                            style: const TextStyle(
                              fontFamily: Fonts.ui,
                              fontSize: 12,
                              color: PaperInk.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Opacity(
                  opacity: configured ? 1.0 : 0.45,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l.t('joinTitle'),
                        style: const TextStyle(
                          fontFamily: Fonts.ruqaa,
                          fontSize: 28,
                          color: PaperInk.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l.t('joinWhy'),
                        style: const TextStyle(
                          fontFamily: Fonts.ui,
                          fontSize: 13.5,
                          height: 1.8,
                          color: PaperInk.inkSoft,
                        ),
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _name,
                        enabled: configured && !_busy,
                        decoration: InputDecoration(
                          labelText: l.t('myName'),
                          hintText: l.t('myNameHint'),
                          border: const UnderlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: _code,
                          enabled: configured && !_busy,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(
                            fontFamily: Fonts.ui,
                            fontSize: 20,
                            letterSpacing: 3,
                          ),
                          decoration: InputDecoration(
                            labelText: l.t('inviteCode'),
                            hintText: '4F7K-2M9Q',
                            border: const UnderlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      InkButton(
                        label: _busy ? l.t('saving') : l.t('joinButton'),
                        icon: Icons.login_rounded,
                        filled: true,
                        onTap: (_busy || !configured) ? null : _join,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          _error!,
                          style: const TextStyle(
                            fontFamily: Fonts.ui,
                            fontSize: 13,
                            color: PaperInk.redPen,
                          ),
                        ),
                      ],
                      const SizedBox(height: 30),
                      const Divider(),
                      const SizedBox(height: 18),
                      Text(
                        l.t('createSharedTitle'),
                        style: const TextStyle(
                          fontFamily: Fonts.ruqaa,
                          fontSize: 22,
                          color: PaperInk.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l.t('createSharedWhy'),
                        style: const TextStyle(
                          fontFamily: Fonts.ui,
                          fontSize: 13,
                          height: 1.8,
                          color: PaperInk.inkSoft,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _title,
                        enabled: configured && !_busy,
                        decoration: InputDecoration(
                          labelText: l.t('titleField'),
                          hintText: l.t('titleHint'),
                          border: const UnderlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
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
                              onSelected: configured && !_busy
                                  ? (_) => setState(() => _side = s)
                                  : null,
                              selectedColor: PaperInk.paperDeep,
                              backgroundColor: PaperInk.printWhite,
                              side: const BorderSide(color: PaperInk.paperEdge),
                              labelStyle: const TextStyle(
                                  fontFamily: Fonts.ui, fontSize: 13),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      InkButton(
                        label:
                            _busy ? l.t('saving') : l.t('createSharedButton'),
                        icon: Icons.group_add_outlined,
                        onTap: (_busy || !configured) ? null : _create,
                      ),
                    ],
                  ),
                ),
              if (_createdCode != null) ...[
                const SizedBox(height: 22),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: PaperInk.printWhite,
                    border: Border.all(
                        color: PaperInk.redPen.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.t('yourCode'),
                        style: const TextStyle(
                          fontFamily: Fonts.ui,
                          fontSize: 12.5,
                          color: PaperInk.inkFaint,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: SelectableText(
                          _createdCode!,
                          style: const TextStyle(
                            fontFamily: Fonts.ui,
                            fontSize: 26,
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
                          height: 1.7,
                          color: PaperInk.inkSoft,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: InkButton(
                              label: l.t('copyCode'),
                              icon: Icons.copy_rounded,
                              onTap: _copyCode,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: InkButton(
                              label: l.t('shareCode'),
                              icon: Icons.share_outlined,
                              filled: true,
                              onTap: _shareCode,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
