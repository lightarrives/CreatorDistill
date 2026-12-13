import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:creator_roundtable/pages/creator_roundtable/asset_scope_picker.dart';
import 'package:creator_roundtable/pages/creator_roundtable/knowledge_space.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/knowledge_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> author(String name, {bool tagged = true}) => {
      'id': name,
      'name': name,
      'version': 2,
      'content': jsonEncode({
        'methods': [
          for (final id in ['1', '2'])
            {
              'id': id,
              'problem': id == '1' ? 'AI素材自动化$name' : '第二条方法$name',
              'steps': [
                {
                  'action': '素材转码$name$id',
                  'evidence_ids': ['$name$id']
                }
              ]
            }
        ],
        'graph_topics': [
          if (tagged) {'method_id': '1', 'title': 'AI工作流'},
          {'method_id': '2', 'title': '选题$name'}
        ]
      }),
      'evidence': jsonEncode([
        for (final id in ['1', '2']) {'id': '$name$id', 'title': '视频$name$id', 'start_ms': 23000}
      ])
    };

void main() {
  test('标题缺乏线索时按步骤归类，手动调整后重新读取、选范围和恢复', () async {
    SharedPreferences.setMockInitialValues({});
    final row = author('甲', tagged: false);
    final content = jsonDecode(row['content'] as String);
    content['methods'][0]['problem'] = '选择起步方向';
    row['content'] = jsonEncode(content);
    final pending = readKnowledge(row).first;
    expect(pending.topic, '待归类');
    expect(pending.inferred, isFalse);
    content['methods'][0]['steps'][0]['action'] = '进行用户访谈';
    row['content'] = jsonEncode(content);
    final method = readKnowledge(row).first;
    expect(method.topic, '市场调研');
    expect(method.inferred, isTrue);
    await saveLocalTopic(method, '自定义分类');
    final rows = await withLocalTopics([row,author('乙')]);
    final updated = readKnowledge(rows.first).first;
    expect(updated.topic,'自定义分类');
    expect(updated.manual,isTrue);
    expect(readKnowledge(rows.last).first.topic, 'AI工作流');
    expect(knowledgeSources([updated], '测试').single['asset_topics'], ['自定义分类']);
    await saveLocalTopic(updated, '');
    expect(readKnowledge((await withLocalTopics([row])).first).first.topic, '市场调研');
  });

  testWidgets('范围跨主题与博主混选，搜索和展开共享勾选，取消不改变已确认范围', (tester) async {
    await tester.binding.setSurfaceSize(const Size(820, 612));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final experts = [author('甲'), author('乙')];
    var range = AssetRange(experts, '全部知识 · 4 条方法');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (ctx) => TextButton(
                    onPressed: () async {
                      range = await pickAssetRange(ctx, experts, range) ?? range;
                    },
                    child: const Text('选择范围'))))));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    void expectAll() {
      expect(find.text('全部方法 · 共 4 条'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((box) => box.value),
          everyElement(isFalse));
    }

    await tap('选择范围');
    expectAll();
    await tester.tap(find.byTooltip('展开AI工作流，选择方法'));
    await tester.pumpAndSettle();
    expectAll();
    await tester.tap(find.byTooltip('收起AI工作流'));
    await tester.pumpAndSettle();
    await tap('AI工作流');
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(find.text('已选 1 个主题 · 2 条方法'), findsOneWidget);
    await tester.tap(find.byTooltip('展开AI工作流，选择方法'));
    await tester.pumpAndSettle();
    await tap('AI素材自动化乙');
    expect(find.text('已选 1 / 2'), findsOneWidget);
    await tap('AI工作流');
    await tester.enterText(find.byType(TextField), '条方法甲');
    await tester.pumpAndSettle();
    await tap('第二条方法甲');
    expect(find.text('已选 2 个主题 · 3 条方法'), findsOneWidget);
    await tap('确认范围');
    expect(range.sources.first['asset_positions'], [0, 1]);
    expect(range.sources.last['asset_positions'], [0]);
    expect(range.sources.last['evidence'], isNot(contains('乙2')));
    expect(range.sources.first['asset_topics'], ['AI工作流', '选题甲']);
    final saved = range;
    await tester.binding.setSurfaceSize(const Size(720, 398));
    await tap('选择范围');
    expect(find.text('已选 2 个主题 · 3 条方法'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, '甲'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 个主题 · 1 条方法'), findsOneWidget);
    await tap('清空');
    expect(find.text('已选 0 条方法'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, '确认范围')).onPressed, isNull);
    await tap('取消');
    expect(range, same(saved));
    await tap('选择范围');
    await tap('全部方法');
    expectAll();
    await tap('确认范围');
    expect(range.sources, experts);
    await tap('选择范围');
    expectAll();
    await tester.binding.setSurfaceSize(const Size(820, 612));
    await tester.pumpAndSettle();
    await tap('选题甲');
    await tap('确认范围');
    expect(range.sources, hasLength(1));
    await tap('选择范围');
    await tap('全部方法');
    expectAll();
    await tester.tap(find.widgetWithText(FilterChip, '乙'));
    await tester.pumpAndSettle();
    await tap('选题甲');
    await tap('确认范围');
    await tap('选择范围');
    await tap('全部方法');
    expect(find.text('全部方法 · 共 2 条'), findsOneWidget);
    await tap('取消');
    expect(tester.takeException(), isNull);
  });

  testWidgets('个人星图在当前主题上追加、移除和清空，完成后保留范围', (tester) async {
    late List<Map<String, Object?>> Function() range;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: KnowledgeSpace(
                experts: [author('甲')],
                personal: true,
                onOpenWork: (_, __) {},
                onNetwork: () {},
                workbench: (sources, label, limited) {
                  range = sources;
                  return Text(label);
                },
                empty: const SizedBox()))));
    Future<void> tap(String tip) async {
      await tester.tap(find.byTooltip(tip));
      await tester.pumpAndSettle();
    }

    await tap('用 AI工作流 生成');
    await tap('多选主题');
    await tap('加入 选题甲');
    expect(range().single['asset_positions'], [0, 1]);
    expect(find.text('AI工作流、选题甲 · 2 条方法'), findsOneWidget);
    await tap('移除 AI工作流');
    expect(range().single['asset_positions'], [1]);
    await tap('移除 选题甲');
    expect(range(), isEmpty);
    await tap('加入 AI工作流');
    await tap('加入 选题甲');
    await tap('完成多选');
    expect(range().single['asset_positions'], [0, 1]);
    expect(find.byTooltip('查看 选题甲 的方法'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('个人星图选择主题后保留全景，生成仅使用对应方法', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late List<Map<String, Object?>> Function() range;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: KnowledgeSpace(
                experts: [author('甲')],
                personal: true,
                onOpenWork: (_, __) {},
                onNetwork: () {},
                workbench: (sources, label, limited) {
                  range = sources;
                  return SizedBox(height: 196, child: Text(label));
                },
                empty: const SizedBox()))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('用 AI工作流 生成'));
    await tester.pumpAndSettle();
    expect(find.text('AI工作流 · 1 条方法'), findsOneWidget);
    expect(find.byTooltip('用 选题甲 生成'), findsOneWidget);
    expect(range().single['asset_positions'], [0]);
    expect(range().single['content'], isNot(contains('第二条方法')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('一至十位博主按实际人数分组，翻页后可以进入主题', (tester) async {
    for (final count in [1, 2, 3, 4, 5, 10]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: KnowledgeSpace(
                  key: ValueKey(count),
                  experts: List.generate(count, (i) => author('博主$i')),
                  onOpenWork: (_, __) {},
                  onNetwork: () {},
                  workbench: (_, __, ___) => const SizedBox(height: 148),
                  empty: const SizedBox()))));
      await tester.pumpAndSettle();
      if (count > 4) {
        await tester.tap(find.byTooltip('下一组'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('AI工作流 · 点击查看方法'));
      await tester.pumpAndSettle();
      expect(find.text('AI工作流'), findsWidgets);
      expect(tester.takeException(), isNull);
    }
  });
  test('发布分类优先，范围与证据可按冻结版本恢复', () {
    final a = author('甲', tagged: false);
    final rows = readKnowledge(a).toList();
    expect(rows.first.provisional, isTrue);
    expect(rows.first.topic, 'AI工作流');
    expect(rows.last.topic, '选题甲');
    final narrowed = knowledgeSources([rows.last], '选题甲').single;
    expect(jsonDecode(narrowed['evidence'] as String), hasLength(1));
    expect(narrowed['evidence'], contains('视频甲2'));
    expect(narrowed['content'], isNot(contains('AI素材')));
    expect(restrictKnowledge(a, narrowed['asset_positions'] as List<int>, '选题甲'), narrowed);
    expect(() => restrictKnowledge(a, [8], '无效'), throwsFormatException);
    expect(readKnowledge(a), hasLength(2));
    final job = {
      'source_snapshot': jsonEncode([
        {
          'expert_id': '甲',
          'version': 2,
          'asset_positions': [1]
        }
      ])
    };
    expect(matchesKnowledgeSelection(job, [narrowed]), isTrue);
    expect(matchesKnowledgeSelection(job, [a]), isFalse);
    expect(matchesKnowledgeSelection(job, knowledgeSources([rows.first], 'AI工作流')), isFalse);
  });
  testWidgets('共同主题、方法、原片及生成范围联动，搜索后可回全景', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 580));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final rows = [author('甲'), author('乙')];
    String? opened;
    late List<Map<String, Object?>> Function() range;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: KnowledgeSpace(
                experts: rows,
                onOpenWork: (id, e) => opened = '$id-${e["start_ms"]}',
                onNetwork: () {},
                workbench: (sources, label, limited) {
                  range = sources;
                  return Text(label);
                },
                empty: const SizedBox()))));
    await tester.pumpAndSettle();
    expect(find.text('全部知识 · 4 条方法'), findsOneWidget);
    await tester.tap(find.byTooltip('AI工作流 · 点击查看方法'));
    await tester.pumpAndSettle();
    expect(find.text('AI工作流 · 2 条方法'), findsOneWidget);
    expect(range(), hasLength(2));
    await tester.tap(find.text('视频甲1'));
    expect(opened, '甲-23000');
    await tester.tap(find.text('+ 仅用这条方法生成'));
    await tester.pumpAndSettle();
    expect(range().single['id'], '甲');
    expect(range().single['evidence'], isNot(contains('甲2')));
    await tester.binding.setSurfaceSize(const Size(720, 398));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索主题或方法'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '第二条方法乙');
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二条方法乙').last);
    await tester.pumpAndSettle();
    expect(find.text('选题乙 · 1 条方法'), findsOneWidget);
    await tester.tap(find.byTooltip('返回全景'));
    await tester.pumpAndSettle();
    expect(range(), rows);
    expect(tester.takeException(), isNull);
  });
}
