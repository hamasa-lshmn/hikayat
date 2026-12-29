import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/cloud.dart';
import '../data/models.dart';
import '../i18n.dart';
import '../theme.dart';
import 'widgets.dart';

/// Who is in a shared album, plus the invite code. The owner can remove people.
class MembersPage extends StatefulWidget {
  final Album album;
  const MembersPage({super.key, required this.album});

  @override
  State<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<MembersPage> {
  CloudState? _cloud;
  bool _loading = true;
  bool _failed = false;
  String? _removing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String? get _token => widget.album.cloudToken;

  Future<void> _load() async {
    final token = _token;
    if (token == null || token.isEmpty || !Cloud.configured) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
      return;
    }
    try {
      final st = await Cloud.state(token);
      if (!mounted) return;
      setState(() {
        _cloud = st;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _copyCode() async {
    final code = widget.album.inviteCode ?? _cloud?.inviteCode ?? '';
    if (code.isEmpty) return;
    final l = LocaleScope.read(context);
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('codeCopied'))));
  }

  Future<void> _remove(CloudMember m) async {
    final l = LocaleScope.read(context);
    final token = _token;
    if (token == null || _removing != null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaperInk.paper,
        title: Text(m.name),
        content: Text(l.t('removeMemberConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.t('removeMember'),
                style: const TextStyle(color: PaperInk.redPen)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _removing = m.id);
    try {
      await Cloud.removeMember(token, m.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('memberRemoved'))));
      await _load();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('membersLoadFailed'))));
    } finally {
      if (mounted) setState(() => _removing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final st = _cloud;
    return Scaffold(
      appBar: AppBar(title: Text(l.t('members'))),
      body: Paper(
        child: RefreshIndicator(
          color: PaperInk.redPen,
          backgroundColor: PaperInk.paper,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
            children: [
              Text(
                l.t('membersHint'),
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12.5,
                  height: 1.7,
                  color: PaperInk.inkSoft,
                ),
              ),
              const SizedBox(height: 16),
              _codeStrip(l),
              const SizedBox(height: 18),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 1.6, color: PaperInk.inkFaint),
                    ),
                  ),
                )
              else if (_failed || st == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  child: Text(
                    l.t('membersLoadFailed'),
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontSize: 13,
                      height: 1.7,
                      color: PaperInk.inkSoft,
                    ),
                  ),
                )
              else
                for (final m in st.members) _memberRow(l, st, m),
            ],
          ),
        ),
      ),
    );
  }

  Widget _codeStrip(L l) {
    final code = widget.album.inviteCode ?? _cloud?.inviteCode ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: PaperInk.printWhite,
        border: Border.all(color: PaperInk.paperEdge),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.t('inviteCode'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 11.5,
                    color: PaperInk.inkFaint,
                  ),
                ),
                const SizedBox(height: 4),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    code.isEmpty ? '—' : code,
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 3,
                      color: PaperInk.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l.t('copyCode'),
            onPressed: code.isEmpty ? null : _copyCode,
            icon: const Icon(Icons.copy_rounded, color: PaperInk.stampBlue),
          ),
        ],
      ),
    );
  }

  Widget _memberRow(L l, CloudState st, CloudMember m) {
    final isMe = m.id == st.myMemberId;
    final canRemove = st.isOwner && !isMe && !m.isOwner;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: PaperInk.paperDeep.withValues(alpha: 0.55),
        border: Border.all(color: PaperInk.paperEdge),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.name.isEmpty ? l.t('members') : m.name,
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: PaperInk.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (m.isOwner) l.t('ownerBadge'),
                    if (isMe) l.t('youBadge'),
                  ].join(' · '),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 11.5,
                    color: PaperInk.inkFaint,
                  ),
                ),
              ],
            ),
          ),
          if (canRemove)
            TextButton(
              onPressed: _removing == null ? () => _remove(m) : null,
              child: Text(
                l.t('removeMember'),
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12.5,
                  color: PaperInk.redPen,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
