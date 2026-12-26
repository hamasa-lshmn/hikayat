import 'package:flutter/material.dart';

import '../app.dart';
import '../data/cloud.dart';
import '../i18n.dart';
import '../theme.dart';
import '../ui/widgets.dart';

/// Joining a family album: one code, one name, nothing else.
class JoinPage extends StatefulWidget {
  const JoinPage({super.key});

  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> {
  final _code = TextEditingController();
  final _title = TextEditingController(text: 'عيلة أبي');
  late final TextEditingController _name;
  bool _busy = false;
  String? _createdCode;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: AppScope.of(context).myName ?? '');
  }

  @override
  void dispose() {
    _code.dispose();
    _title.dispose();
    _name.dispose();
    super.dispose();
  }

  String get _pubkey {
    final repo = AppScope.of(context).repo;
    return repo.deviceKey();
  }

  Future<void> _join() async {
    final l = LocaleScope.of(context);
    final state = AppScope.of(context);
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
      final r = await Cloud.join(code: code, name: name, pubkey: _pubkey);
      if (r['error'] != null) {
        setState(() {
          _busy = false;
          _error = l.t('joinBadCode');
        });
        return;
      }
      final token = r['token'] as String;
      final title = (r['title'] as String?) ?? 'حكايات';
      final album = await state.repo.createAlbum(title: title, side: (r['side'] as String?) ?? 'family');
      await state.repo.setSetting('cloud_album', album.id);
      await state.repo.setSetting('cloud_token', token);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '${l.t('joinFailed')} (${e.toString().split(':').first})';
      });
    }
  }

  Future<void> _create() async {
    final l = LocaleScope.of(context);
    final state = AppScope.of(context);
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = l.t('joinNeedsBoth'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await Cloud.createAlbum(
        name: name,
        pubkey: _pubkey,
        title: _title.text.trim().isEmpty ? 'حكايات' : _title.text.trim(),
        side: 'family',
      );
      final token = r['token'] as String;
      final title = (r['title'] as String?) ?? 'حكايات';
      final code = (r['invite_code'] as String?) ?? '';
      final album = await state.repo.createAlbum(title: title, side: 'family');
      await state.repo.setSetting('cloud_album', album.id);
      await state.repo.setSetting('cloud_token', token);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _createdCode = code;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '${l.t('joinFailed')} (${e.toString().split(':').first})';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.t('sharedAlbum'))),
      body: Paper(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
          children: [
            Text(
              l.t('joinTitle'),
              style: const TextStyle(fontFamily: Fonts.ruqaa, fontSize: 28, color: PaperInk.ink),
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
              decoration: InputDecoration(
                labelText: l.t('myName'),
                hintText: l.t('myNameHint'),
                border: const UnderlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              style: const TextStyle(fontFamily: Fonts.ui, fontSize: 20, letterSpacing: 3),
              decoration: InputDecoration(
                labelText: l.t('inviteCode'),
                hintText: '4F7K-2M9Q',
                border: const UnderlineInputBorder(),
              ),
            ),
            const SizedBox(height: 18),
            InkButton(
              label: _busy ? l.t('saving') : l.t('joinButton'),
              icon: Icons.login_rounded,
              filled: true,
              onTap: _busy ? null : _join,
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Text(
                _error!,
                style: const TextStyle(fontFamily: Fonts.ui, fontSize: 13, color: PaperInk.redPen),
              ),
            ],
            const SizedBox(height: 30),
            const Divider(),
            const SizedBox(height: 18),
            Text(
              l.t('createSharedTitle'),
              style: const TextStyle(fontFamily: Fonts.ruqaa, fontSize: 22, color: PaperInk.ink),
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
              decoration: InputDecoration(
                labelText: l.t('titleField'),
                border: const UnderlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            InkButton(
              label: _busy ? l.t('saving') : l.t('createSharedButton'),
              icon: Icons.group_add_outlined,
              onTap: _busy ? null : _create,
            ),
            if (_createdCode != null) ...[
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: PaperInk.printWhite,
                  border: Border.all(color: PaperInk.redPen.withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.t('yourCode'),
                      style: const TextStyle(fontFamily: Fonts.ui, fontSize: 12.5, color: PaperInk.inkFaint),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      _createdCode!,
                      style: const TextStyle(
                        fontFamily: Fonts.ui,
                        fontSize: 26,
                        letterSpacing: 4,
                        color: PaperInk.ink,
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
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
