import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hekayat/app.dart';
import 'package:hekayat/data/cloud.dart';
import 'package:hekayat/data/db.dart';
import 'package:hekayat/data/models.dart';
import 'package:hekayat/data/repo.dart';
import 'package:hekayat/i18n.dart';
import 'package:hekayat/theme.dart';
import 'package:hekayat/ui/about.dart';
import 'package:hekayat/ui/album.dart';
import 'package:hekayat/ui/join_page.dart';
import 'package:hekayat/ui/photo_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final Uint8List _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

Widget _wrap(AppState state, Widget child) {
  final l = state.l;
  return AppScope(
    state: state,
    child: LocaleScope(
      l: l,
      child: MaterialApp(
        theme: buildTheme(),
        locale: Locale(l.code),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, inner) => Directionality(
          textDirection: l.ar ? TextDirection.rtl : TextDirection.ltr,
          child: inner ?? const SizedBox.shrink(),
        ),
        home: child,
      ),
    ),
  );
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late String emptyAlbumId;
  late String multiAlbumId;

  setUp(() async {
    await Db.resetForTest();
    Repo.clearCache();
    Cloud.debugBaseUrlOverride = null;
    Cloud.runtimeBaseUrl = null;
    tempDir = await Directory.systemTemp.createTemp('hikayat_ui_fixes_');
    Db.setTestRoot(tempDir.path);

    const repo = Repo();
    await repo.ensureMe('منى');
    final emptyAlb = await repo.createAlbum(title: 'ألبوم فاضي', side: 'paternal');
    emptyAlbumId = emptyAlb.id;

    final multiAlb = await repo.createAlbum(title: 'عيلة أبي', side: 'paternal');
    multiAlbumId = multiAlb.id;
    for (final id in const ['p1', 'p2']) {
      final f = File(await Db.abs('photos/$multiAlbumId/$id.png'));
      await f.parent.create(recursive: true);
      await f.writeAsBytes(_tinyPng);
    }
    await repo.insertPhoto(Photo(
      id: 'p1',
      albumId: multiAlbumId,
      relPath: 'photos/$multiAlbumId/p1.png',
      caption: 'الصورة الأولى في الإسكندرية',
      createdAt: 1000,
    ));
    await repo.insertPhoto(Photo(
      id: 'p2',
      albumId: multiAlbumId,
      relPath: 'photos/$multiAlbumId/p2.png',
      caption: 'الصورة الثانية في العيد',
      createdAt: 2000,
    ));
  });

  tearDown(() async {
    Cloud.debugBaseUrlOverride = null;
    Cloud.runtimeBaseUrl = null;
    await Db.resetForTest();
    Repo.clearCache();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> settleDb(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  group('UI fixes: AboutPage server URL, JoinPage offline state, Camera sheet, Photo swipe', () {
    testWidgets('AboutPage lets user configure, edit, and clear the family server URL',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: const L(true), myName: 'منى');
      await tester.pumpWidget(_wrap(state, const AboutPage()));
      await tester.pumpAndSettle();

      expect(find.text('الوضع الأوفلاين (واتساب)'), findsOneWidget);

      final urlField = find.widgetWithText(
        TextField,
        'https://hikayat-api.your-account.workers.dev',
      );
      await tester.enterText(urlField, 'https://hikayat-family.workers.dev');
      await tester.tap(find.text('حفظ').last);
      await settleDb(tester);

      expect(Cloud.runtimeBaseUrl, 'https://hikayat-family.workers.dev');
      expect(find.text('متصل بسيرفر العيلة'), findsOneWidget);
      expect(find.text('مسح (وضع أوفلاين)'), findsOneWidget);

      await tester.tap(find.text('مسح (وضع أوفلاين)'));
      await settleDb(tester);

      expect(Cloud.runtimeBaseUrl, isNull);
      expect(find.text('الوضع الأوفلاين (واتساب)'), findsOneWidget);
    });

    testWidgets('JoinPage disables inputs when offline and enables them once server is configured',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: const L(true), myName: 'منى');
      await tester.pumpWidget(_wrap(state, const JoinPage()));
      await tester.pumpAndSettle();

      final codeField = tester.widget<TextField>(
        find.widgetWithText(TextField, '4F7K-2M9Q'),
      );
      expect(codeField.enabled, isFalse);

      Cloud.runtimeBaseUrl = 'https://hikayat-family.workers.dev';
      await tester.pumpWidget(_wrap(state, const JoinPage()));
      await tester.pumpAndSettle();

      expect(find.text('متصل بسيرفر العيلة'), findsOneWidget);
      expect(find.text('تعديل الرابط'), findsOneWidget);
      final enabledCodeField = tester.widget<TextField>(
        find.widgetWithText(TextField, '4F7K-2M9Q'),
      );
      expect(enabledCodeField.enabled, isTrue);
    });

    testWidgets('AlbumPage add-photos FAB opens Camera + Gallery chooser sheet',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: const L(true), myName: 'منى');
      await tester.pumpWidget(_wrap(state, AlbumPage(albumId: emptyAlbumId)));
      await settleDb(tester);

      await tester.tap(find.text('ضيف صور'));
      await tester.pumpAndSettle();

      expect(find.text('تصوير بالكاميرا'), findsOneWidget);
      expect(find.text('اختيار من المعرض'), findsOneWidget);
    });

    testWidgets('PhotoPage swipes smoothly between album photos with page counter',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: const L(true), myName: 'منى');
      await tester.pumpWidget(_wrap(
        state,
        const PhotoPage(photoId: 'p1', photoIds: ['p1', 'p2']),
      ));
      await settleDb(tester);

      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('الصورة الأولى في الإسكندرية'), findsOneWidget);

      // In RTL PageView, dragging left-to-right (positive dx) advances to the next page.
      await tester.drag(find.byType(PageView), const Offset(350, 0));
      await settleDb(tester);

      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('الصورة الثانية في العيد'), findsOneWidget);
    });
  });
}
