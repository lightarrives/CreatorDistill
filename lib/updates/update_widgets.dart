import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'desktop_update.dart';

const _mint = Color(0xff87f5d7);
const _panel = Color(0xff212228);
const _secondary = Color(0xffb3b6c1);
const _line = Color(0xff393b44);
const _note = TextStyle(fontSize: 13, height: 1.55, color: _secondary);
const _heading = TextStyle(
  fontSize: 18,
  fontWeight: FontWeight.w700,
  color: Colors.white,
);
const _gap = SizedBox(height: 16);

class UpdateLayer extends StatelessWidget {
  const UpdateLayer({super.key, required this.child, required this.home});
  final Widget child;
  final bool home;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: desktopUpdate,
        child: child,
        builder: (context, child) {
          final installing = desktopUpdate.phase == UpdatePhase.installing;
          return Stack(
            fit: StackFit.expand,
            children: [
              child!,
              if (installing) ...[
                const ModalBarrier(dismissible: false, color: Colors.black54),
                const Center(
                  child: Material(
                    color: _panel,
                    borderRadius: BorderRadius.all(Radius.circular(15)),
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('正在安装更新，即将重启…', style: _heading),
                    ),
                  ),
                ),
              ] else if (home && desktopUpdate.visible)
                Positioned(
                  top: defaultTargetPlatform == TargetPlatform.windows
                      ? 100
                      : 72,
                  right: 16,
                  child: TapRegion(
                    onTapOutside: (_) => desktopUpdate.dismiss(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (MediaQuery.sizeOf(context).width - 32).clamp(
                          1,
                          370,
                        ),
                      ),
                      child: Material(
                        color: _panel,
                        elevation: 14,
                        shadowColor: Colors.black87,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(17),
                          side: const BorderSide(color: _line),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(21),
                          child: UpdateStatus(
                              update: desktopUpdate, popover: true),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

class UpdateStatus extends StatelessWidget {
  const UpdateStatus({super.key, required this.update, this.popover = false});
  final DesktopUpdate update;
  final bool popover;

  @override
  Widget build(BuildContext context) {
    final u = update;
    final busy = u.ready && u.waiting != null;
    final checked = u.checked;
    final stamp = checked == null
        ? ''
        : '上次检查  ${checked.month} 月 ${checked.day} 日 ${TimeOfDay.fromDateTime(checked).format(context)}';
    final (title, note, action, icon) = switch (u.phase) {
      UpdatePhase.available => (
          '发现新版本',
          '新版本可在后台下载，不影响当前使用。',
          '下载更新',
          Icons.arrow_upward_rounded,
        ),
      UpdatePhase.downloading => (
          '正在下载更新',
          '关闭后继续在后台下载。',
          '',
          Icons.arrow_downward_rounded,
        ),
      UpdatePhase.ready when busy => (
          '等待任务完成',
          '${u.waiting}。任务结束后再提醒你重启。',
          popover ? '知道了' : '',
          Icons.schedule_rounded,
        ),
      UpdatePhase.ready => (
          '新版本已就绪',
          '重启后完成更新，请先保存当前工作。',
          '重启并更新',
          Icons.arrow_upward_rounded,
        ),
      UpdatePhase.failed => (
          u.pending ? '更新未完成' : '无法检查更新',
          u.error,
          u.pending ? '重新下载' : '重试',
          Icons.refresh_rounded,
        ),
      UpdatePhase.latest => ('已是最新版本', stamp, '检查更新', Icons.check_rounded),
      UpdatePhase.checking => ('正在检查更新…', '', '', Icons.sync_rounded),
      UpdatePhase.installing => ('正在重启…', '', '', Icons.sync_rounded),
      UpdatePhase.idle => ('软件更新', stamp, '检查更新', Icons.sync_rounded),
    };
    final version = u.package?.version;
    final top = Row(
      children: [
        if (popover) ...[
          CircleAvatar(
            radius: 20,
            backgroundColor: const Color(0xff263e3b),
            child: Icon(icon, color: _mint, size: 23),
          ),
          const SizedBox(width: 13),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: _heading.copyWith(fontSize: popover ? 18 : 16),
              ),
              if (version != null)
                Text('博主蒸馏　${u.version} → $version', style: _note),
              if (!popover && note.isNotEmpty && !u.downloading)
                Text(note, style: _note),
            ],
          ),
        ),
        if (popover && u.downloading)
          IconButton(
            tooltip: '后台下载',
            onPressed: u.dismiss,
            icon: const Icon(Icons.close_rounded, size: 19, color: _secondary),
          ),
      ],
    );
    void run() {
      if (busy) {
        u.dismiss();
      } else if (u.ready) {
        u.restart();
      } else if (u.pending) {
        u.download();
      } else {
        u.check(manual: true);
      }
    }

    final button = (!u.pending || busy)
        ? OutlinedButton(onPressed: run, child: Text(action))
        : FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _mint,
              foregroundColor: const Color(0xff102723),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
              minimumSize: const Size(108, 38),
            ),
            onPressed: run,
            child: Text(
              action,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          );
    if (!popover && !u.downloading) {
      return Row(
        children: [
          Expanded(child: top),
          if (action.isNotEmpty) ...[const SizedBox(width: 12), button],
        ],
      );
    }
    final total = u.package!.size;
    String mb(int bytes) => (bytes / 1048576).toStringAsFixed(1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        top,
        _gap,
        if (u.downloading) ...[
          LinearProgressIndicator(
            value: u.received / total,
            minHeight: 5,
            borderRadius: BorderRadius.circular(4),
            color: _mint,
            backgroundColor: _line,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '已下载 ${mb(u.received)} MB / ${mb(total)} MB',
                  style: _note,
                ),
              ),
              Text(
                '${(u.received * 100 / total).floor()}%',
                style: _note.copyWith(color: _mint),
              ),
            ],
          ),
          if (popover) Text(note, style: _note),
        ] else ...[
          const Divider(height: 1, color: _line),
          _gap,
          Text(note, style: _note),
          _gap,
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (!busy)
                TextButton(
                  onPressed: u.dismiss,
                  child: const Text('稍后', style: TextStyle(color: _secondary)),
                ),
              const SizedBox(width: 8),
              button,
            ],
          ),
        ],
      ],
    );
  }
}

class SoftwareUpdatePanel extends StatelessWidget {
  const SoftwareUpdatePanel({super.key, this.controller});
  final DesktopUpdate? controller;
  @override
  Widget build(BuildContext context) {
    final u = controller ?? desktopUpdate;
    Widget box(Widget child) => Container(
          padding: const EdgeInsets.all(21),
          decoration: BoxDecoration(
            color: _panel,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: _line),
          ),
          child: child,
        );
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(28),
        children: [
          Text('软件更新', style: _heading.copyWith(fontSize: 22)),
          const SizedBox(height: 22),
          box(
            Column(
              children: [
                Row(
                  children: [
                    Image.asset(
                      'assets/images/creator_roundtable_brand.png',
                      width: 55,
                      height: 55,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('博主蒸馏', style: _heading),
                          Text(
                            'CreatorDistill · 当前版本 ${u.version.isEmpty ? "—" : u.version}',
                            style: _note,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 40, color: _line),
                UpdateStatus(update: u),
              ],
            ),
          ),
          const SizedBox(height: 28),
          const Text('更新偏好', style: _heading),
          _gap,
          box(
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('自动下载新版本', style: _heading.copyWith(fontSize: 15)),
                      const SizedBox(height: 4),
                      const Text('开启后会在后台下载，重启安装前会先征求你的确认。', style: _note),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Switch.adaptive(
                  value: u.automatic,
                  onChanged: u.setAutomatic,
                  activeTrackColor: _mint,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
