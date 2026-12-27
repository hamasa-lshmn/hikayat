import 'package:flutter/material.dart';

import '../app.dart';
import '../i18n.dart';
import '../theme.dart';
import 'widgets.dart';

class NamePage extends StatefulWidget {
  const NamePage({super.key});

  @override
  State<NamePage> createState() => _NamePageState();
}

class _NamePageState extends State<NamePage> {
  final _name = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final trimmed = _name.text.trim();
    if (trimmed.isEmpty || _saving) return;
    setState(() => _saving = true);
    // HekayatApp listens to AppState and switches `home` to HomePage once myName is set,
    // avoiding a double-navigation race.
    await AppScope.read(context).setName(trimmed);
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final state = AppScope.of(context);

    return Scaffold(
      body: Paper(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(26, 20, 26, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: () => state.setLanguage(!state.l.ar),
                    child: Text(state.l.ar ? 'English' : 'العربي'),
                  ),
                ),
                const Spacer(),
                Text(
                  l.t('nameTitle'),
                  style: const TextStyle(
                    fontFamily: Fonts.ruqaa,
                    fontSize: 34,
                    height: 1.3,
                    color: PaperInk.ink,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  l.t('nameWhy'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 14,
                    height: 1.8,
                    color: PaperInk.inkSoft,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  l.t('nameAfter'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 13.5,
                    height: 1.8,
                    color: PaperInk.inkFaint,
                  ),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: _name,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _save(),
                  style: const TextStyle(fontFamily: Fonts.naskh, fontSize: 20),
                  decoration: InputDecoration(
                    hintText: l.t('myNameHint'),
                    border: const UnderlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 26),
                InkButton(
                  label: _saving ? l.t('saving') : l.t('nameNext'),
                  icon: Icons.check_rounded,
                  filled: true,
                  onTap: _saving ? null : _save,
                ),
                const Spacer(flex: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
