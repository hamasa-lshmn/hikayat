import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/incoming.dart';
import 'data/storage.dart';
import 'i18n.dart';
import 'theme.dart';
import 'ui/album.dart';
import 'ui/home.dart';
import 'ui/name_page.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> messengerKey =
    GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.boot();
  runApp(ProviderScope(child: HekayatApp(state: state)));
}

class HekayatApp extends StatefulWidget {
  final AppState state;
  const HekayatApp({super.key, required this.state});

  @override
  State<HekayatApp> createState() => _HekayatAppState();
}

class _HekayatAppState extends State<HekayatApp> {
  @override
  void initState() {
    super.initState();
    Incoming.listen(_openIncoming);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final path = await Incoming.takeInitial();
      if (path != null) await _openIncoming(path);
    });
  }

  /// An album file was tapped in WhatsApp: import it and show it right away.
  Future<void> _openIncoming(String path) async {
    final l = widget.state.l;
    try {
      final res = await Storage.importPackage(path);
      if (!mounted) return;
      navigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => AlbumPage(albumId: res.albumId)),
      );
      final who = res.exporter;
      final summary = l.importedSummary(res.photosAdded, res.storiesAdded);
      messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            (who == null || who.isEmpty)
                ? summary
                : '${l.t('fromSender')} $who · $summary',
          ),
        ),
      );
    } catch (_) {
      messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(l.t('importFailed'))),
      );
    } finally {
      // Clean up temporary incoming cache copy once processed.
      try {
        final f = File(path);
        if (f.path.contains('incoming-') && f.existsSync()) {
          await f.delete();
        }
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: AnimatedBuilder(
        animation: widget.state,
        builder: (context, _) {
          final l = widget.state.l;
          return LocaleScope(
            l: l,
            child: MaterialApp(
              title: l.t('appName'),
              debugShowCheckedModeBanner: false,
              theme: buildTheme(),
              navigatorKey: navigatorKey,
              scaffoldMessengerKey: messengerKey,
              locale: Locale(l.code),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => Directionality(
                textDirection: l.ar ? TextDirection.rtl : TextDirection.ltr,
                child: child ?? const SizedBox.shrink(),
              ),
              home: widget.state.myName == null
                  ? const NamePage()
                  : const HomePage(),
            ),
          );
        },
      ),
    );
  }
}
