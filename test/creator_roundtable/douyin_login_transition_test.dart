import 'package:creator_distill/pages/creator_roundtable/services/core/platform_login_transition.dart';
import 'package:creator_distill/pages/creator_roundtable/services/core/platform_webview_env.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime.utc(2026);
  DateTime tick(int seconds) => start.add(Duration(seconds: seconds));
  const old = 'sessionid=old; sessionid_ss=old-ss';
  const fresh = 'sessionid=new; sessionid_ss=new-ss';
  late PlatformLoginTransition login;
  late String current;
  late List<String> events;

  Future<void> prepare({bool renew = true}) => login.prepare(
        renew: renew,
        read: () async {
          events.add('read');
          return current;
        },
        clear: () async {
          events.add('clear');
          current = '';
        },
      );

  setUp(() {
    login = PlatformLoginTransition(old);
    current = old;
    events = [];
  });

  test('旧会话清空后才等待新登录，退出和占位值不会进入确认范围', () async {
    expect(login.observe(fresh, start), isFalse);
    current = 'sessionid=rotated';
    await prepare();
    expect(events, ['read', 'clear', 'read']);
    expect(current, isEmpty);
    for (final session in [
      '',
      old,
      'sessionid=rotated',
      'sessionid_ss=old-ss',
      'sessionid=deleted',
      'sessionid_ss=NULL',
      'sessionid=0',
      'sessionid=; other=value',
      'sessionid=new; sessionid_ss=old-ss',
    ]) {
      expect(login.observe(session, tick(1)), isFalse);
      expect(login.observe(session, tick(3)), isFalse);
    }
  });

  test('旧登录未清除时阻止继续，重试成功后才接受新登录', () async {
    await expectLater(
        login.prepare(
          renew: true,
          read: () async => old,
          clear: () async {},
        ),
        throwsA(isA<PlatformWebViewException>()));
    expect(login.observe(fresh, start), isFalse);
    expect(login.observe(fresh, tick(2)), isFalse);
    await prepare();
    expect(login.observe(fresh, tick(3)), isFalse);
    expect(login.observe(fresh, tick(5)), isTrue);
  });

  test('退出期间的短暂变化、重复回调和读失败均不能确认登录', () async {
    await prepare();
    expect(login.observe('sessionid=transient', start), isFalse);
    expect(login.observe('', tick(1)), isFalse);
    expect(login.observe(fresh, tick(2)), isFalse);
    expect(login.observe(fresh, tick(2)), isFalse);
    login.resetCandidate();
    expect(login.observe(fresh, tick(4)), isFalse);
    expect(login.observe('sessionid=other', tick(6)), isFalse);
    expect(login.matches('sessionid=other'), isFalse);
  });

  test('新登录连续稳定后可确认，确认前退出、换账号均不通过', () async {
    await prepare();
    expect(login.observe(fresh, start), isFalse);
    expect(login.observe('ttwid=a; $fresh', tick(2)), isTrue);
    expect(login.matches(fresh), isTrue);
    expect(login.matches(''), isFalse);
    expect(login.matches(old), isFalse);
    expect(login.matches('sessionid=other'), isFalse);
    current = fresh;
    await prepare();
    expect(login.observe(fresh, tick(5)), isFalse);
    expect(login.observe(fresh, tick(7)), isFalse);
  });

  test('首次授权不清除已有的浏览数据，允许只返回一个有效会话字段', () async {
    login = PlatformLoginTransition('');
    await prepare(renew: false);
    expect(events, isEmpty);
    expect(login.observe('sessionid_ss=fresh', start), isFalse);
    expect(login.observe('sessionid_ss=fresh', tick(2)), isTrue);
  });
}
