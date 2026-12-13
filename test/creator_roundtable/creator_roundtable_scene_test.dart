import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/config/client_assets.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_roundtable_scene.dart';
import 'package:creator_roundtable/pages/creator_roundtable/studio_scene.dart';

void main() {
  test('八个稳定席位的名牌与人物完整位于场景内，桌子随人数分档', () {
    double previous = 0;
    for (var count = 0; count <= 8; count++) {
      final geometry = RoundtableGeometry(count);
      expect(geometry.tableScale, greaterThanOrEqualTo(previous));
      previous = geometry.tableScale;
      expect(geometry.seat(7).height, greaterThan(geometry.seat(5).height));
      expect(geometry.seat(5).height, greaterThan(geometry.seat(3).height));
      expect(geometry.seat(3).height, greaterThan(geometry.seat(1).height));
      expect(geometry.seat(7).bottom, greaterThan(geometry.seat(5).bottom));
      expect(geometry.seat(5).bottom, greaterThan(geometry.seat(3).bottom));
      expect(geometry.seat(3).bottom, greaterThan(geometry.seat(1).bottom));
      for (final pair in const [(0, 1), (2, 3), (4, 5), (6, 7)]) {
        expect(
          geometry.seat(pair.$1).center.dx + geometry.seat(pair.$2).center.dx,
          closeTo(1.0, 1e-6),
        );
        expect(
          geometry.seat(pair.$1).bottom,
          closeTo(geometry.seat(pair.$2).bottom, 1e-6),
        );
      }
      final bounds = const Rect.fromLTWH(0, 0, 1, 1);
      for (var slot = 0; slot < 8; slot++) {
        for (final rect in [geometry.seat(slot), geometry.badge(slot)]) {
          expect(bounds.contains(rect.topLeft), isTrue);
          expect(bounds.contains(rect.bottomRight), isTrue);
        }
      }
      final badges = [
        for (var slot = 0; slot < 8; slot++) geometry.badge(slot)
      ];
      for (var i = 0; i < badges.length; i++) {
        for (var j = i + 1; j < badges.length; j++) {
          expect(badges[i].overlaps(badges[j]), isFalse,
              reason: 'count=$count slots=$i,$j');
        }
      }
    }
    expect(RoundtableGeometry(4).tableScale,
        greaterThan(RoundtableGeometry(3).tableScale));
    expect(RoundtableGeometry(7).tableScale,
        greaterThan(RoundtableGeometry(6).tableScale));
  });

  test('席位地面投影覆盖脚底接触点，桌影与桌脚投影保持在场景内', () {
    const bounds = Rect.fromLTWH(0, 0, 1, 1);
    for (final count in [1, 4, 8]) {
      final geometry = RoundtableGeometry(count);
      expect(bounds.contains(geometry.tableShadow.topLeft), isTrue);
      expect(bounds.contains(geometry.tableShadow.bottomRight), isTrue);
      for (final side in const [-1, 1]) {
        final foot = geometry.tableFoot(side);
        expect(bounds.contains(foot.topLeft), isTrue);
        expect(bounds.contains(foot.bottomRight), isTrue);
      }
      for (var slot = 0; slot < 8; slot++) {
        final shadow = geometry.chairShadow(slot);
        final contact = geometry.seat(slot).bottomCenter;
        expect(shadow.contains(contact), isTrue, reason: 'slot=$slot');
        expect(bounds.contains(shadow.topLeft), isTrue);
        expect(bounds.contains(shadow.bottomRight), isTrue);
      }
    }
  });

  test('少人时镜头拉近，宽窄窗口都能容纳入座人物和名牌', () {
    for (final viewport in [
      const Size(940, 680),
      const Size(480, 650),
      const Size(1024, 360),
    ]) {
      const bottomControlsHeight = 56.0;
      final single =
          RoundtableGeometry(1).framing(viewport, [0], bottomControlsHeight);
      final full = RoundtableGeometry(8)
          .framing(viewport, List.generate(8, (i) => i), bottomControlsHeight);
      expect(single.width, greaterThan(full.width));
      for (final slots in [
        [0],
        [7],
        [1, 2],
        [0, 3, 6, 7],
        List.generate(8, (i) => i),
      ]) {
        final geometry = RoundtableGeometry(slots.length);
        final art = geometry.framing(viewport, slots, bottomControlsHeight);
        for (final slot in slots) {
          for (final rect in [geometry.seat(slot), geometry.badge(slot)]) {
            expect(art.left + rect.left * art.width, greaterThanOrEqualTo(0));
            expect(art.left + rect.right * art.width,
                lessThanOrEqualTo(viewport.width));
            expect(art.top + rect.top * art.height,
                greaterThanOrEqualTo(56 - .001));
            expect(art.top + rect.bottom * art.height,
                lessThanOrEqualTo(viewport.height - bottomControlsHeight));
          }
        }
      }
    }
  });

  testWidgets('人数切换保持席位身份，缩放复位，小窗口无溢出', (tester) async {
    final previous = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = previous);
    Widget scene(int count, Size size) => MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: size,
              child: CreatorRoundtableScene(
                portraits: const {},
                badges: {
                  for (var i = 0; i < count; i++)
                    i: TextButton(onPressed: () {}, child: Text('专家 $i'))
                },
              ),
            ),
          ),
        );
    for (final count in [0, 1, 3, 4, 6, 7, 8, 3]) {
      await tester.pumpWidget(scene(count, const Size(780, 488)));
      await tester.pumpAndSettle();
      for (var i = 0; i < count; i++) {
        expect(find.byKey(ValueKey('roundtable-seat-$i')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
    final room = find.byKey(const ValueKey('roundtable-scene'));
    final table = find.byKey(const ValueKey('roundtable-table-0'));
    final roomBounds = tester.getRect(room);
    final tableWidth = tester.getRect(table).width;
    await tester.tap(find.byTooltip('缩小圆桌'));
    await tester.pump();
    expect(find.text('83%'), findsOneWidget);
    expect(tester.getRect(table).width, lessThan(tableWidth));
    expect(tester.getRect(room), roomBounds);
    for (var step = 0; step < 3; step++) {
      await tester.tap(find.byTooltip('缩小圆桌'));
      await tester.pump();
    }
    expect(find.text('60%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('roundtable-zoom-reset')));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    expect(tester.getRect(table).width, closeTo(tableWidth, .001));
    await tester.tap(find.byTooltip('放大圆桌'));
    await tester.pump();
    expect(find.text('120%'), findsOneWidget);
    final zoomedTable = tester.getRect(table);
    final stage = find.byKey(const ValueKey('roundtable-viewer'));
    await tester.dragFrom(tester.getRect(stage).center + const Offset(0, 90),
        const Offset(115, -55));
    await tester.pumpAndSettle();
    expect(tester.getRect(table), zoomedTable);
    expect(find.text('120%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('roundtable-zoom-reset')));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    await tester.pumpWidget(scene(8, const Size(360, 225)));
    await tester.pumpAndSettle();
    expect(find.byType(IconButton), findsNWidgets(2));
    expect(find.byKey(const ValueKey('roundtable-table-2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空缺席位保留身份，可点击；跨档复位且尊重减少动画', (tester) async {
    final previous = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = previous);
    final tapped = <int>[];
    Widget scene(List<int> slots) => MaterialApp(
            home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Center(
              child: SizedBox(
            width: 780,
            height: 488,
            child: CreatorRoundtableScene(portraits: const {}, badges: {
              for (final slot in slots)
                slot: TextButton(
                    onPressed: () => tapped.add(slot),
                    child: Text('seat $slot')),
            }),
          )),
        ));
    await tester.pumpWidget(scene([0, 1, 2, 3, 4, 5, 6, 7]));
    await tester.pumpAndSettle();
    for (var slot = 0; slot < 8; slot++) {
      await tester.tap(find.text('seat $slot'));
    }
    expect(tapped, [0, 1, 2, 3, 4, 5, 6, 7]);
    final seat = find.byKey(const ValueKey('roundtable-seat-7'));
    final position = tester.getRect(seat);
    final identity = tester.element(seat);
    await tester.pumpWidget(scene([0, 2, 3, 4, 5, 6, 7]));
    await tester.pumpAndSettle();
    expect(tester.getRect(seat), position);
    expect(tester.element(seat), same(identity));
    await tester.tap(find.byTooltip('放大圆桌'));
    await tester.pump();
    expect(find.text('120%'), findsOneWidget);
    await tester.pumpWidget(scene([0, 6, 7]));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    expect(tester.widget<AnimatedPositioned>(seat).duration, Duration.zero);
    expect(find.text('seat 6'), findsOneWidget);
    expect(find.text('seat 7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('圆桌根据入座人数选择桌面，切换布局后保留全部名牌', (tester) async {
    final previous = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = previous);
    for (final (count, desk) in [(3, 3), (4, 5), (5, 5), (6, 8), (8, 8)]) {
      await tester.pumpWidget(MaterialApp(
        home: StudioScene(
          portraits: {for (var i = 0; i < count; i++) i: null},
          badges: {for (var i = 0; i < count; i++) i: Text('席位 $i')},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.image(AssetImage('assets/images/studio_desk$desk.png')),
          findsOneWidget);
      expect(find.textContaining('席位 '), findsNWidgets(count));
      expect(tester.takeException(), isNull);
    }
  });
}
