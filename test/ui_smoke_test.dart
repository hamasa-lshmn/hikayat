import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hekayat/app.dart';
import 'package:hekayat/data/db.dart';
import 'package:hekayat/data/models.dart';
import 'package:hekayat/data/repo.dart';
import 'package:hekayat/i18n.dart';
import 'package:hekayat/theme.dart';
import 'package:hekayat/ui/about.dart';
import 'package:hekayat/ui/album.dart';
import 'package:hekayat/ui/home.dart';
import 'package:hekayat/ui/join_page.dart';
import 'package:hekayat/ui/name_page.dart';
import 'package:hekayat/ui/photo_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// 1x1 transparent PNG so Image.file decodes cleanly in widget tests.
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
  late String albumId;
  late String photoId;

  setUp(() async {
    await Db.resetForTest();
    Repo.clearCache();
    tempDir = await Directory.systemTemp.createTemp('hikayat_ui_test_');
    Db.setTestRoot(tempDir.path);

    const repo = Repo();
    await repo.ensureMe('منى');
    final album = await repo.createAlbum(
      title: 'عيلة أبي',
      side: 'paternal',
      inviteCode: '4F7K-2M9Q',
      remoteId: 'remote-1',
      cloudToken: 'token-12345678901234567890123456789012',
      isOwner: true,
    );
    albumId = album.id;

    final photoFile = File(await Db.abs('photos/$albumId/p1.png'));
    await photoFile.parent.create(recursive: true);
    await photoFile.writeAsBytes(_tinyPng);

    final audioFile = File(await Db.abs('audio/s1.m4a'));
    await audioFile.parent.create(recursive: true);
    await audioFile.writeAsBytes([1, 2, 3, 4]);

    photoId = 'p1';
    await repo.insertPhoto(Photo(
      id: photoId,
      albumId: albumId,
      relPath: 'photos/$albumId/p1.png',
      thumbRelPath: 'photos/$albumId/p1.png',
      caption: 'في بيت جدّي',
      addedBy: 'عمّي حسن',
      createdAt: 1000,
      takenAt: DateTime(1992, 5, 10).millisecondsSinceEpoch,
    ));

    // One photo story + one album story -> total album stories = 2!
    await repo.insertStory(Story(
      id: 'st_photo',
      albumId: albumId,
      photoId: photoId,
      title: 'حكاية الصورة',
      audioRelPath: 'audio/s1.m4a',
      durationMs: 4000,
      recordedBy: 'جدّي',
      createdAt: 2000,
    ));
    await repo.insertStory(Story(
      id: 'st_album',
      albumId: albumId,
      title: 'حكاية الألبوم',
      audioRelPath: 'audio/s1.m4a',
      durationMs: 3000,
      recordedBy: 'منى',
      createdAt: 3000,
    ));
  });

  tearDown(() async {
    await Db.resetForTest();
    Repo.clearCache();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Arabic and English pluralization helpers format counts properly', () {
    const ar = L(true);
    expect(ar.photosCount(1), 'صورة واحدة');
    expect(ar.photosCount(2), 'صورتين');
    expect(ar.photosCount(3), '3 صور');
    expect(ar.photosCount(11), '11 صورة');

    expect(ar.storiesCount(1), 'حكاية واحدة');
    expect(ar.storiesCount(2), 'حكايتين');
    expect(ar.storiesCount(5), '5 حكايات');
    expect(ar.storiesCount(12), '12 حكاية');

    const en = L(false);
    expect(en.photosCount(1), '1 photo');
    expect(en.photosCount(2), '2 photos');
    expect(en.storiesCount(1), '1 story');
    expect(en.storiesCount(2), '2 stories');
  });

  Future<void> settleDb(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  for (final arabic in [true, false]) {
    final tag = arabic ? 'Arabic RTL' : 'English LTR';

    testWidgets('HomePage mounts cleanly without initState AppScope crash ($tag)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: L(arabic), myName: 'منى');
      await tester.pumpWidget(_wrap(state, const HomePage()));
      await settleDb(tester);

      expect(tester.takeException(), isNull);
      // In Arabic, 'عيلة أبي' appears both as the album title and as the 'paternal' stamp.
      expect(find.text('عيلة أبي'), arabic ? findsNWidgets(2) : findsOneWidget);
      final expectedStats =
          '${state.l.photosCount(1)} · ${state.l.storiesCount(2)}';
      expect(find.text(expectedStats), findsOneWidget);
    });

    testWidgets('AlbumPage mounts cleanly and displays total story count + mic badge ($tag)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: L(arabic), myName: 'منى');
      await tester.pumpWidget(_wrap(state, AlbumPage(albumId: albumId)));
      await settleDb(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('عيلة أبي'), arabic ? findsNWidgets(2) : findsOneWidget);
      // Must show TOTAL stories (2), not only album-level stories (1)!
      final expectedStats =
          '${state.l.photosCount(1)} · ${state.l.storiesCount(2)}';
      expect(find.text(expectedStats), findsOneWidget);
      // Mic badge on photo tile with story.
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      // Invite code button for shared album.
      expect(find.byIcon(Icons.vpn_key_outlined), findsOneWidget);
    });

    testWidgets('PhotoPage mounts cleanly with InteractiveViewer and addedBy ($tag)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: L(arabic), myName: 'منى');
      await tester.pumpWidget(_wrap(state, PhotoPage(photoId: photoId)));
      await settleDb(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('في بيت جدّي'), findsOneWidget);
      expect(find.textContaining('عمّي حسن'), findsOneWidget);
      expect(find.text('حكاية الصورة'), findsOneWidget);
    });

    testWidgets('JoinPage mounts cleanly without hardcoded Arabic title in English ($tag)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: L(arabic), myName: 'منى');
      await tester.pumpWidget(_wrap(state, const JoinPage()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(state.l.t('joinTitle')), findsOneWidget);
      if (!arabic) {
        expect(find.text('عيلة أبي'), findsNothing);
      }
      // Family side selector chips exist on JoinPage.
      expect(find.byType(ChoiceChip), findsNWidgets(3));
    });

    testWidgets('AboutPage mounts cleanly with licenses label and safe submit ($tag)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState(l: L(arabic), myName: 'منى');
      await tester.pumpWidget(_wrap(state, const AboutPage()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(state.l.t('licenses')), findsOneWidget);
      // Stale inviteSoon text is gone.
      expect(find.textContaining('التحديث اللي بعده'), findsNothing);
      expect(find.textContaining('next build'), findsNothing);
    });

    testWidgets('NamePage mounts cleanly ($tag)', (tester) async {
      final state = AppState(l: L(arabic));
      await tester.pumpWidget(_wrap(state, const NamePage()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(state.l.t('nameTitle')), findsOneWidget);
    });
  }
}
