import 'dart:async';
import 'dart:io';

import 'package:creator_distill/updates/desktop_update.dart';
import 'package:creator_distill/updates/update_package.dart';
import 'package:creator_distill/updates/update_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Store extends UpdateStore {
  _Store(this.pkg);
  final UpdatePackage pkg;
  final file = File('mock');
  int downloads = 0, installs = 0;
  bool interrupt = false;
  Completer<void>? gate;

  @override
  Future<UpdatePackage> latest(String target) async => pkg;
  @override
  Future<File?> cached(UpdatePackage pkg) async => null;
  @override
  Future<File> download(UpdatePackage pkg, void Function(int) progress) async {
    downloads++;
    progress(2);
    await gate?.future;
    if (interrupt) throw const HttpException('offline');
    return file;
  }

  @override
  Future<void> install(UpdatePackage pkg, File installer) async {
    expect(installer, file);
    installs++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String feed(String target) =>
      File('test/updates/$target.xml').readAsStringSync();
  late DesktopUpdate u;
  late _Store store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store =
        _Store(await UpdatePackage.parse(feed('macos-arm64'), 'macos-arm64'));
    u = DesktopUpdate(store)
      ..target = 'macos-arm64'
      ..version = '1.0.0'
      ..build = 16;
  });
  tearDown(() => u.dispose());
  for (final target in ['macos-arm64', 'macos-x64', 'windows-x64']) {
    test('$target signed feed, CDN rewrite, version guard and file integrity',
        () async {
      final pkg = await UpdatePackage.parse(feed(target), target);
      final mirror = await UpdatePackage.parse(
          feed(target).replaceAll(pkg.github, pkg.mirror), target);
      expect(mirror.digest, pkg.digest);
      expect(pkg.newerThan('1.0.0', 16), isTrue);
      expect(pkg.newerThan('1.0.1', 17), isFalse);
      expect(pkg.newerThan('1.0.10', 14), isFalse);
      expect(pkg.newerThan('0.9.9', 18), isFalse);
      final dir = await Directory.systemTemp.createTemp();
      try {
        final file = await File('${dir.path}/test').writeAsString('test');
        expect(await pkg.matches(file), isTrue);
        await file.writeAsString('Test');
        expect(await pkg.matches(file), isFalse);
        await expectLater(
            UpdateStore().install(pkg, file), throwsFormatException);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  }
  test('reject wrong architecture, forged build, hash and alien host',
      () async {
    final xml = feed(u.target);
    await expectLater(
        UpdatePackage.parse(xml, 'windows-x64'), throwsFormatException);
    for (final bad in [
      xml.replaceAll('>17<', '>18<'),
      xml.replaceAll(store.pkg.digest, 'a' * 64),
      xml.replaceAll('github.com', 'invalid.example'),
      xml.replaceAll('length="4"', 'length="5"')
    ]) {
      await expectLater(
          UpdatePackage.parse(bad, u.target), throwsFormatException);
    }
  });
  test('no silent restart, coalesces checks, waits for running tasks',
      () async {
    String? busy;
    u.busyReason = () => busy;
    await Future.wait([u.check(), u.check()]);
    expect(store.downloads, 1);
    expect(u.ready, isTrue);
    expect(store.installs, 0);
    busy = '正在同步博主作品';
    await u.restart();
    expect(store.installs, 0);
    expect(u.waiting, busy);
    busy = null;
    await Future.wait([u.restart(), u.restart()]);
    expect(store.installs, 1);
  });
  test('manual download after interruption', () async {
    await u.setAutomatic(false);
    expect(
        (await SharedPreferences.getInstance())
            .getBool(DesktopUpdate.preference),
        isFalse);
    await u.check();
    expect(u.phase, UpdatePhase.available);
    store.interrupt = true;
    await u.download();
    expect(u.phase, UpdatePhase.failed);
    store.interrupt = false;
    await u.download();
    expect(u.ready, isTrue);
    expect(store.downloads, 2);
  });
  testWidgets(
      'settings, deferred background download and explicit confirmation',
      (tester) async {
    u.automatic = false;
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SoftwareUpdatePanel(controller: u))));
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本'), findsOneWidget);
    store.gate = Completer<void>();
    await tester.tap(find.text('下载更新'));
    await tester.pump();
    expect(find.text('正在下载更新'), findsOneWidget);
    u.dismiss();
    store.gate!.complete();
    await tester.pumpAndSettle();
    expect(u.visible, isTrue);
    expect(find.text('新版本已就绪'), findsOneWidget);
    await tester.tap(find.text('重启并更新'));
    await tester.pump();
    expect(store.installs, 1);
  });
  testWidgets('busy reminder returns once, dismiss never installs',
      (tester) async {
    u.busyReason = () => '正在解析视频';
    await u.check();
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: ListenableBuilder(
                listenable: u,
                builder: (_, __) => SizedBox(
                    width: 370,
                    child: UpdateStatus(update: u, popover: true))))));
    expect(find.text('等待任务完成'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    expect(u.visible, isFalse);
    u.busyReason = null;
    await tester.pump(const Duration(seconds: 1));
    expect(u.visible, isTrue);
    await tester.tap(find.text('稍后'));
    await tester.pump(const Duration(seconds: 2));
    expect(u.visible, isFalse);
    expect(store.installs, 0);
    await u.restart();
  });
  test('current version never downloads', () async {
    u.version = '1.0.1';
    u.build = 17;
    await u.check();
    expect(u.phase, UpdatePhase.latest);
    expect(store.downloads, 0);
  });
}
