import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'update_package.dart';

final desktopUpdate = DesktopUpdate(UpdateStore());

enum UpdatePhase {
  idle,
  checking,
  latest,
  available,
  downloading,
  ready,
  installing,
  failed,
}

class DesktopUpdate extends ChangeNotifier with WidgetsBindingObserver {
  DesktopUpdate(this.store);
  final UpdateStore store;
  static const preference = 'creatorDistill.autoDownload';
  String version = '', target = '';
  int build = 0, received = 0;
  bool automatic = true, visible = false, _disposed = false;
  UpdatePhase phase = UpdatePhase.idle;
  UpdatePackage? package;
  File? _file;
  String error = '';
  DateTime? checked;
  String? Function()? busyReason;
  String? waiting;
  Timer? _poll, _watch;
  DateTime? _attempt;
  bool get pending => package != null;
  bool get ready => phase == UpdatePhase.ready;
  bool get downloading => phase == UpdatePhase.downloading;

  Future<void> start() async {
    target = switch (Abi.current()) {
      Abi.macosArm64 => 'macos-arm64',
      Abi.macosX64 => 'macos-x64',
      Abi.windowsX64 => 'windows-x64',
      _ => '',
    };
    if (target.isEmpty) return;
    try {
      final info = await PackageInfo.fromPlatform();
      version = info.version;
      build = int.parse(info.buildNumber);
      automatic =
          (await SharedPreferences.getInstance()).getBool(preference) ?? true;
    } catch (_) {
      _fail('无法读取当前版本，请重启应用后重试。');
      return;
    }
    if (_disposed) return;
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(hours: 4), (_) => check());
    try {
      await store.cleanInstalled(version);
    } on IOException {
      /* An installer may still be exiting. */
    }
    await check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        (_attempt == null ||
            DateTime.now().difference(_attempt!) >
                const Duration(minutes: 5))) {
      unawaited(check());
    }
  }

  Future<void> setAutomatic(bool enabled) async {
    automatic = enabled;
    _emit();
    if (enabled && phase == UpdatePhase.available) unawaited(download());
    await (await SharedPreferences.getInstance()).setBool(preference, enabled);
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void dismiss() {
    visible = false;
    _emit();
  }

  void _fail(String text) {
    error = text;
    phase = UpdatePhase.failed;
    _emit();
  }

  Future<void> check({bool manual = false}) async {
    if (_disposed ||
        phase == UpdatePhase.checking ||
        downloading ||
        ready ||
        phase == UpdatePhase.installing) {
      return;
    }
    if (target.isEmpty || build <= 0) {
      _fail('无法识别当前安装版本。');
      return;
    }
    if (!manual && pending) return;
    _attempt = DateTime.now();
    phase = UpdatePhase.checking;
    _emit();
    try {
      final pkg = await store.latest(target);
      if (_disposed) return;
      checked = DateTime.now();
      if (!pkg.newerThan(version, build)) {
        package = null;
        phase = UpdatePhase.latest;
        _emit();
        return;
      }
      package = pkg;
      _file = await store.cached(pkg);
      if (_disposed) return;
      visible = !manual;
      if (_file != null) {
        _ready();
        return;
      }
      phase = UpdatePhase.available;
      if (automatic) {
        await download();
      } else {
        _emit();
      }
    } catch (_) {
      _fail('检查失败，请检查网络后重试。');
    }
  }

  Future<void> download() async {
    final pkg = package;
    if (pkg == null ||
        !(phase == UpdatePhase.available || phase == UpdatePhase.failed)) {
      return;
    }
    received = 0;
    phase = UpdatePhase.downloading;
    _emit();
    try {
      _file = await store.download(pkg, (count) {
        if (count == pkg.size || count == 0 || count - received >= 131072) {
          received = count;
          _emit();
        }
      });
      if (!_disposed) _ready();
    } on FormatException {
      _fail('安装包校验失败，已阻止安装。');
    } catch (_) {
      _fail('请检查网络和可用磁盘空间，当前版本仍可使用。');
    }
  }

  void _ready() {
    phase = UpdatePhase.ready;
    visible = true;
    waiting = busyReason?.call();
    _watch?.cancel();
    _watch = Timer.periodic(const Duration(seconds: 1), (_) => _refreshBusy());
    _emit();
  }

  void _refreshBusy() {
    final reason = busyReason?.call();
    if (waiting == reason) return;
    waiting = reason;
    if (reason == null) visible = true;
    _emit();
  }

  Future<void> restart() async {
    if (!ready) return;
    _refreshBusy();
    if (waiting != null) return;
    _watch?.cancel();
    phase = UpdatePhase.installing;
    visible = false;
    _emit();
    try {
      await store.install(package!, _file!);
    } catch (_) {
      visible = true;
      _fail('未能安装更新，请检查应用安装位置和权限后重试。');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _watch?.cancel();
    store.close();
    super.dispose();
  }
}
