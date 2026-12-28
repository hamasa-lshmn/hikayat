import 'package:flutter/material.dart';

import 'data/cloud.dart';
import 'data/repo.dart';
import 'domain/repositories.dart';
import 'i18n.dart';

class AppState extends ChangeNotifier {
  final FamilyRepository repo;
  L l;
  String? myName;
  bool ready = false;

  AppState({this.repo = const Repo(), this.l = const L(true), this.myName});

  Future<void> boot() async {
    final lang = await repo.setting('lang');
    l = L(lang != 'en');
    myName = await repo.myName();
    final savedUrl = await repo.setting('api_url');
    if (savedUrl != null && Cloud.isValidHttpsUrl(savedUrl)) {
      Cloud.runtimeBaseUrl = savedUrl.trim();
    }
    final seeded = await repo.setting('seeded');
    if (seeded == null) {
      await repo.createAlbum(title: l.t('sidePaternal'), side: 'paternal');
      await repo.createAlbum(title: l.t('sideMaternal'), side: 'maternal');
      await repo.setSetting('seeded', '1');
    }
    ready = true;
    notifyListeners();
  }

  Future<bool> setApiUrl(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      Cloud.runtimeBaseUrl = null;
      await repo.deleteSetting('api_url');
      notifyListeners();
      return true;
    }
    if (!Cloud.isValidHttpsUrl(trimmed)) return false;
    Cloud.runtimeBaseUrl = trimmed;
    await repo.setSetting('api_url', trimmed);
    notifyListeners();
    return true;
  }

  Future<void> setLanguage(bool arabic) async {
    l = L(arabic);
    await repo.setSetting('lang', arabic ? 'ar' : 'en');
    notifyListeners();
  }

  Future<void> setName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    myName = trimmed;
    await repo.ensureMe(trimmed);
    await repo.setSetting('name', trimmed);
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  /// Subscribes [context] to [AppState] updates. Use inside `build()`.
  static AppState of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(s != null, 'AppScope missing');
    return s!.notifier!;
  }

  /// Reads [AppState] without registering a dependency. Safe inside `initState()`
  /// and async/event callbacks.
  static AppState read(BuildContext context) {
    final s = context.getInheritedWidgetOfExactType<AppScope>();
    assert(s != null, 'AppScope missing');
    return s!.notifier!;
  }
}
