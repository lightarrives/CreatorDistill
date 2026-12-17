const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { test } = require('node:test');
const vm = require('node:vm');

const source = readFileSync(join(__dirname,
  '../../lib/pages/creator_roundtable/services/channels/xiaohongshu/xhs_web_login.dart'), 'utf8');
const hook = source.split("const xhsLoginCaptureScript = r'''\n")[1].split("\n''';")[0];
const readPage = source.split("evaluateJavascript(source: r'''\n")[1].split("\n''');")[0];
const api = 'https://edith.xiaohongshu.com/api/sns/web';
const me = api + '/v2/user/me';
const selfInfo = api + '/v1/user/selfinfo';
const qr = api + '/v1/login/qrcode/status';
const success = data => ({ success: true, code: 0, data });

function page() {
  const requests = [];
  class Xhr {
    open(_, url) { this.responseURL = url; }
    send() {}
    addEventListener(event, listener) {
      assert.equal(event, 'loadend');
      this.onEnd = listener;
    }
    finish(body) {
      this.status = 200;
      this.responseType = 'json';
      this.response = body;
      this.onEnd?.();
    }
  }
  const window = {
    fetch: (...args) => new Promise(resolve => requests.push({ args, resolve })),
  };
  const location = new URL('https://www.xiaohongshu.com/explore');
  const context = vm.createContext({ window, location, URL, XMLHttpRequest: Xhr });
  vm.runInContext(hook, context);
  vm.runInContext(hook, context);
  assert.equal(requests.length, 0);

  return {
    snapshot: () => JSON.parse(vm.runInContext(readPage, context)),
    fetch(url, headers) {
      const pending = window.fetch({ url }, { headers });
      const request = requests.at(-1);
      assert.deepEqual(request.args, [{ url }, { headers }]);
      return async (body, status = 200) => {
        const response = { url, status, clone: () => ({ json: async () => body }) };
        request.resolve(response);
        assert.equal(await pending, response);
        await new Promise(resolve => setImmediate(resolve));
      };
    },
    xhr(url) {
      const xhr = new Xhr();
      xhr.open('GET', url);
      xhr.send();
      return body => xhr.finish(body);
    },
  };
}

test('QR success clears stale guest state and selfinfo proves login', async () => {
  const view = page();
  await view.fetch(me, { fixture: 'unchanged' })(success({ guest: true }));
  assert.equal(view.snapshot().account.data.guest, true);
  view.xhr(qr)(success({ code_status: 1 }));
  assert.equal(view.snapshot().qrSucceeded, false);
  const delayedGuest = view.fetch(me);
  view.xhr(qr)(success({ code_status: 2 }));
  assert.equal(view.snapshot().qrSucceeded, true);
  assert.equal(view.snapshot().account, undefined);
  await delayedGuest(success({ guest: true }));
  assert.equal(view.snapshot().account, undefined);

  await view.fetch(selfInfo)(success({ red_id: 'signed-in' }));
  assert.equal(view.snapshot().account.data.guest, false);
  view.xhr(selfInfo)(success({ red_id: 'guest-id', guest: true }));
  assert.equal(view.snapshot().account.data.guest, true);
  view.xhr(qr)(success({ code_status: 2 }));
  assert.equal(view.snapshot().account.data.guest, true);
});

test('account evidence survives unrelated responses and rejects invalid IDs', async () => {
  const view = page();
  view.xhr(selfInfo)(success({ user_id: ' ', guest: false }));
  assert.equal(view.snapshot().account, undefined);
  view.xhr(qr)({ success: false, code: -1, data: { code_status: 2 } });
  assert.equal(view.snapshot().qrSucceeded, false);
  const olderGuest = view.fetch(me);
  view.xhr(me)(success({ user_id: 'signed-in' }));
  await olderGuest(success({ guest: true }));
  await view.fetch('https://example.invalid/api/sns/web/v2/user/me')(success({ guest: true }));
  assert.equal(view.snapshot().account.data.guest, false);
  await view.fetch(me)({}, 401);
  assert.equal(view.snapshot().account.code, -100);
});
