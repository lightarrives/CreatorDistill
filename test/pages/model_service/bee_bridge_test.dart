import 'dart:convert';
import 'dart:io';

import 'package:creator_roundtable/pages/model_service/models/ai_provider_config.dart';
import 'package:creator_roundtable/pages/model_service/services/bee_bridge.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

Dio fakeDio(Map Function(RequestOptions) handle) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, h) {
        expect(o.followRedirects, isFalse);
        h.resolve(
          Response(requestOptions: o, statusCode: 200, data: handle(o)),
        );
      },
    ),
  );
  return dio;
}

void main() {
  test('蜂桥旧版网关通过官方账户接口查询余额，不把未知额度当成零', () async {
    const provider = AiProviderConfig(
      id: 'bee',
      name: 'BeeBridge',
      catalogId: 'beebridge',
      enabled: true,
      baseUrl: 'https://api.airick.cn/v1',
    );
    var calls = 0;
    final dio = fakeDio((o) {
      calls++;
      expect(o.uri.host, 'api.beeaicloud.com');
      if (o.uri.path == '/api/usage/token/') {
        expect(o.headers['Authorization'], 'Bearer sk-test');
        return {
          'code': true,
          'data': {
            'user_quota': {'total_available': 32170000},
            'total_available': 10,
          },
        };
      }
      expect(o.uri.path, '/api/status');
      expect(o.headers['Authorization'], isNull);
      return {
        'data': {'quota_per_unit': 500000},
      };
    });
    expect(await readBeeBalance(provider, 'sk-test', dio), r'$64.34');
    expect(supportsBeeBalance(provider.copyWith(baseUrl: beeApi)), isTrue);
    for (final bad in [
      provider.copyWith(enabled: false),
      provider.copyWith(baseUrl: 'https://api.beeaicloud.com.example.org/v1'),
      provider.copyWith(catalogId: 'other'),
    ]) {
      await expectLater(
        readBeeBalance(bad, 'sk-test', dio),
        throwsA(isA<BeeError>()),
      );
    }
    expect(calls, 2);
    expect(beeDollars(null, 500000), isNull);
    expect(beeDollars(1, 0), isNull);
    expect(beeDollars(0, 500000), r'$0.00');
    expect(beeDollars(1, 500000), r'<$0.01');
  });

  test('蜂桥两次 PKCE 授权校验回调，过滤无效密钥，使用选中密钥同步模型', () async {
    const issuer = 'https://beeaicloud.com';
    const clientId = String.fromEnvironment(
      'BEEBRIDGE_OAUTH_CLIENT_ID',
      defaultValue: 'blogger-distillation',
    );
    const scope = 'profile:read usage:read api_key:read';
    late Map params;
    var opens = 0;
    var activations = 0;
    final dio = fakeDio((o) {
      final path = o.uri.path;
      final auth = o.headers['Authorization'];
      if (path == '/oauth/authorize' || path == '/oauth/authorize/upgrade') {
        final upgrade = path.endsWith('upgrade');
        expect(auth, upgrade ? 'Bearer nap_fixture' : null);
        params = upgrade ? o.data as Map : o.uri.queryParameters;
        expect(params['client_id'], clientId);
        expect(params['scope'], upgrade ? 'api_key:reveal' : scope);
        return {
          'authorization_url': '$issuer/oauth/consent?request_id=${'a' * 43}',
        };
      }
      if (path == '/oauth/token') {
        final form = o.data as Map;
        expect(form['client_id'], clientId);
        expect(
          form['existing_access_token'],
          opens == 2 ? 'nap_fixture' : null,
        );
        expect(form['code'], 'returned');
        expect(
          base64Url
              .encode(sha256.convert(ascii.encode(form['code_verifier'])).bytes)
              .replaceAll('=', ''),
          params['code_challenge'],
        );
        return {
          'access_token': 'nap_fixture',
          'token_type': 'Bearer',
          'expires_in': 3600,
          'scope': opens == 2 ? '$scope api_key:reveal' : scope,
        };
      }
      expect(o.uri.host, 'api.beeaicloud.com');
      if (path == '/v1/models') {
        expect(auth, 'Bearer sk-chosen');
        return {
          'data': [
            {'id': 'model'},
            {'id': 'model'},
          ],
        };
      }
      expect(auth, 'Bearer nap_fixture');
      return {
        'success': true,
        'data': switch (path) {
          '/api/user/self' => {'id': 1, 'username': 'test'},
          '/api/token/' => {
              'total': 3,
              'items': [
                {'id': 1, 'status': 2},
                {'id': 2, 'status': 1, 'expired_time': 1},
                {'id': 3, 'status': 1, 'name': '工作'},
              ],
            },
          '/api/token/3/key' => {'key': 'sk-chosen'},
          _ => throw StateError(path),
        },
      };
    });
    final login = BeeLogin(
      dio: dio,
      showApp: () async {
        activations++;
      },
      open: (uri) async {
        opens++;
        expect(uri.origin, issuer);
        expect(uri.path, opens == 1 ? '/a-login' : '/oauth/consent');
        final client = HttpClient()..findProxy = (_) => 'DIRECT';
        try {
          for (final valid in [false, true]) {
            final url = Uri.parse(params['redirect_uri']).replace(
              queryParameters: <String, String>{
                'iss': issuer,
                'code': 'returned',
                'state': valid ? params['state'] : 'unrelated',
              },
            );
            final res = await (await client.getUrl(url)).close();
            final html = await utf8.decoder.bind(res).join();
            expect(res.statusCode, valid ? 200 : 400);
            if (!valid) {
              expect(html, isNot(contains('返回博主蒸馏')));
              expect(activations, (opens - 1) * 2);
              continue;
            }
            expect(activations, opens * 2 - 1);
            expect(res.headers.contentType?.mimeType, 'text/html');
            expect(html, contains('返回博主蒸馏'));
            expect(html, contains(opens == 1 ? '选择要使用的模型密钥' : '模型同步进度'));
            expect(html, isNot(contains(params['state'])));
            expect(html, isNot(contains('returned')));
            final nonce =
                RegExp("X-Return-Nonce': '([^']+)'").firstMatch(html)![1]!;
            for (final origin in ['https://example.org', url.origin]) {
              final post =
                  await client.postUrl(url.resolve('/beebridge/return'));
              post.headers.set('Origin', origin);
              post.headers.set('X-Return-Nonce', nonce);
              final reply = await post.close();
              await reply.drain<void>();
              expect(reply.statusCode, origin == url.origin ? 204 : 400);
            }
            expect(activations, opens * 2);
          }
        } finally {
          client.close(force: true);
        }
        return true;
      },
    );
    addTearDown(login.close);
    expect((await login.login()).single.id, 3);
    await expectLater(login.synchronize(2), throwsA(isA<BeeError>()));
    final result = await login.synchronize(3);
    expect(opens, 2);
    expect(result.models.single.modelId, 'model');
    expect(result.name, 'test');
  });

  test('蜂桥拒绝授权时提示未完成，唤起失败不影响回调，按钮可重试', () async {
    late Map<String, String> params;
    final dio = fakeDio((o) {
      expect(o.uri.path, '/oauth/authorize');
      params = o.uri.queryParameters;
      return {
        'authorization_url':
            'https://beeaicloud.com/oauth/consent?request_id=${'a' * 43}',
      };
    });
    var calls = 0;
    final login = BeeLogin(
      dio: dio,
      showApp: () async {
        if (++calls == 1) throw StateError('focus unavailable');
      },
      open: (_) async {
        final url = Uri.parse(params['redirect_uri']!).replace(
          queryParameters: {
            'iss': 'https://beeaicloud.com',
            'state': params['state'],
            'error': 'access_denied',
          },
        );
        final client = HttpClient()..findProxy = (_) => 'DIRECT';
        try {
          final response = await (await client.getUrl(url)).close();
          final html = await utf8.decoder.bind(response).join();
          expect(html, contains('未完成蜂桥授权'));
          expect(html, isNot(contains('access_denied')));
          final post = await client.postUrl(url.resolve('/beebridge/return'));
          post.headers.set('Origin', url.origin);
          post.headers.set('X-Return-Nonce',
              RegExp("X-Return-Nonce': '([^']+)'").firstMatch(html)![1]!);
          final result = await post.close();
          await result.drain<void>();
          expect(result.statusCode, 204);
        } finally {
          client.close(force: true);
        }
        return true;
      },
    );
    addTearDown(login.close);
    await expectLater(login.login(), throwsA(isA<BeeError>()));
    expect(calls, 2);
  });
}
