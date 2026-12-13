import '../../updates/desktop_update.dart';
import '../../updates/update_widgets.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';
import 'package:zhiban_ui/themes/app_theme.dart';

import 'package:creator_distill/config/color_config.dart';
import 'package:creator_distill/routes/route_paths.dart';
import 'package:zhiban_ui/utils/platform_utils.dart';
import 'package:zhiban_ui/widgets/ui_dropdown_menu.dart';
import 'package:zhiban_ui/widgets/ui_field_style.dart';
import 'package:creator_distill/widgets/ui/ui_page_bar.dart';
import 'package:zhiban_ui/widgets/ui_search_field.dart';

import '../creator_roundtable/creator_roundtable_style.dart';
import 'model_service_constants.dart';
import 'models/ai_provider_config.dart';
import 'models/roundtable_default_models.dart';
import 'providers/model_service_providers.dart';
import 'services/model_catalog_loader.dart';
import 'services/provider_row_order.dart';
import 'services/roundtable_media_storage.dart';
import 'widgets/add_provider_dialog.dart';
import 'widgets/provider_detail_panel.dart';
import 'widgets/provider_list_tile.dart';
import 'widgets/roundtable_default_models_panel.dart';
import 'widgets/roundtable_media_storage_panel.dart';

/// 「模型服务」是独立页面，和「设置」一样通过路由跳转打开，不用 Dialog 承载。
///
/// 桌面端在同一个页面内左右分栏（服务商列表 / 详情）。
/// 当 [roundtableOnly] 为 true 时，按博主圆桌限定模式仅允许配置蜂桥（BeeBridge）、
/// 深度求索（DeepSeek）、火山引擎与阿里云百炼，并提供 Cherry Studio 风格的「默认模型」配置入口。
class ModelServicePage extends ConsumerWidget {
  const ModelServicePage({super.key, this.roundtableOnly = false});

  final bool roundtableOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncProviders = ref.watch(modelProvidersProvider);
    final asyncCatalog = ref.watch(modelCatalogProvider);
    final persistedOrder =
        ref.watch(providerOrderProvider).value ?? const <String>[];
    final catalog = asyncCatalog.value;
    final providers = asyncProviders.value ?? const <AiProviderConfig>[];
    final allRows = catalog == null
        ? const <ProviderRow>[]
        : sortProviderRows(
            localProviders: providers,
            catalogProviders: catalog.providers,
            persistedOrder: persistedOrder,
          );
    final rows = roundtableOnly ? _filterRoundtableRows(allRows) : allRows;

    final selection = ref.watch(selectedModelServiceSelectionProvider);
    final defaultsSelected =
        roundtableOnly && (selection?.isRoundtableDefaults ?? false);
    final mediaStorageSelected =
        roundtableOnly && (selection?.isRoundtableMediaStorage ?? false);
    final updateSelected = roundtableOnly && (selection?.isSoftwareUpdate ?? false);
    final activeIndex = (defaultsSelected || mediaStorageSelected || updateSelected)
        ? -1
        : _activeProviderIndex(rows, selection);
    final activeSelection = updateSelected
        ? const ModelServiceSelection.softwareUpdate()
        : defaultsSelected
        ? const ModelServiceSelection.roundtableDefaults()
        : mediaStorageSelected
            ? const ModelServiceSelection.roundtableMediaStorage()
            : (activeIndex < 0
                ? null
                : _selectionForProviderRow(rows[activeIndex]));

    void selectNext(ModelServiceSelection next) {
      ref.read(selectedModelServiceSelectionProvider.notifier).state = next;
    }

    void jumpToCatalogProvider(String catalogId) {
      for (final row in rows) {
        final cid = row.provider?.catalogId ?? row.catalogEntry?.id;
        if (cid == catalogId) {
          selectNext(_selectionForProviderRow(row));
          return;
        }
      }
    }

    if (roundtableOnly) {
      final defaults = ref.watch(roundtableDefaultModelsProvider).value ??
          const RoundtableDefaultModels();
      final mediaStorage = ref.watch(roundtableMediaStorageProvider).value;
      final mediaStorageCustom = mediaStorage?.isCustom ?? false;
      final allowedSet = kRoundtableAllowedCatalogIds.toSet();
      final enabledCount = rows.where((row) => row.enabled).length;
      final distillResolved = effectiveRoundtableTextModel(
        defaults.distillModel,
        providers,
        allowedCatalogIds: allowedSet,
      );
      final portraitResolved = effectiveRoundtablePortraitModel(
        defaults.portraitModel,
        providers,
        catalog: catalog,
        allowedCatalogIds: allowedSet,
      );
      final defaultSetCount = (distillResolved != null ? 1 : 0) +
          (portraitResolved != null ? 1 : 0);

      final inherited = Theme.of(context);
      final theme = inherited.brightness == Brightness.dark
          ? applyRoundtableTheme(inherited)
          : applyRoundtableTheme(AppTheme.dark());
      final page = Scaffold(
        backgroundColor: RoundtablePalette.canvas,
        appBar: _buildRoundtableAppBar(context, enabledCount),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 640;
              final detail = activeSelection == null
                  ? const _EmptyDetailPlaceholder()
                  : activeSelection.isRoundtableDefaults
                      ? RoundtableDefaultModelsPanel(
                          allowedCatalogIds: allowedSet,
                          onJumpToProviderCatalog: jumpToCatalogProvider,
                        )
                      : activeSelection.isSoftwareUpdate
                          ? const SoftwareUpdatePanel()
                          : activeSelection.isRoundtableMediaStorage
                          ? const RoundtableMediaStoragePanel()
                          : buildModelServiceDetailPanel(
                              activeSelection,
                              roundtableMode: true,
                              onOpenDefaultModels: () => selectNext(
                                const ModelServiceSelection
                                    .roundtableDefaults(),
                              ),
                              onMaterialized: (id) =>
                                  selectNext(ModelServiceSelection.local(id)),
                            );

              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _RoundtableCompactNavBar(
                      rows: rows,
                      activeIndex: activeIndex,
                      defaultsSelected: defaultsSelected,
                      mediaStorageSelected: mediaStorageSelected,
                      updateSelected: updateSelected,
                      mediaStorageCustom: mediaStorageCustom,
                      defaultSetCount: defaultSetCount,
                      onSelect: selectNext,
                    ),
                    const Divider(height: 1),
                    Expanded(child: detail),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 232,
                    child: _RoundtableModelServiceSidebar(
                      rows: rows,
                      catalog: asyncCatalog,
                      activeIndex: activeIndex,
                      defaultsSelected: defaultsSelected,
                      mediaStorageSelected: mediaStorageSelected,
                      updateSelected: updateSelected,
                      mediaStorageCustom: mediaStorageCustom,
                      defaultSetCount: defaultSetCount,
                      onSelect: selectNext,
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: detail),
                ],
              );
            },
          ),
        ),
      );
      return Theme(
        data: theme.copyWith(
          // UiSwitch and the service links still read primaryColor directly.
          primaryColor: RoundtablePalette.accent,
          appBarTheme: theme.appBarTheme.copyWith(
            centerTitle: false,
            backgroundColor: RoundtablePalette.canvas,
            surfaceTintColor: Colors.transparent,
            shape:
                const Border(bottom: BorderSide(color: RoundtablePalette.line)),
          ),
          dividerColor: RoundtablePalette.line,
          iconTheme: const IconThemeData(color: RoundtablePalette.secondary),
        ),
        child: page,
      );
    }

    final page = Scaffold(
      backgroundColor: ColorConfig.pageBackground,
      appBar: const UiPageBar(title: '模型服务'),
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 280,
              child: ModelServiceProviderListPane(
                rows: rows,
                catalog: asyncCatalog,
                activeIndex: activeIndex,
                onSelect: selectNext,
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: activeSelection == null
                  ? const _EmptyDetailPlaceholder()
                  : buildModelServiceDetailPanel(
                      activeSelection,
                      onMaterialized: (id) =>
                          selectNext(ModelServiceSelection.local(id)),
                    ),
            ),
          ],
        ),
      ),
    );
    return ModelServicePageTheme(child: page);
  }
}

List<ProviderRow> _filterRoundtableRows(List<ProviderRow> rows) {
  final byCatalogId = <String, ProviderRow>{};
  for (final row in rows) {
    final cid = row.provider?.catalogId ?? row.catalogEntry?.id;
    if (isRoundtableAllowedCatalogId(cid)) {
      byCatalogId.putIfAbsent(cid!, () => row);
    }
  }
  return <ProviderRow>[
    for (final cid in kRoundtableAllowedCatalogIds)
      if (byCatalogId[cid] != null) byCatalogId[cid]!,
  ];
}

PreferredSizeWidget _buildRoundtableAppBar(
    BuildContext context, int enabledCount) {
  // Keep the macOS window buttons clear without a second empty title bar.
  final inset = PlatformUtils.isMacOS ? 84.0 : 12.0;
  return UiPageBar(
    leadingWidth: inset + 108,
    leading: Padding(
      padding: EdgeInsets.only(left: inset),
      child: Center(
        child: TextButton.icon(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(RoutePaths.roundtable);
            }
          },
          style: TextButton.styleFrom(
            foregroundColor: RoundtablePalette.secondary,
            backgroundColor: Colors.transparent,
            side: BorderSide.none,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          icon: const Icon(CupertinoIcons.chevron_left, size: 16),
          label: const Text('博主圆桌', style: TextStyle(fontSize: 14)),
        ),
      ),
    ),
    titleWidget: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
            padding: EdgeInsets.only(right: 14),
            child: Text('/',
                style:
                    TextStyle(fontSize: 15, color: RoundtablePalette.muted))),
        Text('配置',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: RoundtablePalette.ink)),
      ],
    ),
    actions: [
      if (MediaQuery.sizeOf(context).width >=
          (PlatformUtils.isWindows ? 680 : 520))
        Padding(
          padding: const EdgeInsets.only(right: 24),
          child: Text('已启用 $enabledCount 个服务商',
              style: const TextStyle(
                  fontSize: 12, color: RoundtablePalette.muted)),
        ),
    ],
  );
}

int _activeProviderIndex(
  List<ProviderRow> rows,
  ModelServiceSelection? selection,
) {
  if (rows.isEmpty) return -1;
  if (selection == null ||
      selection.isRoundtableDefaults ||
      selection.isRoundtableMediaStorage) {
    return 0;
  }

  final index = rows.indexWhere((row) {
    if (row.provider != null) return row.provider!.id == selection.localId;
    return selection.localId == null &&
        row.catalogEntry!.id == selection.catalogEntry?.id;
  });
  return index < 0 ? 0 : index;
}

ModelServiceSelection _selectionForProviderRow(ProviderRow row) {
  if (row.provider != null) {
    return ModelServiceSelection.local(row.provider!.id);
  }
  return ModelServiceSelection.draft(row.catalogEntry!);
}

Widget buildModelServiceDetailPanel(
  ModelServiceSelection selection, {
  required ValueChanged<String> onMaterialized,
  bool roundtableMode = false,
  VoidCallback? onOpenDefaultModels,
}) {
  return selection.localId != null
      ? ProviderDetailPanel.existing(
          providerId: selection.localId!,
          onMaterialized: onMaterialized,
          roundtableMode: roundtableMode,
          onOpenDefaultModels: onOpenDefaultModels,
        )
      : ProviderDetailPanel.draft(
          catalogEntry: selection.catalogEntry!,
          onMaterialized: onMaterialized,
          roundtableMode: roundtableMode,
          onOpenDefaultModels: onOpenDefaultModels,
        );
}

/// 模型服务页使用中性灰界面主色，避免与各服务商自身的品牌色竞争。
/// 描边直接复用搜索框的默认边框 token，保持亮色/暗色主题安全。
class ModelServicePageTheme extends StatelessWidget {
  const ModelServicePageTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accentColor = scheme.onSurfaceVariant;
    final lineColor = UiFieldStyle.enabledBorderColor(scheme);
    final disabledColor = scheme.onSurface.withValues(alpha: 0.38);
    final disabledLineColor = UiFieldStyle.disabledBorderColor(scheme);

    WidgetStateProperty<Color?> foregroundColor() =>
        WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.disabled)
              ? disabledColor
              : accentColor;
        });

    final outlinedStyle =
        (theme.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
      foregroundColor: foregroundColor(),
      side: WidgetStateProperty.resolveWith((states) {
        return BorderSide(
          color: states.contains(WidgetState.disabled)
              ? disabledLineColor
              : lineColor,
        );
      }),
    );
    final textStyle = (theme.textButtonTheme.style ?? const ButtonStyle())
        .copyWith(foregroundColor: foregroundColor());

    return Theme(
      data: theme.copyWith(
        colorScheme: scheme.copyWith(
          primary: accentColor,
          onPrimary: scheme.surface,
          primaryContainer: scheme.surfaceContainerHighest,
          onPrimaryContainer: scheme.onSurface,
          outline: lineColor,
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(style: outlinedStyle),
        textButtonTheme: TextButtonThemeData(style: textStyle),
      ),
      child: child,
    );
  }
}

class ModelServiceProviderListPane extends ConsumerStatefulWidget {
  const ModelServiceProviderListPane({
    super.key,
    required this.rows,
    required this.catalog,
    required this.activeIndex,
    required this.onSelect,
    this.allowReorder = true,
  });

  final List<ProviderRow> rows;
  final AsyncValue<ModelCatalog> catalog;
  final int activeIndex;
  final ValueChanged<ModelServiceSelection> onSelect;
  final bool allowReorder;

  @override
  ConsumerState<ModelServiceProviderListPane> createState() =>
      _ModelServiceProviderListPaneState();
}

enum _ProviderFilter {
  all('全部服务商'),
  enabledOnly('仅已启用'),
  disabledOnly('仅已禁用');

  const _ProviderFilter(this.label);
  final String label;
}

class _ModelServiceProviderListPaneState
    extends ConsumerState<ModelServiceProviderListPane> {
  String _query = '';
  _ProviderFilter _filter = _ProviderFilter.all;

  Widget _buildDragProxy(Widget child, int index, Animation<double> animation) {
    assert(index >= 0);
    assert(animation.value >= 0 && animation.value <= 1);
    return Material(type: MaterialType.transparency, child: child);
  }

  bool _matchesFilter(bool enabled) {
    switch (_filter) {
      case _ProviderFilter.all:
        return true;
      case _ProviderFilter.enabledOnly:
        return enabled;
      case _ProviderFilter.disabledOnly:
        return !enabled;
    }
  }

  /// 「添加服务商」只用于目录之外的自定义地址——目录里的厂商本来就常驻列表。
  Future<void> _addCustomProvider() async {
    final input = await showAddProviderDialog(context);
    if (input == null) return;
    final created = await ref
        .read(modelProvidersProvider.notifier)
        .addProvider(name: input.name, baseUrl: input.baseUrl);
    widget.onSelect(ModelServiceSelection.local(created.id));
  }

  @override
  Widget build(BuildContext context) {
    bool rowEnabled(ProviderRow row) => row.enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: UiSearchField(
            height: kModelServiceFieldHeight,
            hintText: '搜索模型平台...',
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            trailing: UiDropdownMenu<_ProviderFilter>(
              items: [
                for (final filter in _ProviderFilter.values)
                  UiDropdownMenuItem(value: filter, label: filter.label),
              ],
              activeValue: _filter,
              onSelected: (value) => setState(() => _filter = value),
              hoverRadius: 6,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  CupertinoIcons.line_horizontal_3_decrease_circle,
                  size: 18,
                  color: _filter == _ProviderFilter.all
                      ? Theme.of(context).colorScheme.onSurfaceVariant
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: widget.catalog.when(
            loading: () => const Center(child: CupertinoActivityIndicator()),
            error: (error, _) => Center(child: Text('目录加载失败：$error')),
            data: (_) {
              final allRows = widget.rows;
              final query = _query;
              final visibleRows = allRows.indexed
                  .where((item) =>
                      (query.isEmpty ||
                          item.$2.name.toLowerCase().contains(query)) &&
                      _matchesFilter(rowEnabled(item.$2)))
                  .toList();

              if (visibleRows.isEmpty) {
                return Center(
                  child: Text(
                    _filter == _ProviderFilter.all
                        ? '没有匹配的服务商'
                        : '没有符合筛选条件的服务商',
                    style:
                        const TextStyle(fontSize: 12, color: Color(0xFF98A2B3)),
                  ),
                );
              }

              // 搜索/筛选生效时列表只是全量的一个子集，这时候拖动没法直接
              // 对应到完整顺序里的位置，索性禁用拖动，只在"全部服务商"且
              // 没搜索时才允许拖（2026-08-27 反馈：默认已启用放前面，用户
              // 可拖动改）。
              final reorderable = widget.allowReorder &&
                  query.isEmpty &&
                  _filter == _ProviderFilter.all;

              Widget tile(int index, ProviderRow row, {Widget? dragHandle}) =>
                  ProviderListTile(
                    key: ValueKey(row.key),
                    name: row.name,
                    iconAssetPath: row.iconAssetPath,
                    enabled: rowEnabled(row),
                    selected: index == widget.activeIndex,
                    pressedFeedback: !widget.allowReorder,
                    dragHandle: dragHandle,
                    onTap: () => widget.onSelect(_selectionForProviderRow(row)),
                  );

              if (!reorderable) {
                return ListView(
                  padding: const EdgeInsets.only(bottom: 8),
                  children: [
                    for (final item in visibleRows) tile(item.$1, item.$2),
                  ],
                );
              }

              return ReorderableListView.builder(
                padding: const EdgeInsets.only(bottom: 8),
                buildDefaultDragHandles: false,
                proxyDecorator: _buildDragProxy,
                itemCount: visibleRows.length,
                itemBuilder: (context, index) => tile(
                  visibleRows[index].$1,
                  visibleRows[index].$2,
                  dragHandle: Listener(
                    key: ValueKey('provider-reorder-handle-$index'),
                    onPointerDown: (_) => ref
                        .read(modelServiceReorderGestureProvider.notifier)
                        .state = true,
                    onPointerUp: (_) => ref
                        .read(modelServiceReorderGestureProvider.notifier)
                        .state = false,
                    onPointerCancel: (_) => ref
                        .read(modelServiceReorderGestureProvider.notifier)
                        .state = false,
                    child: ReorderableDragStartListener(
                      index: index,
                      child: const Icon(Icons.drag_indicator,
                          size: 16, color: Color(0xFF98A2B3)),
                    ),
                  ),
                ),
                onReorder: (oldIndex, newIndex) {
                  // 顺序完全自由（照抄 Cherry Studio：启用状态跟排序无关），
                  // 拖到哪就是哪，不再需要按启用分区夹落点。
                  var target = newIndex;
                  if (target > oldIndex) target -= 1;
                  final rows = [for (final item in visibleRows) item.$2];
                  final moved = rows.removeAt(oldIndex);
                  rows.insert(target, moved);
                  final selection =
                      ref.read(selectedModelServiceSelectionProvider);
                  if (selection == null &&
                      widget.activeIndex >= 0 &&
                      widget.activeIndex < widget.rows.length) {
                    ref
                        .read(selectedModelServiceSelectionProvider.notifier)
                        .state = _selectionForProviderRow(
                      widget.rows[widget.activeIndex],
                    );
                  }
                  ref
                      .read(providerOrderProvider.notifier)
                      .setOrder([for (final row in rows) row.key]);
                },
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: OutlinedButton.icon(
            onPressed: _addCustomProvider,
            icon: const Icon(CupertinoIcons.add, size: 16),
            label: const Text('添加服务商'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(40),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyDetailPlaceholder extends StatelessWidget {
  const _EmptyDetailPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text(
        '从左侧选择一个服务商查看详情',
        style: TextStyle(fontSize: 13, color: Color(0xFF98A2B3)),
      ),
    );
  }
}

bool _showValueBadge(ProviderRow row) =>
    (row.provider?.catalogId ?? row.catalogEntry?.id) == 'beebridge';

class _ValueBadge extends StatelessWidget {
  const _ValueBadge();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF463B24),
          border: Border.all(color: const Color(0xFF846B36), width: 0.7),
          borderRadius: BorderRadius.circular(5),
        ),
        child: const Text(
          '高性价比',
          maxLines: 1,
          style: TextStyle(
            fontSize: 10,
            height: 1.15,
            fontWeight: FontWeight.w600,
            color: Color(0xFFFFDF94),
          ),
        ),
      );
}

/// 博主圆桌限定侧栏：展示蜂桥、深度求索、火山引擎与阿里云百炼服务商，
/// 下方提供 Cherry Studio 风格的「默认模型」入口，无自定义添加服务商入口。
class _RoundtableModelServiceSidebar extends StatelessWidget {
  const _RoundtableModelServiceSidebar({
    required this.rows,
    required this.catalog,
    required this.activeIndex,
    required this.defaultsSelected,
    required this.mediaStorageSelected,
    required this.updateSelected,
    required this.mediaStorageCustom,
    required this.defaultSetCount,
    required this.onSelect,
  });

  final List<ProviderRow> rows;
  final AsyncValue<ModelCatalog> catalog;
  final int activeIndex;
  final bool defaultsSelected;
  final bool mediaStorageSelected;
  final bool updateSelected;
  final bool mediaStorageCustom;
  final int defaultSetCount;
  final ValueChanged<ModelServiceSelection> onSelect;

  @override
  Widget build(BuildContext context) {
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Text(text,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: RoundtablePalette.muted)),
        );

    Widget item({
      required String key,
      required String title,
      required Widget icon,
      required bool selected,
      required ModelServiceSelection selection,
      String? subtitle,
      String? status,
      bool enabled = false,
      bool showValueBadge = false,
    }) {
      final color =
          selected ? RoundtablePalette.selectedInk : RoundtablePalette.ink;
      final name = Text(title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              color: color, fontSize: 14, fontWeight: FontWeight.w600));
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: selected ? RoundtablePalette.soft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: ValueKey(key),
            onTap: () => onSelect(selection),
            borderRadius: BorderRadius.circular(10),
            hoverColor: RoundtablePalette.ink.withValues(alpha: 0.05),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                IconTheme(
                    data: IconThemeData(
                        color: selected ? color : RoundtablePalette.secondary,
                        size: 18),
                    child: icon),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      if (showValueBadge)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              name,
                              const SizedBox(width: 6),
                              const _ValueBadge(),
                            ]),
                          ),
                        )
                      else
                        name,
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(subtitle,
                            style: const TextStyle(
                                color: RoundtablePalette.muted, fontSize: 12)),
                      ],
                    ])),
                if (enabled)
                  const Tooltip(
                      message: '已启用',
                      child: Icon(Icons.circle,
                          size: 7,
                          color: RoundtablePalette.accent,
                          semanticLabel: '已启用')),
                if (status != null)
                  Text(status,
                      style: const TextStyle(
                          fontSize: 12, color: RoundtablePalette.muted)),
              ]),
            ),
          ),
        ),
      );
    }

    return ColoredBox(
      color: RoundtablePalette.inputFill,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 26, 12, 18),
        children: [
          heading('模型服务商'),
          ...catalog.when<List<Widget>>(
            loading: () => const [Center(child: CupertinoActivityIndicator())],
            error: (error, _) => [Text('目录加载失败：$error')],
            data: (_) => [
              for (final (index, row) in rows.indexed)
                item(
                  key: 'roundtable-provider-tile-${row.key}',
                  title: row.name,
                  showValueBadge: _showValueBadge(row),
                  subtitle: '${row.provider?.models.length ?? 0} 个模型',
                  enabled: row.enabled,
                  selected: index == activeIndex,
                  selection: _selectionForProviderRow(row),
                  icon: Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: RoundtablePalette.ink,
                        borderRadius: BorderRadius.circular(8)),
                    child: ProviderIcon(
                        iconAssetPath: row.iconAssetPath,
                        name: row.name,
                        size: 22),
                  ),
                ),
            ],
          ),
          const Padding(
              padding: EdgeInsets.fromLTRB(12, 14, 12, 22),
              child: Divider(height: 1, color: RoundtablePalette.line)),
          heading('通用设置'),
          item(
            key: 'roundtable-defaults-nav-tile',
            title: '默认模型',
            icon: const Icon(CupertinoIcons.sparkles),
            status: '$defaultSetCount/2',
            selected: defaultsSelected,
            selection: const ModelServiceSelection.roundtableDefaults(),
          ),
          item(
            key: 'roundtable-media-storage-nav-tile',
            title: '媒体存储位置',
            icon: const Icon(CupertinoIcons.folder),
            status: mediaStorageCustom ? '自定义' : '默认',
            selected: mediaStorageSelected,
            selection: const ModelServiceSelection.roundtableMediaStorage(),
          ),
          ListenableBuilder(
            listenable: desktopUpdate,
            builder: (_, __) => item(
              key: 'software-update-nav-tile',
              title: '软件更新',
              icon: const Icon(CupertinoIcons.arrow_up_circle),
              status: desktopUpdate.pending ? '新版本' : null,
              selected: updateSelected,
              selection: const ModelServiceSelection.softwareUpdate(),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundtableCompactNavBar extends StatelessWidget {
  const _RoundtableCompactNavBar({
    required this.rows,
    required this.activeIndex,
    required this.defaultsSelected,
    required this.mediaStorageSelected,
    required this.updateSelected,
    required this.mediaStorageCustom,
    required this.defaultSetCount,
    required this.onSelect,
  });

  final List<ProviderRow> rows;
  final int activeIndex;
  final bool defaultsSelected;
  final bool mediaStorageSelected;
  final bool updateSelected;
  final bool mediaStorageCustom;
  final int defaultSetCount;
  final ValueChanged<ModelServiceSelection> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = Theme.of(context).primaryColor;

    Widget chip({
      required bool selected,
      required VoidCallback onTap,
      required Widget child,
    }) {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.12)
                : scheme.surfaceContainerHighest.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.35)
                  : scheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
              mainAxisSize: MainAxisSize.min,
              children: child is Row ? child.children : [child]),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          for (final (index, row) in rows.indexed) ...[
            chip(
              selected: !defaultsSelected &&
                  !mediaStorageSelected && !updateSelected &&
                  index == activeIndex,
              onTap: () => onSelect(_selectionForProviderRow(row)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ProviderIcon(
                    iconAssetPath: row.iconAssetPath,
                    name: row.name,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    row.name,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: !defaultsSelected &&
                              !mediaStorageSelected && !updateSelected &&
                              index == activeIndex
                          ? accent
                          : scheme.onSurface,
                    ),
                  ),
                  if (_showValueBadge(row)) ...[
                    const SizedBox(width: 6),
                    const _ValueBadge(),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
          ],
          chip(
            selected: defaultsSelected,
            onTap: () => onSelect(
              const ModelServiceSelection.roundtableDefaults(),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  CupertinoIcons.sparkles,
                  size: 14,
                  color: defaultsSelected ? accent : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Text(
                  '默认模型 $defaultSetCount/2',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: defaultsSelected ? accent : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          chip(
            selected: mediaStorageSelected,
            onTap: () => onSelect(
              const ModelServiceSelection.roundtableMediaStorage(),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  CupertinoIcons.folder,
                  size: 14,
                  color:
                      mediaStorageSelected ? accent : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Text(
                  mediaStorageCustom ? '媒体存储 · 自定义' : '媒体存储位置',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: mediaStorageSelected ? accent : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          chip(
            selected: updateSelected,
            onTap: () => onSelect(const ModelServiceSelection.softwareUpdate()),
            child: const Text('软件更新'),
          ),
        ],
      ),
    );
  }
}
