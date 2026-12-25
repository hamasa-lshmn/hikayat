import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app.dart';
import 'i18n.dart';
import 'theme.dart';
import 'ui/home.dart';
import 'ui/name_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.boot();
  runApp(HekayatApp(state: state));
}

class HekayatApp extends StatelessWidget {
  final AppState state;
  const HekayatApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final l = state.l;
          return LocaleScope(
            l: l,
            child: MaterialApp(
              title: l.t('appName'),
              debugShowCheckedModeBanner: false,
              theme: buildTheme(),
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
              home: state.myName == null ? const NamePage() : const HomePage(),
            ),
          );
        },
      ),
    );
  }
}
