import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../local_workspace/services/local_workspace_store.dart';

List<LocalRow> _rows(Object? value) =>
    value is List ? value.whereType<LocalRow>().toList() : const [];

final _titleRules = <String, RegExp>{
  'AI工作流': RegExp('工作流|自动化|AI.*(提效|工具|流程|协作|决策|任务|素材|智能体)', caseSensitive: false),
  '视频剪辑': RegExp('剪辑|剪映|转场'),
  '动效制作': RegExp('动效|动画制作'),
  '配音制作': RegExp('配音|声音克隆'),
  '职业规划': RegExp('职业|入行|择业|职场|跳槽|转行|就业|求职|事业方向|薪资'),
  '组织管理': RegExp('管理|团队|招聘|员工|组织|人才|领导|用人|绩效'),
  '个人成长': RegExp('成长|学习|自我|个人|思维|习惯|认知|心态|时间管理'),
  '商业经营': RegExp('商业|创业|变现|经营|投流|电商|投放|选品|生意|供应链|定价|盈利|企业|带货|获客|销售'),
  '内容创作': RegExp('短视频|博主|内容|文案|自媒体|选题|账号'),
  '人际沟通': RegExp('沟通|关系|社交|人际|表达|谈判'),
  '投资理财': RegExp('投资|理财|股票|资产配置|基金|债券|资产组合|止损'),
  '市场调研': RegExp('市场调研|行业信息|需求验证|用户调研|用户访谈|客户访谈|行业调研|竞品|商机|广告样本|商圈|市场调查'),
  '财务管理': RegExp('成本核算|利润率|毛利|净利|现金流|回款|账期|应收款|费用核算|盈亏|财务'),
  '客户运营': RegExp('客户|复购|私域|客源|客单价|成交|老客|引流|用户留存|转化率'),
  '合作与合规': RegExp('合伙|合作伙伴|签约|股权|纠纷|合同|协议|担保|侵权|合规'),
  '职业发展': RegExp('副业|打工|工资|简历|跳槽|面试|晋升|低薪|实习|学徒|转岗|离职|岗位'),
  '实体经营': RegExp('开店|门店|店铺|摆摊|选址|租金|商铺|进货|批发|加盟|餐饮|店面'),
  '创作与传播': RegExp('爆款|标题|粉丝|直播|流量|投稿|涨粉|脚本|封面|口播|矩阵号'),
};

// Preserve existing categories first. Only infer a missing topic from steps
// when the matched rules agree, and leave ambiguous methods unclassified.
String _topicForMethod(LocalRow method, int index, Map<Object?, String?> published) {
  final topic = _topicFor(published[method['id']], _methodTitle(method, index));
  if (topic != '待归类' || published[method['id']]?.isNotEmpty == true) return topic;
  final steps = _rows(method['steps']).map((s) => s['action']).whereType<String>().join(' ');
  final matches = _titleRules.entries.where((rule) => rule.value.hasMatch(steps)).take(2).toList();
  return matches.length == 1 ? matches.single.key : '待归类';
}

String _topicPreference(LocalRow expert, Map method, int index) {
  final identity = jsonEncode([
    expert['creator_id'] ?? expert['id'],
    method['id'] ?? index,
    method['problem'],
  ]);
  return 'roundtable.topic.v1.${sha256.convert(utf8.encode(identity))}';
}

Future<List<LocalRow>> withLocalTopics(List<LocalRow> experts) async {
  final prefs = await SharedPreferences.getInstance();
  return experts.map((e) {
    final methods = _rows((jsonDecode(e['content'] as String? ?? '{}') as Map)['methods']);
    final overrides = <int, String>{
      for (final (i, m) in methods.indexed)
        if (prefs.getString(_topicPreference(e, m, i)) case final String topic) i: topic,
    };
    if (overrides.isEmpty) return e;
    final local = {...e, 'local_topics': overrides};
    return {...local, 'asset_topics': readKnowledge(local).map((m) => m.topic).toList()};
  }).toList();
}

Future<void> saveLocalTopic(KnowledgeMethod method, String topic) async {
  final prefs = await SharedPreferences.getInstance();
  final methods = _rows((jsonDecode(method.expert['content'] as String) as Map)['methods']);
  final key = _topicPreference(method.expert, methods[method.index], method.index);
  final ok = topic.trim().isEmpty
      ? await prefs.remove(key)
      : await prefs.setString(key, topic.trim());
  if (!ok) throw StateError('主题未保存');
}

class KnowledgeMethod {
  const KnowledgeMethod(
    this.expert,
    this.index,
    this.title,
    this.topic,
    this.provisional,
    this.steps,
    this.sources,
  );
  final LocalRow expert;
  final int index;
  final String title, topic;
  final bool provisional;
  final List<String> steps;
  final List<LocalRow> sources;
  bool get inferred => provisional && topic != '待归类';
  bool get manual => (expert['local_topics'] as Map?)?.containsKey(index) == true;
  String get creator => expert['id'] as String;
  String get name => expert['name'] as String? ?? '博主';
}

Map<Object?, String?> _publishedTopics(Map content) => {
  for (final t in _rows(content['graph_topics']))
    if (t['method_id'] != null) t['method_id']: t['title']?.toString().trim(),
};

String _methodTitle(LocalRow m, int index) => '${m['problem'] ?? m['id'] ?? '方法 ${index + 1}'}';

String _topicFor(String? published, String title) => published == null || published.isEmpty
    ? _titleRules.entries.where((e) => e.value.hasMatch(title)).firstOrNull?.key ?? '待归类'
    : published;

Iterable<KnowledgeMethod> readKnowledge(LocalRow expert) sync* {
  final content = jsonDecode(expert['content'] as String? ?? '{}') as Map;
  final methods = _rows(content['methods']);
  final topics = _publishedTopics(content);
  final evidence = {
    for (final e in _rows(jsonDecode(expert['evidence'] as String? ?? '[]'))) e['id']: e,
  };
  for (final (index, m) in methods.indexed) {
    final title = _methodTitle(m, index);
    final published = topics[m['id']];
    final manual = (expert['local_topics'] as Map?)?[index] as String?;
    final provisional = manual == null && (published == null || published.isEmpty);
    final topic = manual ?? _topicForMethod(m, index, topics);
    final steps = _rows(m['steps']);
    yield KnowledgeMethod(
      expert,
      index,
      title,
      topic,
      provisional,
      [
        for (final step in steps)
          if (step['action'] case final String action) action,
      ],
      [
        for (final id in _references(steps))
          if (evidence[id] case final ref?) ref,
      ],
    );
  }
}

Set<String> _references(List<LocalRow> steps) => {
  for (final step in steps)
    if (step['evidence_ids'] case final List refs) ...refs.whereType<String>(),
};

// Positions are relative to an immutable published version. Older versions may
// repeat method IDs, so a label or an ID alone cannot identify a saved range.
LocalRow restrictKnowledge(LocalRow expert, List<int> positions, String scope) {
  final content = jsonDecode(expert['content'] as String) as Map;
  final methods = _rows(content['methods']);
  if (positions.isEmpty || positions.any((i) => i < 0 || i >= methods.length)) {
    throw const FormatException('当前版本中找不到已选方法');
  }
  final selected = [for (final i in positions) methods[i]];
  final topics = _publishedTopics(content);
  final refs = _references([for (final m in selected) ..._rows(m['steps'])]);
  final evidence = _rows(jsonDecode(expert['evidence'] as String? ?? '[]'));
  return {
    ...expert,
    'asset_positions': positions,
    'asset_topics': <String>[
      for (final i in positions)
        (expert['local_topics'] as Map?)?[i] as String? ?? _topicForMethod(methods[i], i, topics),
    ],
    'asset_scope': scope,
    'content': jsonEncode({'methods': selected}),
    'evidence': jsonEncode(evidence.where((e) => refs.contains(e['id'])).toList()),
  };
}

List<LocalRow> knowledgeSources(List<KnowledgeMethod> methods, String label) {
  final grouped = <String, List<int>>{};
  final experts = <String, LocalRow>{};
  for (final m in methods) {
    experts[m.creator] = m.expert;
    (grouped[m.creator] ??= []).add(m.index);
  }
  return [for (final e in grouped.entries) restrictKnowledge(experts[e.key]!, e.value, label)];
}

// A checkpoint for a different range must never replace a new selection.
bool matchesKnowledgeSelection(LocalRow job, List<LocalRow> experts) {
  final raw = job['source_snapshot'];
  if (raw is! String) return false;
  try {
    final versions = _rows(jsonDecode(raw));
    if (versions.isEmpty || versions.length != experts.length) return false;
    for (final expert in experts) {
      final v = versions.where((v) => v['expert_id'] == expert['id']).firstOrNull;
      if (v == null ||
          v['version'] != expert['version'] ||
          jsonEncode(v['asset_positions']) != jsonEncode(expert['asset_positions'])) {
        return false;
      }
    }
    return true;
  } on FormatException {
    return false;
  }
}
