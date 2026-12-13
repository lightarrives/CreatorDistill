import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../creator_roundtable/creator_roundtable_style.dart';
import '../models/ai_provider_config.dart';
import '../providers/model_service_providers.dart';
import '../services/bee_bridge.dart';

final beeLoginFactory = Provider<BeeLogin Function()>(
  (_) =>
      () => BeeLogin(),
);

final beeBalanceProvider = FutureProvider.autoDispose<String?>((ref) async {
  final p = ref.watch(
    modelProvidersProvider.select(
      (list) =>
          list.value?.where((p) => p.catalogId == 'beebridge').firstOrNull,
    ),
  );
  if (p == null || !supportsBeeBalance(p)) return null;
  final key = await ref.watch(modelServiceStoreProvider).getApiKey(p.id);
  if (!ref.mounted || key == null || key.trim().isEmpty) return null;
  final client = BeeBalanceClient();
  final refresh = Timer(const Duration(minutes: 5), ref.invalidateSelf);
  ref.onDispose(() {
    refresh.cancel();
    client.close();
  });
  try {
    return await client.read(p, key);
  } on DioException catch (e) {
    if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
      return '请检查密钥';
    }
    return '暂不可用';
  } catch (_) {
    return '暂不可用';
  }
});

Future<void> _openSite(String url) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (_) {}
  BotToast.showText(text: '无法打开蜂桥官网');
}

/// The roundtable header exposes one action. Manual refresh stays in settings.
class BeeHeaderBalance extends ConsumerWidget {
  const BeeHeaderBalance({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(beeBalanceProvider);
    final balance = value.hasError ? '暂不可用' : value.value;
    if (balance == null) return const SizedBox.shrink();

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 148;
      final gap = compact ? 6.0 : 12.0;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
          child: Tooltip(
            message: '蜂桥账户余额 $balance',
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!compact) ...[
                  const Text('余额',
                      style: TextStyle(
                          color: RoundtablePalette.secondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500)),
                  const SizedBox(width: 8),
                ],
                Text(balance,
                    style: const TextStyle(
                        color: RoundtablePalette.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()])),
              ]),
            ),
          ),
        ),
        SizedBox(width: gap),
        Container(width: 1, height: 13, color: Colors.white38),
        TextButton(
          onPressed: () => _openSite(beeWallet),
          style: TextButton.styleFrom(
            foregroundColor: RoundtablePalette.accent,
            backgroundColor: Colors.transparent,
            side: BorderSide.none,
            minimumSize: const Size(0, 34),
            padding: EdgeInsets.symmetric(horizontal: gap),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Text('充值', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            SizedBox(width: 3),
            Icon(Icons.north_east_rounded, size: 14, color: RoundtablePalette.accent),
          ]),
        ),
      ]);
    });
  }
}

class BeeWallet extends ConsumerWidget {
  const BeeWallet({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(beeBalanceProvider);
    final balance = value.hasError ? '暂不可用' : value.value;
    if (balance == null) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: '蜂桥账户余额 · 刷新或充值',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      onSelected: (action) {
        if (action == 'refresh') ref.invalidate(beeBalanceProvider);
        if (action == 'wallet') _openSite(beeWallet);
      },
      itemBuilder: (_) => [
        PopupMenuItem(enabled: false, child: Text('蜂桥余额  $balance')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'refresh', child: Text('刷新余额')),
        const PopupMenuItem(value: 'wallet', child: Text('前往蜂桥充值 ↗')),
      ],
      child: Container(
        constraints: BoxConstraints(maxWidth: compact ? 94 : 146),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: RoundtablePalette.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: RoundtablePalette.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              value.isLoading
                  ? Icons.sync
                  : Icons.account_balance_wallet_outlined,
              size: 15,
              color: RoundtablePalette.accent,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                compact ? balance : '蜂桥余额 $balance',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: RoundtablePalette.ink,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BeeAccountCard extends ConsumerWidget {
  const BeeAccountCard({
    super.key,
    required this.provider,
    required this.onChanged,
    required this.loading,
  });
  final AiProviderConfig provider;
  final ValueChanged<String> onChanged;
  final bool loading;

  Future<void> _show(BuildContext context, {bool disconnect = false}) async {
    final id = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ConnectDialog(
        disconnect: disconnect,
        existing: provider.id.isNotEmpty,
      ),
    );
    if (!context.mounted || id == null) return;
    onChanged(id);
    BotToast.showText(text: disconnect ? '已断开蜂桥账号' : '已连接蜂桥并同步模型');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final linked = provider.beeAccount.isNotEmpty;
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          linked ? '蜂桥账号 · ${provider.beeAccount}' : '蜂桥账号',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        if (linked)
          Text(
            provider.enabled
                ? '已连接 · ${provider.models.length} 个模型'
                : '已连接 · 服务已停用',
            style: const TextStyle(
              color: RoundtablePalette.secondary,
              fontSize: 12,
            ),
          )
        else
          const Text(
            '登录后同步可用模型，无需手动复制密钥',
            style: TextStyle(color: RoundtablePalette.secondary, fontSize: 12),
          ),
      ],
    );
    final actions = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (linked) ...[
          OutlinedButton(
            onPressed: loading ? null : () => _show(context, disconnect: true),
            child: const Text('断开'),
          ),
          OutlinedButton(
            onPressed: loading ? null : () => _show(context),
            child: const Text('切换账号或密钥'),
          ),
        ] else
          FilledButton.icon(
            style: roundtablePrimaryButtonStyle(),
            onPressed: loading ? null : () => _show(context),
            icon: const Icon(Icons.account_circle_outlined, size: 16),
            label: const Text('使用蜂桥账号登录'),
          ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
      decoration: roundtableCardDecoration(elevated: false),
      child: LayoutBuilder(
        builder: (_, box) => box.maxWidth < 445
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [info, const SizedBox(height: 10), actions],
              )
            : Row(
                children: [
                  Expanded(child: info),
                  const SizedBox(width: 8),
                  actions,
                ],
              ),
      ),
    );
  }
}

class _ConnectDialog extends ConsumerStatefulWidget {
  const _ConnectDialog({required this.disconnect, required this.existing});
  final bool disconnect, existing;
  @override
  ConsumerState<_ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends ConsumerState<_ConnectDialog> {
  BeeLogin? login;
  List<BeeKey>? keys;
  int? chosen;
  String? error, busy;
  bool saving = false;
  bool dismissed = false;
  @override
  void dispose() {
    login?.close();
    super.dispose();
  }

  Future<void> _run() async {
    if (busy != null) return;
    setState(() {
      error = null;
      busy = '正在打开浏览器，请在蜂桥完成授权…';
    });
    try {
      if (!widget.disconnect && chosen == null) {
        login?.close();
        final flow = ref.read(beeLoginFactory)();
        login = flow;
        final available = await flow.login();
        if (!mounted || dismissed) return;
        setState(() {
          busy = null;
          keys = available;
          chosen = available.firstOrNull?.id;
        });
        return;
      }
      BeeConnection? result;
      if (!widget.disconnect) {
        setState(() => busy = '请在浏览器确认密钥授权，随后会同步模型…');
        result = await login!.synchronize(chosen!);
        if (!mounted || dismissed) return;
      }
      setState(() {
        saving = true;
        busy = '正在保存配置…';
      });
      final id = await ref
          .read(modelProvidersProvider.notifier)
          .applyBeeAccount(result);
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (!mounted || dismissed) return;
      setState(() {
        busy = null;
        saving = false;
        error = e is BeeError ? e.message : '未能完成连接，请检查网络或改用手动配置。';
        keys = null;
        chosen = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final disconnect = widget.disconnect;
    final items = keys;
    return PopScope<String>(
      canPop: !saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        dismissed = true;
        login?.close();
        login = null;
      },
      child: AlertDialog(
        title: Text(
          disconnect
              ? '断开蜂桥账号？'
              : items == null
              ? '使用蜂桥账号登录'
              : '选择模型密钥',
        ),
        content: SizedBox(
          width: 390,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy != null) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(busy!),
                ] else if (disconnect)
                  const Text('将移除本机保存的蜂桥密钥并停用服务。蜂桥官网的账号和密钥不受影响。')
                else if (items == null)
                  const Text(
                    '在系统浏览器登录蜂桥并授权读取账号、额度和密钥列表。返回后选择要使用的密钥，确认前不会更改当前配置。',
                  )
                else if (items.isEmpty) ...[
                  const Text('当前账号没有可用密钥。请先在蜂桥创建或启用密钥，再重新登录。'),
                  TextButton(
                    onPressed: () => _openSite('https://beeaicloud.com/'),
                    child: const Text('打开蜂桥官网 ↗'),
                  ),
                ] else ...[
                  Text('当前账号 · ${login!.name}'),
                  const SizedBox(height: 12),
                  DropdownButton<int>(
                    isExpanded: true,
                    value: chosen,
                    items: [
                      for (final k in items)
                        DropdownMenuItem(
                          value: k.id,
                          child: Text(
                            [
                              k.name.isEmpty ? '密钥' : k.name,
                              if (k.group.isNotEmpty) k.group,
                              '#${k.id}',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) => setState(() => chosen = id),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.existing
                        ? '授权成功后会在本机保存所选密钥，替换当前蜂桥密钥、接口配置和模型列表。'
                        : '授权后会在本机保存所选密钥，并启用蜂桥可用模型。',
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: const TextStyle(color: Color(0xffffbf91)),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          if (busy == null)
            FilledButton(
              style: roundtablePrimaryButtonStyle(),
              onPressed: _run,
              child: Text(
                disconnect
                    ? '确认断开'
                    : chosen != null
                    ? '授权并同步'
                    : error != null || items != null
                    ? '重新登录'
                    : '前往蜂桥登录',
              ),
            ),
        ],
      ),
    );
  }
}
