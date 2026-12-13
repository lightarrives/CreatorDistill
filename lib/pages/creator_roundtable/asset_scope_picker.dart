import 'package:flutter/material.dart';

import '../local_workspace/services/local_workspace_store.dart';
import 'creator_roundtable_style.dart';
import 'services/knowledge_scope.dart';

class AssetRange {
  const AssetRange(this.sources, this.label, {this.authorFilter});
  // Only used when reopening the picker. A topic may match fewer authors
  // than the user included in the filter.
  final Set<String>? authorFilter;
  final List<LocalRow> sources;
  final String label;
  String get names => sources.map((s) => s['name']).join('、');

  // Only compare positions within the same published version. Titles and
  // method IDs may repeat, even within a single creator's knowledge base.
  Set<KnowledgeMethod> selectedFrom(List<KnowledgeMethod> methods) {
    final positions = {
      for (final s in sources)
        if (s['asset_positions'] case final List items) (s['id'], s['version']): items.toSet(),
    };
    return {
      for (final m in methods)
        if (positions[(m.creator, m.expert['version'])]?.contains(m.index) == true) m
    };
  }

  factory AssetRange.fromMethods(List<KnowledgeMethod> methods, {Set<String>? authorFilter}) {
    if (methods.isEmpty) return const AssetRange([], '请选择主题或方法');
    final topics = methods.map((m) => m.topic).toSet();
    final prefix =
        topics.length <= 2 ? topics.join('、') : '${topics.take(2).join('、')}等 ${topics.length} 个主题';
    final label =
        methods.length == 1 ? '仅此方法 · ${methods.single.title}' : '$prefix · ${methods.length} 条方法';
    return AssetRange(knowledgeSources(methods, label), label, authorFilter: authorFilter);
  }
}

Future<AssetRange?> pickAssetRange(
        BuildContext context, List<LocalRow> experts, AssetRange selected) =>
    showRoundtableDialog<AssetRange>(
        context: context, builder: (_) => _RangePicker(experts, selected));

class _RangePicker extends StatefulWidget {
  const _RangePicker(this.experts, this.selected);
  final List<LocalRow> experts;
  final AssetRange selected;
  @override
  State<_RangePicker> createState() => _RangePickerState();
}

class _RangePickerState extends State<_RangePicker> {
  late final methods = widget.experts.expand(readKnowledge).toList();
  late final people = widget.selected.authorFilter?.toSet() ??
      (widget.selected.sources.isEmpty ? widget.experts : widget.selected.sources)
          .map((s) => s['id'] as String)
          .toSet();
  late final chosen = widget.selected.selectedFrom(methods);
  late bool all = widget.selected.sources.isNotEmpty &&
      !widget.selected.sources.any((s) => s.containsKey('asset_positions'));
  final expanded = <String>{};
  final search = TextEditingController();
  String query = '';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void toggle(List<KnowledgeMethod> rows) => setState(() {
        all = false;
        if (rows.every(chosen.contains)) {
          chosen.removeAll(rows);
        } else {
          chosen.addAll(rows);
        }
      });

  void apply(List<KnowledgeMethod> selected) {
    if (!all) {
      Navigator.pop(context, AssetRange.fromMethods(selected, authorFilter: Set.unmodifiable(people)));
      return;
    }
    final authors = widget.experts.where((s) => people.contains(s['id'])).toList();
    final name = authors.length == 1
        ? authors.first['name']
        : authors.length == widget.experts.length
            ? '全部知识'
            : '已选 ${authors.length} 位博主';
    Navigator.pop(context, AssetRange(authors, '$name · ${selected.length} 条方法'));
  }

  Widget row(List<KnowledgeMethod> rows, {String? topic}) {
    final count = rows.where(chosen.contains).length;
    final active = count > 0;
    final open = expanded.contains(topic);
    final method = topic == null ? rows.single : null;
    final title = topic ?? method!.title;
    return Padding(
      padding: EdgeInsets.only(left: topic == null && query.isEmpty ? 22 : 0, bottom: 3),
      child: Material(
        color: active ? RoundtablePalette.soft : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => toggle(rows),
          child: Row(children: [
            Checkbox(
                tristate: true,
                value: count == rows.length
                    ? true
                    : count == 0
                        ? false
                        : null,
                onChanged: (_) => toggle(rows),
                visualDensity: VisualDensity.compact),
            const SizedBox(width: 4),
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color:
                                  active ? RoundtablePalette.selectedInk : RoundtablePalette.ink)),
                      if (method != null && (query.isNotEmpty || people.length > 1))
                        Text('${method.name} · ${method.topic}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: _caption)
                    ]))),
            if (topic != null) ...[
              Text(
                  active && count < rows.length
                      ? '已选 $count / ${rows.length}'
                      : '${rows.length} 条方法',
                  style: _caption),
              IconButton(
                  tooltip: open ? '收起$topic' : '展开$topic，选择方法',
                  onPressed: () => setState(() {
                        if (open) {
                          expanded.remove(topic);
                        } else {
                          expanded.add(topic);
                        }
                      }),
                  icon: Icon(open ? Icons.expand_less : Icons.expand_more, size: 18))
            ] else
              const SizedBox(width: 12)
          ]),
        ),
      ),
    );
  }

  static const _caption = TextStyle(color: RoundtablePalette.secondary, fontSize: 12);

  @override
  Widget build(BuildContext context) {
    final filtered = methods.where((m) => people.contains(m.creator)).toList();
    final topics = <String, List<KnowledgeMethod>>{};
    for (final m in filtered) {
      (topics[m.topic] ??= []).add(m);
    }
    final selected = all ? filtered : filtered.where(chosen.contains).toList();
    final count = selected.map((m) => m.topic).toSet().length;
    final usingAll = all && filtered.isNotEmpty;
    final tiles = <WidgetBuilder>[
      if (query.isEmpty)
        for (final e in topics.entries) ...[
          (_) => row(e.value, topic: e.key),
          if (expanded.contains(e.key))
            for (final m in e.value) (_) => row([m])
        ]
      else
        for (final m in filtered)
          if ('${m.title} ${m.topic} ${m.name}'.toLowerCase().contains(query)) (_) => row([m])
    ];
    final unclassified = filtered.where((m) => m.topic == '待归类').length;
    final hint = query.isNotEmpty
        ? '匹配到 ${tiles.length} 条方法'
        : usingAll
            ? unclassified > 0 ? '全部方法含 $unclassified 条待归类方法' : '勾选后，仅使用选中的主题或方法'
            : '主题可多选，展开可单独勾选方法';
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: 494,
        height: widget.experts.length > 1 ? 658 : 606,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(
                  child:
                      Text('选择生成范围', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
              IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, size: 18))
            ]),
            if (widget.experts.length > 1)
              SizedBox(
                  height: 48,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final e in widget.experts)
                      Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                              label: Text('${e['name']}'),
                              selected: people.contains(e['id']),
                              onSelected: (v) => setState(() {
                                    if (v) {
                                      people.add(e['id'] as String);
                                    } else {
                                      people.remove(e['id']);
                                    }
                                  })))
                  ])),
            const SizedBox(height: 6),
            TextField(
                controller: search,
                decoration: InputDecoration(
                    isDense: true,
                    hintText: '搜索主题或方法',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '清除搜索',
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () => setState(() {
                                  search.clear();
                                  query = '';
                                }))),
                onChanged: (v) => setState(() => query = v.trim().toLowerCase())),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(
                  child: Text(hint, style: _caption, maxLines: 1, overflow: TextOverflow.ellipsis)),
              Semantics(
                selected: usingAll,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    backgroundColor: usingAll ? RoundtablePalette.selected : null,
                    foregroundColor: usingAll ? RoundtablePalette.selectedInk : null,
                    side: usingAll ? const BorderSide(color: RoundtablePalette.softLine) : null,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: filtered.isEmpty
                      ? null
                      : () => setState(() {
                            all = true;
                            chosen.clear();
                          }),
                  icon: usingAll ? const Icon(Icons.check_rounded, size: 16) : null,
                  label: const Text('全部方法'),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                  onPressed: selected.isEmpty
                      ? null
                      : () => setState(() {
                            all = false;
                            chosen.clear();
                          }),
                  child: const Text('清空'))
            ]),
            Expanded(
                child: tiles.isEmpty
                    ? Center(
                        child: Text(people.isEmpty ? '请至少选择一位博主' : '没有找到相关方法', style: _caption))
                    : ListView.builder(
                        key: ValueKey(query),
                        itemCount: tiles.length,
                        itemBuilder: (ctx, i) => tiles[i](ctx))),
            const Divider(height: 24),
            Row(children: [
              Expanded(
                  child: Text(
                      selected.isEmpty
                          ? '已选 0 条方法'
                          : all
                              ? '全部方法 · 共 ${selected.length} 条'
                              : '已选 $count 个主题 · ${selected.length} 条方法',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              const SizedBox(width: 10),
              FilledButton(
                  onPressed: selected.isEmpty ? null : () => apply(selected),
                  child: const Text('确认范围'))
            ])
          ]),
        ),
      ),
    );
  }
}
