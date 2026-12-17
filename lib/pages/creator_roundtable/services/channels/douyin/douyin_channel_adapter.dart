import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:creator_distill/config/client_assets.dart';

import '../../creator_expert_workflow.dart';
import '../../core/creator_platform.dart';
import 'douyin_creator_runtime.dart';
import '../../core/creator_channel_adapter.dart';

/// Thin channel adapter. Cookies are accepted only through stdin and never
/// become command arguments, environment variables, database rows or logs.
class DouyinCreatorService implements CreatorChannelAdapter {
  static final _sharedReads = CreatorReadQueue(CreatorPlatform.douyin);
  DouyinCreatorService({
    DouyinCreatorRuntime? runtime,
    CreatorReadQueue? queue,
  })  : _runtime = runtime ?? DouyinCreatorRuntime(),
        _reads = queue ?? _sharedReads;

  @override
  CreatorPlatform get platform => CreatorPlatform.douyin;

  @override
  bool get requiresWorkDetailResolve => false;

  @override
  void seedWorkContext(String workId, Map<String, dynamic> metadata) {}
  final CreatorReadQueue _reads;

  final DouyinCreatorRuntime _runtime;
  final _closedSignal = Completer<void>();
  Process? _process;
  bool get _closed => _closedSignal.isCompleted;

  static String normalizeLink(String text) {
    // Some share paths escape URL punctuation as Markdown or JSON.
    final decoded = text.replaceAllMapped(
      RegExp(r'(https?)\\?:\\?/\\?/'),
      (match) => '${match[1]}://',
    );
    final matches = RegExp(r'https?://[^\s<>"\u3000]+').allMatches(decoded);
    if (matches.length != 1) {
      throw const CreatorChannelException('请粘贴一条抖音作品链接或分享文本。');
    }
    final link =
        matches.single.group(0)!.replaceAll(RegExp(r'[，。；！）》」】)]+$'), '');
    final uri = Uri.tryParse(link);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443 ||
        !{'v.douyin.com', 'www.douyin.com', 'www.iesdouyin.com'}
            .contains(uri.host)) {
      throw const CreatorChannelException('请使用抖音的 HTTPS 作品链接或分享短链。');
    }
    if (uri.host == 'www.douyin.com') {
      final modalId = uri.queryParameters['modal_id']?.trim();
      if (modalId != null && RegExp(r'^\d{10,24}$').hasMatch(modalId)) {
        return 'https://www.douyin.com/video/$modalId';
      }
      if (!RegExp(r'^/(?:(?:video|note)/\d+|user/[A-Za-z0-9_.=-]{1,256})/?$')
          .hasMatch(uri.path)) {
        throw const CreatorChannelException('请使用抖音的 HTTPS 作品链接或分享短链。');
      }
    } else if (uri.host == 'www.iesdouyin.com') {
      final userMatch = RegExp(r'^/(?:share/)?user/([A-Za-z0-9_.=-]{1,256})/?$')
          .firstMatch(uri.path);
      if (userMatch != null) {
        return 'https://www.douyin.com/user/${userMatch.group(1)}';
      }
      final secUid = uri.queryParameters['sec_uid']?.trim();
      final modalId = uri.queryParameters['modal_id']?.trim() ??
          uri.queryParameters['vid']?.trim();
      if (modalId != null && RegExp(r'^\d{10,24}$').hasMatch(modalId)) {
        return 'https://www.douyin.com/video/$modalId';
      }
      if (secUid != null &&
          RegExp(r'^[A-Za-z0-9_.=-]{1,256}$').hasMatch(secUid) &&
          !RegExp(r'/(?:video|note)/\d+').hasMatch(uri.path)) {
        return 'https://www.douyin.com/user/$secUid';
      }
    }
    return uri.toString();
  }

  @override
  void close() {
    if (!_closed) _closedSignal.complete();
    _process?.kill();
  }

  @override
  Future<Map<String, dynamic>> read({
    required String cookie,
    required String link,
    required CreatorReadProgress onStatus,
  }) {
    final normalized = normalizeLink(link);
    final uri = Uri.parse(normalized);
    final parts = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    onStatus(CreatorReadStep.preparing, '正在检查抖音解析组件…');
    if (uri.host == 'www.douyin.com' &&
        parts.length == 2 &&
        parts.first == 'user') {
      return _read(cookie, {'author_id': parts.last, 'cursor': 0, 'count': 20},
          onStatus);
    }
    return _read(cookie, {'url': normalized}, onStatus);
  }

  @override
  Future<Map<String, dynamic>> readVideo({
    required String cookie,
    required String link,
    required CreatorReadProgress onStatus,
  }) =>
      _read(cookie, {'url': normalizeLink(link), 'video_only': true}, onStatus);

  @override
  Future<Map<String, dynamic>> readComments({
    required String cookie,
    required String workId,
    String? link,
    Object cursor = 0,
  }) =>
      _read(cookie, {'comments_for': workId, 'cursor': cursor}, (_, __) {});

  @override
  Future<Map<String, dynamic>> readSyncedWork({
    required String cookie,
    required String authorId,
    required String workId,
    required void Function(String) onStatus,
  }) =>
      _read(cookie, {'author_id': authorId, 'work_id': workId},
          (_, message) => onStatus(message));

  @override
  Future<Map<String, dynamic>> readAuthorPage({
    required String cookie,
    required String authorId,
    required Object cursor,
    int count = 20,
    required void Function(String) onStatus,
  }) =>
      _read(
          cookie,
          {
            'author_id': authorId,
            'cursor': cursor is int ? cursor : int.tryParse('$cursor') ?? 0,
            'count': count,
          },
          (_, message) => onStatus(message));

  Future<Map<String, dynamic>> _read(String cookie, Map<String, Object> source,
      CreatorReadProgress onStatus) async {
    _checkOpen();
    final adapter = await rootBundle
        .loadString(ClientAssets.path('assets/tools/douyin_creator.py'));
    _checkOpen();
    final DouyinRuntimePaths runtime;
    try {
      runtime = await Future.any<DouyinRuntimePaths>([
        _runtime.prepare(adapter, (step, message) {
          if (!_closed) onStatus(step, message);
        }),
        _closedSignal.future.then<DouyinRuntimePaths>(
            (_) => throw const CreatorChannelException('已停止读取。')),
      ]);
    } on CreatorWorkflowException catch (error) {
      throw CreatorChannelException(error.message);
    } on FileSystemException {
      throw const CreatorChannelException('无法保存抖音解析组件，请检查本机存储空间和权限。');
    }
    _checkOpen();
    return _reads.read(
      () => _readPrepared(runtime, cookie, source, onStatus),
      cancelled: _closedSignal.future,
      onWait: (message) => onStatus(CreatorReadStep.reading, message),
    );
  }

  Future<Map<String, dynamic>> _readPrepared(
      DouyinRuntimePaths runtime,
      String cookie,
      Map<String, Object> source,
      CreatorReadProgress onStatus) async {
    final cursor = source['cursor'];
    onStatus(
        CreatorReadStep.reading,
        switch (source['work_id']) {
          String() => '正在获取作品媒体地址…',
          _ when cursor is int && cursor > 0 => '正在读取公开作品…',
          _ => '正在读取博主和作品…',
        });
    final output =
        await _run(runtime.python, ['-I', '-X', 'utf8', runtime.runner],
            workingDirectory: runtime.directory,
            timeout: const Duration(seconds: 60),
            input: {
              ...source,
              'cookie': cookie,
              'user_agent': CreatorPlatformSpec.desktopUserAgent,
            });
    final Map<String, dynamic> response;
    try {
      response = jsonDecode(output) as Map<String, dynamic>;
    } on FormatException {
      throw const CreatorChannelException('解析组件返回了无效数据。');
    }
    if (response['ok'] != true) {
      debugPrint('[CreatorDistill] ${jsonEncode({
            'code': response['code'],
            'kind': response['kind'],
            'status': response['status'],
            'stage': response['stage'],
          })}');
      const messages = {
        'auth_required': '请先在窗口内登录抖音。',
        'invalid_link': '无法从这条链接识别作品或博主主页，请重新复制分享链接。',
        'author_mismatch': '抖音返回的作者不匹配，已停止导入。',
        'forbidden': '抖音拒绝了请求（403），请确认登录有效后重试。',
        'rate_limited': '抖音暂时限制了请求频率（429），请稍后重试。',
        'timeout': '抖音数据读取超时，请稍后重试。',
        'connection_failed': '连接抖音失败，请检查网络。',
        'not_found': '作品不存在、已删除或当前账号不可见。',
        'auth_expired': '抖音登录状态已失效，请重新登录。',
        'parse_failed': '抖音返回的数据格式发生变化，解析组件需要适配。',
        'empty_response': '抖音没有返回可用的作品数据。',
        'upstream_unavailable': '抖音服务暂不可用，请稍后重试。',
      };
      final stage = response['stage'];
      final prefix = stage is String && stage.isNotEmpty ? '$stage失败。' : '';
      final code = response['code'];
      final retryAfter = response['retry_after_seconds'];
      throw CreatorChannelException(
        '$prefix${messages[code] ?? '抖音读取失败，请重试。'}',
        code: code is String ? code : null,
        retryAfter: retryAfter is int && retryAfter >= 0
            ? Duration(seconds: retryAfter)
            : null,
      );
    }
    return Map<String, dynamic>.from(response['data'] as Map);
  }

  void _checkOpen() {
    if (_closed) throw const CreatorChannelException('已停止读取。');
  }

  Future<String> _run(String executable, List<String> arguments,
      {required String workingDirectory,
      required Duration timeout,
      required Map<String, dynamic> input}) async {
    _checkOpen();
    final Process process;
    try {
      process = await Process.start(executable, arguments,
          workingDirectory: workingDirectory,
          environment: const {'PYTHONDONTWRITEBYTECODE': '1'},
          runInShell: false);
    } on ProcessException {
      throw const CreatorChannelException('本机解析组件启动失败，请检查系统权限。');
    }
    _process = process;
    if (_closed) process.kill();
    final bytes = <int>[];
    var tooLarge = false;
    final outputDone = process.stdout.forEach((chunk) {
      if (bytes.length + chunk.length <= 2 * 1024 * 1024) {
        bytes.addAll(chunk);
      } else {
        tooLarge = true;
        process.kill();
      }
    });
    final errorsDone = process.stderr.drain<void>();
    try {
      process.stdin.write(jsonEncode(input));
      await process.stdin.close();
      final exit = await process.exitCode.timeout(timeout);
      await Future.wait([outputDone, errorsDone]);
      _checkOpen();
      if (tooLarge) throw const CreatorChannelException('作品数据过大，已停止读取。');
      if (exit != 0) {
        throw const CreatorChannelException('解析组件运行失败，请重试。');
      }
      return utf8.decode(bytes);
    } on TimeoutException {
      process.kill();
      throw const CreatorChannelException('本机解析超时，已停止本次请求。');
    } finally {
      process.kill();
      if (identical(_process, process)) _process = null;
    }
  }
}
