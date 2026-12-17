import 'dart:async';
import 'dart:collection';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

import 'services/channels/xiaohongshu/xhs_session_verifier.dart';
import 'creator_roundtable_controls.dart';
import 'creator_roundtable_style.dart';
import 'services/core/creator_platform.dart';
import 'services/core/platform_login_transition.dart';
import 'services/core/platform_webview_env.dart';
import 'services/core/platform_session_store.dart';
import 'services/channels/xiaohongshu/xhs_web_login.dart';

export 'services/core/platform_session_store.dart';

enum _PlatformAuthStep {
  introduction('授权说明'),
  scan('连接账号'),
  scope('确认范围'),
  done('授权完成');

  const _PlatformAuthStep(this.label);
  final String label;
}

class PlatformAuthorizationDialog extends StatefulWidget {
  const PlatformAuthorizationDialog({
    super.key,
    required this.platform,
    required this.priorSession,
    this.debugOnLoginPageLoaded,
    this.verifyXhsSession = XhsChannelAuthorization.checkAccount,
  });

  final CreatorPlatform platform;
  final String priorSession;
  final ValueChanged<InAppWebViewController>? debugOnLoginPageLoaded;
  final Future<bool> Function(String cookie) verifyXhsSession;

  @override
  State<PlatformAuthorizationDialog> createState() =>
      _PlatformAuthorizationDialogState();
}

class _PlatformAuthorizationDialogState
    extends State<PlatformAuthorizationDialog> {
  CreatorPlatformSpec get _spec => widget.platform.spec;
  late final _loginUrl = WebUri(_spec.loginUrl);
  late final _login = PlatformLoginTransition(
    widget.priorSession,
    platform: widget.platform,
  );
  late bool _renew = widget.priorSession.isNotEmpty;
  bool _prepared = false;
  var _step = _PlatformAuthStep.introduction;
  InAppWebView? _webView;
  bool _confirming = false;
  int _scanAttempt = 0;
  Timer? _poll;
  Timer? _pageTimeout;
  InAppWebViewController? _controller;
  bool _pageVisible = false;
  int _progress = 0;
  int? _checkingAttempt;
  String? _error;
  String? _pageError;
  String _lastXhsCookie = '';
  bool _xhsQrSeen = false;
  int _xhsProbesRemaining = 0;
  bool _xhsSsrVerified = false;

  bool get _isXhs => widget.platform == CreatorPlatform.xiaohongshu;

  bool _isCurrentAttempt(int attempt) => mounted && attempt == _scanAttempt;

  void _showStep(_PlatformAuthStep step) {
    _poll?.cancel();
    _poll = null;
    _pageTimeout?.cancel();
    _scanAttempt++;
    setState(() {
      _step = step;
      _error = null;
      _pageError = null;
      if (!_isXhs || step != _PlatformAuthStep.scope) {
        _webView = null;
        _controller = null;
      }
      _pageVisible = false;
      _progress = 0;
      _confirming = false;
      if (step == _PlatformAuthStep.scan) {
        _xhsQrSeen = false;
        _xhsProbesRemaining = 0;
        _xhsSsrVerified = false;
      }
      if (step == _PlatformAuthStep.introduction) _prepared = false;
    });
    if (step == _PlatformAuthStep.scan) {
      _watchPage(_scanAttempt);
      unawaited(_prepareScan(_scanAttempt));
    }
  }

  Future<void> _prepareScan(int attempt) async {
    try {
      final profile = CreatorWebViewEnvironment.forPlatform(widget.platform);
      final environment = await profile.load();
      if (!_isCurrentAttempt(attempt)) return;
      if (!_prepared) {
        if (_isXhs) {
          await XhsChannelAuthorization.requireConfirmation();
          if (!_isCurrentAttempt(attempt)) return;
        }
        await _login.prepare(
          renew: _renew,
          read: () => readPlatformLoginCookie(widget.platform),
          clear: () async {
            if (!_isCurrentAttempt(attempt)) return;
            await profile.clearLogin();
          },
        );
      }
      if (_isXhs) {
        if (!_isCurrentAttempt(attempt)) return;
        final baseline = await readPlatformLoginCookie(widget.platform);
        if (!_isCurrentAttempt(attempt)) return;
        _lastXhsCookie = baseline;
      }
      if (!_isCurrentAttempt(attempt)) return;
      setState(() {
        _prepared = true;
        _webView = _createLoginView(attempt, environment);
      });
    } on PlatformWebViewException catch (error) {
      _failPage(attempt, error.message);
    } catch (_) {
      _failPage(attempt, '无法准备${_spec.label}登录状态，请重试。');
    }
  }

  void _watchPage(int attempt) {
    _pageTimeout?.cancel();
    _pageTimeout = Timer(const Duration(seconds: 20), () {
      if (!_isCurrentAttempt(attempt)) return;
      final message = '加载${_spec.label}授权页超时，请检查网络后重试。';
      if (_webView != null) {
        setState(() => _pageError = message);
      } else {
        _failPage(attempt, message);
      }
    });
  }

  void _failPage(int attempt, String message) {
    if (!_isCurrentAttempt(attempt)) return;
    _poll?.cancel();
    _poll = null;
    _pageTimeout?.cancel();
    _scanAttempt++;
    _login.resetCandidate();
    setState(() {
      _pageError = message;
    });
  }

  void _startPolling(int attempt, InAppWebViewController controller) {
    if (!_isCurrentAttempt(attempt)) return;
    _controller = controller;
    _poll ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_checkScan()),
    );
  }

  void _showLoadedPage(
      int attempt, InAppWebViewController controller, WebUri? url) {
    if (!_isCurrentAttempt(attempt) || !_allowedMainUrl(url)) return;
    _startPolling(attempt, controller);
    _pageTimeout?.cancel();
    if (!_pageVisible) {
      setState(() {
        _pageVisible = true;
        _pageError = null;
      });
    }
    unawaited(_checkScan());
  }

  bool _allowedMainUrl(WebUri? url) =>
      url != null &&
      url.scheme == 'https' &&
      _spec.isAllowedLoginHost(url.host);

  InAppWebView _createLoginView(int attempt, WebViewEnvironment? environment) {
    return InAppWebView(
      key: ValueKey(attempt),
      webViewEnvironment: environment,
      initialUrlRequest: URLRequest(url: _loginUrl),
      initialUserScripts:
          _isXhs ? UnmodifiableListView([xhsLoginUserScript()]) : null,
      initialSettings: platformLoginWebSettings(widget.platform),
      onWebViewCreated: (controller) => _startPolling(attempt, controller),
      shouldOverrideUrlLoading: (_, action) async {
        return !action.isForMainFrame || _allowedMainUrl(action.request.url)
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL;
      },
      onLoadStart: (controller, url) {
        if (!_allowedMainUrl(url) || !_isCurrentAttempt(attempt)) return;
        _startPolling(attempt, controller);
        if (!_pageVisible) _watchPage(attempt);
      },
      onProgressChanged: (controller, progress) {
        if (!_isCurrentAttempt(attempt) ||
            _pageVisible ||
            progress <= _progress) {
          return;
        }
        _progress = progress;
        _startPolling(attempt, controller);
        if (_pageError != null) setState(() => _pageError = null);
        if (progress == 100) {
          _pageTimeout?.cancel();
          setState(() => _pageVisible = true);
          return;
        }
        _watchPage(attempt);
      },
      onPageCommitVisible: (controller, url) =>
          _showLoadedPage(attempt, controller, url),
      onWebContentProcessDidTerminate: (_) =>
          _failPage(attempt, '授权网页已停止运行，请重新加载。'),
      onReceivedError: (_, request, error) {
        if (isWebViewMainFrameFailure(request, error)) {
          _failPage(attempt, '无法打开${_spec.label}授权页，请检查网络后重试。');
        }
      },
      onLoadStop: (controller, uri) {
        if (!_isCurrentAttempt(attempt) || !_allowedMainUrl(uri)) return;
        _showLoadedPage(attempt, controller, uri);
        assert(() {
          widget.debugOnLoginPageLoaded?.call(controller);
          return true;
        }());
      },
    );
  }

  Future<void> _checkScan() async {
    final attempt = _scanAttempt;
    final controller = _controller;
    if (!mounted ||
        controller == null ||
        _checkingAttempt == attempt ||
        _step != _PlatformAuthStep.scan) {
      return;
    }
    _checkingAttempt = attempt;
    try {
      final cookie = await readPlatformLoginCookie(widget.platform);
      if (!_isCurrentAttempt(attempt)) return;
      if (_isXhs) {
        final signedIn = await _checkXhsScan(controller, cookie, attempt);
        if (!_isCurrentAttempt(attempt)) return;
        final currentCookie =
            signedIn ? await readPlatformLoginCookie(widget.platform) : '';
        if (!_isCurrentAttempt(attempt)) return;
        if (!_login.sameSession(cookie, currentCookie)) {
          _login.resetCandidate();
          if (_error != null) setState(() => _error = null);
          return;
        }
      }
      if (_login.observe(cookie, DateTime.now())) {
        _showStep(_PlatformAuthStep.scope);
      } else if (_error != null) {
        setState(() => _error = null);
      }
    } on TimeoutException {
      if (!_isCurrentAttempt(attempt)) return;
      _login.resetCandidate();
      setState(() => _error = '暂时无法验证${_spec.label}登录状态，正在重试。');
    } on XhsSessionCheckException catch (error) {
      if (!_isCurrentAttempt(attempt)) return;
      _login.resetCandidate();
      setState(() => _error = error.message);
    } on PlatformException {
      if (!_isCurrentAttempt(attempt)) return;
      _login.resetCandidate();
      setState(() => _error = '无法读取${_spec.label}登录状态，请稍后重试。');
    } on MissingPluginException {
      if (!_isCurrentAttempt(attempt)) return;
      _poll?.cancel();
      setState(() => _error = '当前环境无法读取${_spec.label}登录状态。');
    } finally {
      if (_checkingAttempt == attempt) _checkingAttempt = null;
    }
  }

  Future<bool> _checkXhsScan(
    InAppWebViewController controller,
    String cookie,
    int attempt,
  ) async {
    final page =
        await readXhsWebLogin(controller).timeout(const Duration(seconds: 3));
    if (!_isCurrentAttempt(attempt)) return false;

    final cookieChanged = cookie.isEmpty
        ? _lastXhsCookie.isNotEmpty
        : !_login.sameSession(_lastXhsCookie, cookie);
    if (cookieChanged || (page.qrSucceeded && !_xhsQrSeen)) {
      _xhsProbesRemaining = 3;
      _xhsSsrVerified = false;
    }
    _lastXhsCookie = cookie;
    _xhsQrSeen |= page.qrSucceeded;
    if (cookie.isEmpty) return false;
    if (page.signedIn == true || _xhsSsrVerified) return true;
    if (_xhsProbesRemaining == 0) return false;

    // The first poll may see the old guest cookie before WebKit persists the
    // new one. Retry briefly, then wait for another login signal or rotation.
    _xhsProbesRemaining--;
    final verified = await widget.verifyXhsSession(cookie);
    if (!_isCurrentAttempt(attempt)) return false;
    _xhsSsrVerified = verified;
    return verified;
  }

  Future<bool> _confirmXhsSession(
      InAppWebViewController controller, String cookie) async {
    final page =
        await readXhsWebLogin(controller).timeout(const Duration(seconds: 3));
    if (page.signedIn == true) return true;
    return _xhsSsrVerified && await widget.verifyXhsSession(cookie);
  }

  Future<void> _confirmLogin() async {
    if (_confirming) return;
    final attempt = _scanAttempt;
    setState(() => _confirming = true);
    try {
      final cookie = await readPlatformLoginCookie(widget.platform);
      if (!_isCurrentAttempt(attempt)) return;
      final controller = _controller;
      final valid = _isXhs
          ? controller != null &&
              _login.matches(cookie) &&
              await _confirmXhsSession(controller, cookie) &&
              _login.sameSession(
                  cookie, await readPlatformLoginCookie(widget.platform))
          : _login.matches(cookie);
      if (!_isCurrentAttempt(attempt)) return;
      if (!valid) {
        _showStep(_PlatformAuthStep.introduction);
        setState(() {
          _renew = cookie.isNotEmpty;
          _error = '登录状态已变化，请重新登录后再确认。';
        });
        return;
      }
      if (_isXhs) await XhsChannelAuthorization.confirm(cookie);
      if (!_isCurrentAttempt(attempt)) return;
      _showStep(_PlatformAuthStep.done);
    } catch (_) {
      if (!_isCurrentAttempt(attempt)) return;
      setState(() {
        _confirming = false;
        _error = '无法确认${_spec.label}登录状态，请重试。';
      });
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _pageTimeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scan = _step == _PlatformAuthStep.scan;
    final label = _spec.label;
    return UiContentDialog(
      size: scan ? UiDialogSize.wide : UiDialogSize.compact,
      maxHeight: 820,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiSheetHeader(
              showCloseTooltip: false,
              title: _step.label,
              onClose:
                  _confirming ? null : () => Navigator.of(context).pop(false),
            ),
            const Divider(height: 19),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (index, stepLabel) in const [
                  '授权说明',
                  '连接账号',
                  '确认范围',
                  '授权完成',
                ].indexed)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 20,
                      height: 20,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: index == _step.index
                            ? RoundtablePalette.accent
                            : index < _step.index
                                ? RoundtablePalette.soft
                                : RoundtablePalette.inputFill,
                        border: index == _step.index
                            ? null
                            : Border.all(
                                color: index < _step.index
                                    ? RoundtablePalette.softLine
                                    : RoundtablePalette.line,
                              ),
                      ),
                      child: index < _step.index
                          ? const Icon(
                              CupertinoIcons.check_mark,
                              size: 11,
                              color: RoundtablePalette.accent,
                            )
                          : Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: index == _step.index
                                    ? Colors.white
                                    : RoundtablePalette.muted,
                              ),
                            ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      stepLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: index == _step.index
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: index == _step.index
                            ? RoundtablePalette.accent
                            : index < _step.index
                                ? RoundtablePalette.ink
                                : RoundtablePalette.muted,
                      ),
                    ),
                  ]),
              ],
            ),
            const SizedBox(height: 18),
            switch (_step) {
              _PlatformAuthStep.introduction => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('连接你的$label账号', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Text('连接后，博主圆桌可读取公开博主资料及你在$label有权查看的作品，用于导入和同步。'),
                    const SizedBox(height: 10),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: RoundtablePalette.soft,
                        border: Border.all(color: RoundtablePalette.softLine),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        child: Text(
                          _renew
                              ? '继续将退出本应用内的$label账号，之后需要重新扫码登录。'
                              : '请在$label App 扫码确认。登录状态仅保存在本机。',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: RoundtablePalette.selectedInk,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                    if (_spec.extraLoginNotice case final notice?) ...[
                      const SizedBox(height: 8),
                      Text(
                        notice,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: RoundtablePalette.muted,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              _PlatformAuthStep.scan => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('在手机$label中确认登录', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Text('在$label网页选择登录，用手机$label扫码并确认。'),
                    if (!_pageVisible && _pageError == null) ...[
                      const SizedBox(height: 8),
                      Text('正在加载$label授权页…'),
                    ],
                    if (_pageError case final message?)
                      Row(children: [
                        Expanded(child: Text(message)),
                        TextButton(
                          onPressed: () => _showStep(_PlatformAuthStep.scan),
                          child: const Text('重新加载'),
                        ),
                      ]),
                  ],
                ),
              _PlatformAuthStep.scope => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('确认账号与授权范围', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color.alphaBlend(
                            scheme.primary.withValues(alpha: .065),
                            scheme.surface),
                        border: Border.all(
                            color: scheme.primary.withValues(alpha: .1)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          roundtablePlatformIcon(widget.platform, 32),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('$label账号',
                                    style: theme.textTheme.titleSmall),
                                Text('已检测到网页登录',
                                    style: theme.textTheme.labelMedium),
                              ],
                            ),
                          ),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 9),
                    const Text('• 读取公开博主资料'),
                    const Text('• 读取当前账号可查看的作品及列表'),
                    const SizedBox(height: 8),
                    Text('可在渠道设置中断开。', style: theme.textTheme.bodySmall),
                  ],
                ),
              _PlatformAuthStep.done => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Column(
                    children: [
                      CircleAvatar(
                        backgroundColor: const Color(0xFFE2F6EC),
                        foregroundColor: const Color(0xFF188750),
                        child: const Icon(Icons.check),
                      ),
                      const SizedBox(height: 10),
                      Text('$label已连接', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      const Text('可继续添加博主，或回到作品同步。'),
                    ],
                  ),
                ),
            },
            // Keep the native view attached while confirming an XHS session.
            if (scan || _webView != null)
              Flexible(
                child: Offstage(
                  offstage: !scan,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SizedBox(
                      height: (MediaQuery.sizeOf(context).height * .58)
                          .clamp(230.0, 540.0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: _webView ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
            if (_error case final message?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(message, style: TextStyle(color: scheme.error)),
              ),
            const Divider(height: 22),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(spacing: 8, children: [
                if (_step == _PlatformAuthStep.introduction)
                  TextButton(
                    style: roundtableCreatorActionStyle,
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('取消'),
                  ),
                if (scan || _step == _PlatformAuthStep.scope)
                  TextButton(
                    style: roundtableCreatorActionStyle,
                    onPressed: _confirming
                        ? null
                        : () {
                            if (!scan) _renew = true;
                            _showStep(_PlatformAuthStep.introduction);
                          },
                    child: Text(scan ? '上一步' : '更换账号'),
                  ),
                if (_step == _PlatformAuthStep.introduction)
                  FilledButton(
                    style: roundtableCreatorActionStyle,
                    onPressed: () => _showStep(_PlatformAuthStep.scan),
                    child: Text(_renew ? '退出并重新登录' : '前往授权'),
                  ),
                if (_step == _PlatformAuthStep.scope)
                  FilledButton(
                    style: roundtableCreatorActionStyle,
                    onPressed: _confirming ? null : _confirmLogin,
                    child: Text(_confirming ? '正在确认…' : '确认范围'),
                  ),
                if (_step == _PlatformAuthStep.done)
                  FilledButton(
                    style: roundtableCreatorActionStyle,
                    key: ValueKey('roundtable-${_spec.id}-authorization-done'),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('完成'),
                  ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
