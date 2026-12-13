# 博主蒸馏 Windows x64 发布

在仓库根目录使用 Windows Flutter 和 Inno Setup 6。确认已安装简体中文语言包，ISCC.exe 在 PATH 中。

```powershell
$line = Select-String -Path pubspec.yaml -Pattern '^version:\s+(\d+\.\d+\.\d+)\+\d+'
if (-not $line) { throw '请检查 pubspec.yaml 版本号' }
$version = $line.Matches[0].Groups[1].Value
flutter build windows --release
if ($LASTEXITCODE) { throw 'Flutter 构建失败' }
ISCC.exe "/DMyAppVersion=$version" windows/packaging/installer.iss
if ($LASTEXITCODE) { throw '安装器构建失败' }
Get-FileHash "windows/packaging/Output/CreatorDistill_${version}_windows_x64.exe" -Algorithm SHA256
```

验收安装、启动与版本后，按[桌面发布流程](../../README.md#桌面发布与官网下载)上传正式包，选择 `--target windows`。旧知办更新清单和公钥不参与博主蒸馏发版。
