import 'package:flutter/material.dart';

import '../app.dart';
import '../data/cloud.dart';
import '../i18n.dart';
import '../theme.dart';
import 'widgets.dart';

const String kAppVersion = String.fromEnvironment(
  'HIKAYAT_VERSION',
  defaultValue: '0.1.3',
);
const String kBuildCommit = String.fromEnvironment(
  'HIKAYAT_COMMIT',
  defaultValue: 'local',
);
const String kBuildTime = String.fromEnvironment(
  'HIKAYAT_BUILT_AT',
  defaultValue: 'dev',
);

String get kBuildStamp => '$kBuildTime · $kBuildCommit';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final TextEditingController _name;
  late final TextEditingController _serverUrl;
  bool _testingServer = false;
  String? _serverStatus;
  bool _serverStatusOk = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: AppScope.read(context).myName ?? '');
    _serverUrl = TextEditingController(text: Cloud.runtimeBaseUrl ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _serverUrl.dispose();
    super.dispose();
  }

  Future<void> _saveName() async {
    final trimmed = _name.text.trim();
    if (trimmed.isEmpty) return;
    final state = AppScope.read(context);
    final l = LocaleScope.read(context);
    await state.setName(trimmed);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('done'))));
  }

  Future<void> _testServer() async {
    final l = LocaleScope.read(context);
    final raw = _serverUrl.text.trim().isNotEmpty
        ? _serverUrl.text.trim()
        : Cloud.activeBaseUrl;
    if (raw.isEmpty || !Cloud.isValidHttpsUrl(raw)) {
      setState(() {
        _serverStatusOk = false;
        _serverStatus = l.t('invalidHttpsUrl');
      });
      return;
    }
    setState(() {
      _testingServer = true;
      _serverStatus = null;
    });
    final ok = await Cloud.checkHealth(raw);
    if (!mounted) return;
    setState(() {
      _testingServer = false;
      _serverStatusOk = ok;
      _serverStatus = ok ? l.t('serverReachable') : l.t('serverUnreachable');
    });
  }

  Future<void> _saveServer() async {
    final l = LocaleScope.read(context);
    final state = AppScope.read(context);
    final ok = await state.setApiUrl(_serverUrl.text);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _serverStatusOk = false;
        _serverStatus = l.t('invalidHttpsUrl');
      });
      return;
    }
    setState(() {
      _serverStatus = null;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('done'))));
  }

  Future<void> _clearServer() async {
    final l = LocaleScope.read(context);
    final state = AppScope.read(context);
    _serverUrl.clear();
    await state.setApiUrl('');
    if (!mounted) return;
    setState(() {
      _serverStatus = null;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('done'))));
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final state = AppScope.of(context);
    final configured = Cloud.configured;
    final hasRuntime = (Cloud.runtimeBaseUrl ?? '').trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: Text(l.t('about'))),
      body: Paper(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Text(
              l.t('appName'),
              style: const TextStyle(
                fontFamily: Fonts.ruqaa,
                fontSize: 34,
                color: PaperInk.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l.t('tagline'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                letterSpacing: 1.2,
                color: PaperInk.inkSoft,
              ),
            ),
            const SizedBox(height: 26),
            Text(
              l.t('myName'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                color: PaperInk.inkFaint,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _name,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(hintText: l.t('myNameHint')),
              onSubmitted: (_) => _saveName(),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _saveName,
                child: Text(l.t('save')),
              ),
            ),
            const Divider(height: 34),
            Text(
              l.t('language'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                color: PaperInk.inkFaint,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final ar in const [true, false])
                  ChoiceChip(
                    label: Text(ar ? l.t('arabic') : l.t('english')),
                    selected: state.l.ar == ar,
                    onSelected: (_) => state.setLanguage(ar),
                    selectedColor: PaperInk.paperDeep,
                    backgroundColor: PaperInk.printWhite,
                    side: const BorderSide(color: PaperInk.paperEdge),
                    labelStyle:
                        const TextStyle(fontFamily: Fonts.ui, fontSize: 13),
                  ),
              ],
            ),
            const Divider(height: 34),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.t('familyServer'),
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontSize: 12.5,
                      color: PaperInk.inkFaint,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: PaperInk.paperDeep,
                    border: Border.all(color: PaperInk.paperEdge),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    configured
                        ? l.t('familyServerConnected')
                        : l.t('familyServerOffline'),
                    style: TextStyle(
                      fontFamily: Fonts.ui,
                      fontSize: 11,
                      color: configured ? PaperInk.stampBlue : PaperInk.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              l.t('familyServerHint'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                height: 1.65,
                color: PaperInk.inkSoft,
              ),
            ),
            if (!hasRuntime && Cloud.hasBuildTimeUrl) ...[
              const SizedBox(height: 6),
              Text(
                '${l.t('familyServerBuiltIn')}: ${Cloud.activeBaseUrl}',
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12,
                  color: PaperInk.stampBlue,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                controller: _serverUrl,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                style: const TextStyle(fontFamily: Fonts.ui, fontSize: 13.5),
                decoration: const InputDecoration(
                  hintText: 'https://hikayat-api.your-account.workers.dev',
                  border: UnderlineInputBorder(),
                ),
                onSubmitted: (_) => _saveServer(),
              ),
            ),
            if (_serverStatus != null) ...[
              const SizedBox(height: 6),
              Text(
                _serverStatus!,
                style: TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12,
                  color: _serverStatusOk ? PaperInk.stampBlue : PaperInk.redPen,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              children: [
                if (hasRuntime)
                  TextButton(
                    onPressed: _testingServer ? null : _clearServer,
                    child: Text(
                      l.t('clearServer'),
                      style: const TextStyle(color: PaperInk.redPen),
                    ),
                  ),
                TextButton(
                  onPressed: _testingServer ? null : _testServer,
                  child: Text(
                    _testingServer
                        ? l.t('testingConnection')
                        : l.t('testConnection'),
                    style: const TextStyle(color: PaperInk.stampBlue),
                  ),
                ),
                TextButton(
                  onPressed: _testingServer ? null : _saveServer,
                  child: Text(l.t('save')),
                ),
              ],
            ),
            const Divider(height: 34),
            Text(
              l.t('members'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                color: PaperInk.inkFaint,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              state.myName ?? l.t('justMe'),
              style: const TextStyle(
                fontFamily: Fonts.naskh,
                fontSize: 17,
                color: PaperInk.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l.t('sharedHint'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                height: 1.7,
                color: PaperInk.inkSoft,
              ),
            ),
            const Divider(height: 34),
            _kv(l.t('version'), kAppVersion),
            _kv(l.t('build'), kBuildStamp),
            const SizedBox(height: 22),
            InkButton(
              label: l.t('licenses'),
              icon: Icons.article_outlined,
              onTap: () => showLicensePage(
                context: context,
                applicationName: l.t('appName'),
                applicationVersion: kAppVersion,
              ),
            ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            SizedBox(
              width: 90,
              child: Text(
                k,
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12.5,
                  color: PaperInk.inkFaint,
                ),
              ),
            ),
            Expanded(
              child: Text(
                v,
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 13,
                  color: PaperInk.ink,
                ),
              ),
            ),
          ],
        ),
      );
}
