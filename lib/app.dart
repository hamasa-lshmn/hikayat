import 'package:flutter/material.dart';

import 'data/repo.dart';
import 'i18n.dart';

class AppState extends ChangeNotifier {
  final Repo repo = const Repo();
  L l = const L(true);
  String? myName;
  bool ready = false;

  Future<void> boot() async {
    final lang = await repo.setting('lang');
    l = L(lang != 'en');
    myName = await repo.myName();
    final seeded = await repo.setting('seeded');
    if (seeded == null) {
      await repo.createAlbum(title: 'عيلة أبي', side: 'paternal');
      await repo.createAlbum(title: 'عيلة أمي', side: 'maternal');
      await repo.setSetting('seeded', '1');
    }
    ready = true;
    notifyListeners();
  }

  Future<void> setLanguage(bool arabic) async {
    l = L(arabic);
    await repo.setSetting('lang', arabic ? 'ar' : 'en');
    notifyListeners();
  }

  Future<void> setName(String name) async {
    myName = name.trim();
    await repo.ensureMe(myName!);
    await repo.setSetting('name', myName!);
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(s != null, 'AppScope missing');
    return s!.notifier!;
  }
}
