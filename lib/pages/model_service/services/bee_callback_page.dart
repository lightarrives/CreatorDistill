import 'dart:io';

// Only a fresh, short-lived window activation nonce goes into the page.
// Never interpolate the OAuth callback URL, code, state or error text.
void writeBeeCallbackPage(
  HttpResponse response, {
  required String nonce,
  required bool denied,
  required bool upgrade,
}) {
  final title = denied ? '未完成蜂桥授权' : '已收到蜂桥授权';
  final message = denied
      ? '原有配置未更改，可返回应用重新登录。'
      : upgrade
          ? '请回到应用查看模型同步进度。'
          : '请回到应用选择要使用的模型密钥。';
  final shortcut = Platform.isMacOS ? '⌘ + Tab' : 'Alt + Tab';
  response.headers
    ..contentType = ContentType.html
    ..set('X-Content-Type-Options', 'nosniff')
    ..set(
      'Content-Security-Policy',
      "default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-$nonce'; "
          "connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
    );
  response.write('''<!doctype html>
<html lang="zh-CN"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>$title · 博主蒸馏</title>
<style>
*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:grid;place-items:center;padding:20px;
background:#151619;color:#f5f6f8;font:15px/1.65 -apple-system,"Microsoft YaHei",sans-serif}
main{max-width:100%;width:420px;padding:36px 24px;border:1px solid #35373d;
border-radius:20px;background:#212228;text-align:center}
.brand{display:flex;justify-content:center;align-items:center;gap:9px;font-weight:600}
svg{width:27px;height:32px}
h1{margin:22px 0 6px;font-size:24px}
p{margin:0;color:#c1c5cd}
button{margin:26px 0 14px;padding:12px 30px;border:0;border-radius:10px;
background:#87f5d9;color:#0a302b;cursor:pointer;font-family:inherit;font-size:16px;font-weight:600}
button:hover{background:#a0ffe6}
button:focus-visible{outline:2px solid white;outline-offset:4px}
small{display:block;color:#a9afbb}
</style></head>
<body><main>
<div class="brand"><svg viewBox="0 0 32 38" aria-hidden="true">
<path fill="#87f5d9" fill-rule="evenodd" d="M16 1C12 6 1 16 1 23a15 15 0 0 0 30 0C31 16 20 6 16 1ZM12 15v13l11-6.5Z"/>
</svg>博主蒸馏</div>
<h1>$title</h1><p>$message</p>
<button type="button">返回博主蒸馏</button>
<small role="status">若未自动切换，请点击上方按钮。</small>
</main><script nonce="$nonce">
history.replaceState(null, '', '/beebridge/result');
const button = document.querySelector('button');
button.onclick = async () => {
  const status = document.querySelector('small');
  try {
    const res = await fetch('/beebridge/return', {
      method: 'POST', headers: {'X-Return-Nonce': '$nonce'},
      credentials: 'omit', redirect: 'error', referrerPolicy: 'origin'
    });
    if (!res.ok) throw Error();
    status.textContent = '若窗口仍未显示，请按 $shortcut 切换到博主蒸馏。';
  } catch {
    status.textContent = '请按 $shortcut 切换到博主蒸馏，或从桌面打开应用。';
  }
};
</script></body></html>''');
}
