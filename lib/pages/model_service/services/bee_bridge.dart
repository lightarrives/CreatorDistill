import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import '../models/ai_model_config.dart';
import '../models/ai_provider_config.dart';
import 'bee_callback_page.dart';

const beeApi = 'https://api.beeaicloud.com/v1';
const beeWallet = 'https://beeaicloud.com/c-wallet';
const _issuer = 'https://beeaicloud.com';
const _client = String.fromEnvironment(
  'BEEBRIDGE_OAUTH_CLIENT_ID',
  defaultValue: 'blogger-distillation',
);
const _scope = 'profile:read usage:read api_key:read';

typedef BeeKey = ({int id, String name, String group});
typedef BeeConnection = ({String name, String key, List<AiModelConfig> models});

class BeeError implements Exception {
  const BeeError(this.message);
  final String message;
}

bool supportsBeeBalance(AiProviderConfig p) {
  if (!p.enabled || p.catalogId != 'beebridge') return false;
  final url = Uri.tryParse(p.baseUrl.trim());
  return url != null &&
      url.hasAuthority &&
      url.scheme == 'https' &&
      url.userInfo.isEmpty &&
      !url.hasQuery &&
      !url.hasFragment &&
      const {
        'https://api.airick.cn',
        'https://api.beeaicloud.com',
      }.contains(url.origin) &&
      const {'', '/', '/v1', '/v1/'}.contains(url.path);
}

String? beeDollars(Object? available, Object? perUnit) {
  if (available is! num ||
      perUnit is! num ||
      !perUnit.isFinite ||
      perUnit <= 0) {
    return null;
  }
  final value = available / perUnit;
  if (!value.isFinite) return null;
  final amount = value.abs().toStringAsFixed(2);
  if (value != 0 && amount == '0.00') return value < 0 ? r'>-$0.01' : r'<$0.01';
  return '${value < 0 ? '-' : ''}\$$amount';
}

Dio _clientForBee() => Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 10),
        followRedirects: false,
      ),
    );

Future<String> readBeeBalance(AiProviderConfig p, String key, Dio dio) async {
  if (!supportsBeeBalance(p) || key.trim().isEmpty) {
    throw const BeeError('请检查蜂桥配置');
  }
  // BeeBridge's legacy airick gateway only serves inference. Use the
  // account API for both official endpoints without changing inference.
  final origin = Uri.parse(beeApi).origin;
  final response = await dio.get(
    '$origin/api/usage/token/',
    options: Options(
      followRedirects: false,
      headers: {'Authorization': 'Bearer ${key.trim()}'},
    ),
  );
  final body = response.data;
  if (body is! Map ||
      (body['code'] != 0 && body['code'] != true) ||
      body['success'] == false) {
    throw const BeeError('余额暂不可用');
  }
  final quota = body['data']?['user_quota']?['total_available'];
  final status = await dio.get(
    '$origin/api/status',
    options: Options(followRedirects: false),
  );
  return beeDollars(quota, status.data['data']?['quota_per_unit']) ??
      (throw const BeeError('余额暂不可用'));
}

class BeeBalanceClient {
  final _dio = _clientForBee();
  Future<String> read(AiProviderConfig p, String key) =>
      readBeeBalance(p, key, _dio);
  void close() => _dio.close(force: true);
}

Future<void> _showApp() async {
  await windowManager.show();
  await windowManager.focus();
}

// A login owns just one browser exchange at a time. Account tokens stay in
// memory for this dialog only. Only the chosen model key is saved on consent.
class BeeLogin {
  BeeLogin({
    Dio? dio,
    Future<bool> Function(Uri)? open,
    Future<void> Function()? showApp,
  })  : _dio = dio ?? _clientForBee(),
        _show = showApp ?? _showApp,
        _open = open ??
            ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication));
  final Dio _dio;
  final Future<bool> Function(Uri) _open;
  final Future<void> Function() _show;
  HttpServer? _listener;
  Completer<String>? _pending;
  bool _closed = false;
  String? _access;
  int? _user;
  bool _canReadKey = false;
  String name = '';
  final _keys = <int, BeeKey>{};
  static const _failed = BeeError('蜂桥授权未完成，请重新登录。');

  Future<bool> _bringToFront() async {
    try {
      await _show();
      return true;
    } catch (_) {
      // Window activation must not interrupt the token exchange.
      return false;
    }
  }

  void close() {
    _closed = true;
    _access = null;
    if (_pending?.isCompleted == false) _pending!.completeError(_failed);
    _listener?.close(force: true);
    _dio.close(force: true);
  }

  String _nonce() {
    final rng = Random.secure();
    return base64Url
        .encode(List.generate(32, (_) => rng.nextInt(256)))
        .replaceAll('=', '');
  }

  Future<Map> _request(
    String url, {
    String? token,
    Map<String, String>? form,
    bool initial = false,
  }) async {
    if (_closed) throw _failed;
    final reply = await _dio.request(
      url,
      data: form,
      options: Options(
        method: form == null ? 'GET' : 'POST',
        followRedirects: false,
        headers: {
          if (token != null) 'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
        contentType: form == null ? null : Headers.formUrlEncodedContentType,
        validateStatus: (code) =>
            code == 200 ||
            code == 201 ||
            initial && (code == 302 || code == 303),
      ),
    );
    if (initial && (reply.statusCode == 302 || reply.statusCode == 303)) {
      final loc = reply.headers.value('location');
      if (loc == null) throw _failed;
      return {'authorization_url': Uri.parse(_issuer).resolve(loc).toString()};
    }
    final body = reply.data;
    if (body is! Map || body['success'] == false) throw _failed;
    return body;
  }

  Future<Map> _api(String path, {Map<String, String>? form}) async {
    final body = await _request(
      Uri.parse(beeApi).resolve(path).toString(),
      token: _access,
      form: form,
    );
    if (body['success'] != true || body['data'] is! Map) throw _failed;
    return body['data'] as Map;
  }

  Future<void> _authorize(bool upgrade) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) {
      await server.close(force: true);
      throw _failed;
    }
    _listener = server;
    final redirect = Uri.parse(
      'http://127.0.0.1:${server.port}/beebridge/callback',
    );
    final verifier = _nonce(), state = _nonce();
    String? returnNonce;
    Timer? returnTimeout;
    final params = {
      'response_type': 'code',
      'client_id': _client,
      'redirect_uri': redirect.toString(),
      'scope': upgrade ? 'api_key:reveal' : _scope,
      'state': state,
      'code_challenge_method': 'S256',
      'code_challenge': base64Url
          .encode(sha256.convert(ascii.encode(verifier)).bytes)
          .replaceAll('=', ''),
    };
    String code;
    try {
      final auth = upgrade
          ? await _request(
              '$_issuer/oauth/authorize/upgrade',
              token: _access,
              form: params,
            )
          : await _request(
              Uri.parse(
                '$_issuer/oauth/authorize',
              ).replace(queryParameters: params).toString(),
              initial: true,
            );
      final consent = Uri.parse(auth['authorization_url'] as String);
      if (consent.scheme != 'https' ||
          consent.origin != _issuer ||
          consent.userInfo.isNotEmpty ||
          consent.hasFragment ||
          consent.path != '/oauth/consent' ||
          !RegExp(r'^request_id=[a-zA-Z0-9_-]{43}$').hasMatch(consent.query)) {
        throw _failed;
      }
      final login = upgrade
          ? consent
          : Uri.parse('$_issuer/a-login').replace(
              queryParameters: {
                'lang': 'zh-CN',
                'return_to': '/oauth/consent?${consent.query}',
              },
            );
      final wait = Completer<String>();
      _pending = wait;
      unawaited(wait.future.then<void>((_) {}, onError: (Object _) {}));
      server.listen(
        (request) async {
          final response = request.response;
          response.headers.set('Cache-Control', 'no-store');
          response.headers.set('Referrer-Policy', 'no-referrer');
          response.headers.contentType = ContentType(
            'text',
            'plain',
            charset: 'utf-8',
          );
          try {
            final sameHost =
                request.headers.value('host') == redirect.authority;
            if (returnNonce != null &&
                sameHost &&
                request.method == 'POST' &&
                request.uri.path == '/beebridge/return' &&
                request.headers.value('origin') == redirect.origin &&
                request.headers.value('X-Return-Nonce') == returnNonce) {
              returnNonce = null;
              returnTimeout?.cancel();
              unawaited(server.close());
              response.statusCode = await _bringToFront() ? 204 : 503;
            } else {
              final args = request.uri.queryParametersAll;
              String? one(String key) =>
                  args[key]?.length == 1 ? args[key]!.single : null;
              final answer = one('code') ?? one('error');
              if (!_closed &&
                  !wait.isCompleted &&
                  request.method == 'GET' &&
                  request.uri.path == redirect.path &&
                  sameHost &&
                  one('state') == state &&
                  one('iss') == _issuer &&
                  args.containsKey('code') != args.containsKey('error') &&
                  answer != null &&
                  answer.isNotEmpty &&
                  answer.length <= 4096 &&
                  !answer.contains(RegExp(r'\s'))) {
                // Only the manual return button remains active after this
                // callback. It has no access to the authorization exchange.
                returnNonce = _nonce();
                returnTimeout = Timer(const Duration(minutes: 5), () {
                  unawaited(server.close(force: true));
                });
                writeBeeCallbackPage(
                  response,
                  nonce: returnNonce!,
                  denied: args.containsKey('error'),
                  upgrade: upgrade,
                );
                unawaited(_bringToFront());
                if (args.containsKey('error')) {
                  wait.completeError(const BeeError('未获得授权，原配置保持不变。'));
                } else {
                  wait.complete(answer);
                }
              } else {
                response.statusCode = 400;
                response.write('无效的授权回调');
              }
            }
          } catch (_) {
            response.statusCode = 400;
          }
          try {
            await response.close();
          } catch (_) {}
        },
        onError: (Object _) {
          if (!wait.isCompleted) wait.completeError(_failed);
        },
      );
      if (_closed || !await _open(login)) throw const BeeError('无法打开浏览器，请重试。');
      code = await wait.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => throw const BeeError('授权已超时，请重新登录。'),
      );
    } finally {
      _pending = null;
      _listener = null;
      if (returnTimeout == null) unawaited(server.close());
    }
    final token = await _request(
      '$_issuer/oauth/token',
      form: {
        'grant_type': 'authorization_code',
        'client_id': _client,
        'redirect_uri': redirect.toString(),
        'code_verifier': verifier,
        'code': code,
        if (upgrade) 'existing_access_token': _access!,
      },
    );
    final access = token['access_token'] as String;
    final scopes = (token['scope'] as String).split(' ').toSet();
    if (_closed ||
        !access.startsWith('nap_') ||
        token['token_type']?.toString().toLowerCase() != 'bearer' ||
        (token['expires_in'] as int) <= 0 ||
        !scopes.containsAll(_scope.split(' ')) ||
        upgrade && (access != _access || !scopes.contains('api_key:reveal'))) {
      throw _failed;
    }
    _access = access;
    _canReadKey = scopes.contains('api_key:reveal');
    final me = await _api('/api/user/self');
    final id = me['id'] as int;
    if (id <= 0 || upgrade && id != _user) throw _failed;
    _user = id;
    name = [
          me['display_name'],
          me['username'],
        ].whereType<String>().where((v) => v.trim().isNotEmpty).firstOrNull ??
        '蜂桥账号';
  }

  Future<List<BeeKey>> login() async {
    await _authorize(false);
    final seen = <int>{};
    _keys.clear();
    for (var page = 1;; page++) {
      final result = await _api('/api/token/?p=$page&page_size=100');
      final items = result['items'] as List;
      for (final item in items) {
        final id = item['id'] as int;
        if (id <= 0 || !seen.add(id)) throw _failed;
        final expiry = item['expired_time'] as int? ?? -1;
        if (item['status'] != 1 ||
            expiry != -1 &&
                expiry <= DateTime.now().millisecondsSinceEpoch ~/ 1000) {
          continue;
        }
        _keys[id] = (
          id: id,
          name: item['name'] as String? ?? '',
          group: item['group'] as String? ?? '',
        );
      }
      if (items.isEmpty || seen.length >= result['total']) break;
    }
    return _keys.values.toList();
  }

  Future<BeeConnection> synchronize(int id) async {
    if (!_keys.containsKey(id)) throw _failed;
    if (!_canReadKey) await _authorize(true);
    final result = await _api('/api/token/$id/key', form: {});
    final raw = (result['key'] as String).replaceFirst(RegExp(r'^(sk-)+'), '');
    if (raw.isEmpty ||
        raw.startsWith('nap_') ||
        raw.contains(RegExp(r'[\s*]'))) {
      throw _failed;
    }
    final key = 'sk-$raw';
    final catalog = await _request('$beeApi/models', token: key);
    final seen = <String>{};
    final models = <AiModelConfig>[];
    for (final m in catalog['data'] as List) {
      final modelId = (m['id'] as String).trim();
      if (modelId.isEmpty || !seen.add(modelId)) continue;
      models.add(
        AiModelConfig(
          id: modelId,
          modelId: modelId,
          displayName: m['name'] as String? ?? modelId,
        ),
      );
    }
    if (models.isEmpty) throw const BeeError('所选密钥暂无可用模型，请换一个密钥。');
    return (name: name, key: key, models: models);
  }
}
