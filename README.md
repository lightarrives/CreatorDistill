<img src="assets/images/creator_roundtable_brand.png" width="64" alt="博主蒸馏图标">

# 博主蒸馏 · CreatorDistill

把关注的博主请到同一张圆桌前。导入抖音或小红书作品，向多位 AI 专家提同一个问题，比较他们的方法，再点开引用，回到原片核对。

[官网下载](https://lightarrives.com/creator-distill) · [发布记录](https://github.com/lightarrives/CreatorDistill/releases) · [快速开始](#快速开始) · [源码构建](#源码构建) · [产品设计](docs/design.md) · [反馈问题](https://github.com/lightarrives/CreatorDistill/issues)

![博主圆桌，五位示例博主入座，底部可选择回答者并提问](docs/screenshots/roundtable.png)

> 截图来自当前 Flutter 界面，使用演示人物、知识条目和余额。如发布页暂无安装包，可按下方步骤从源码运行。

## 快速开始

1. **配置模型。** 点右上角齿轮，在 BeeBridge 中选择「使用蜂桥账号登录」，在浏览器授权后回到客户端，选定密钥并同步模型。也可以手动填写密钥。进入「默认模型」选择蒸馏模型，生成圆桌形象另需图片模型。
2. **导入博主。** 打开「我的博主」，通过「平台授权」连接抖音或小红书。点「添加博主」，粘贴主页、作品链接或分享文案，核对预览后开始蒸馏。首次使用本机转写时需要下载组件。
3. **提一个具体问题。** 蒸馏完成后，点提问框左侧的头像选择回答者。例如，问「预算只有 500 元，怎样验证第一批用户是否愿意付费？」对照各位专家的建议，点引用查看作品和对应的逐字稿。

只想看一条视频的逐字稿时，可以直接打开[视频解析](#视频解析)，无需先添加博主。

## 博主圆桌

桌面最多展示 8 位博主。「调整席位」决定画面里出现谁，提问框左侧的选择器决定谁来回答。回答由模型根据已归档作品生成，观点和引用都可以回到来源核对。

点博主进入作品页，左边选作品，中间看视频，右边按时间阅读逐字稿。点「同步作品」可选择新作品、补齐往期作品或查看同步记录。关闭进度面板后任务在后台继续，需要中断时点「暂停同步」。

## 知识资产

![知识图谱展示博主与主题的关联，下方工作台提供三种生成入口](docs/screenshots/knowledge.png)

图谱里可以按博主筛选，也可以搜索主题和方法。金色节点标出多位博主都谈到的主题。比如选中「需求验证」，查看各自的具体步骤，再点来源核对原话。

在下方「资产工作台」打开「生成范围」。默认包含全部方法，也可以跨主题多选或展开后只选几条。确认范围后，在对应卡片点「生成」。最近生成的文件就在卡片下方。

| 想做什么 | 选择 | 得到的文件 |
| --- | --- | --- |
| 按章节阅读、打印或归档 | 电子书 | PDF |
| 在浏览器里查看和勾选步骤 | 网页 | 单文件 HTML |
| 让 AI 助手复用一套操作方法 | 技能包 | 含 `SKILL.md` 的 ZIP |

## 视频解析

![视频解析独立入口，可批量粘贴抖音视频链接并查看解析记录](docs/screenshots/video.png)

粘贴一条或多条抖音或小红书视频链接，点「开始解析」。也可以直接粘贴分享文案。小红书笔记建议使用「分享」里的「复制链接」获取完整地址。结果单独保存在解析记录中，不会自动把作者加入圆桌或启动蒸馏。

- **逐字稿**与视频并排显示，点击时间定位原片，可以复制全文或导出 TXT。下载菜单可保存原视频、原声音频、背景音乐或人声。音轨分离在本机运行，可能残留其他声音。
- **爆款拆解**按片段分析开场、内容结构和表达手法，点击分段画面回看片段。分析是模型给出的解释，不能据此推断真实留存率。
- **评论洞察**归纳已获取的评论。点赞、收藏、评论和分享数量取决于平台返回的数据，缺失数据不代表零。

## 配置与数据

目前支持抖音和小红书，供个人学习、知识管理与技术研究使用。请只处理你有权访问和使用的内容，遵守平台规则。遇到登录、验证码或访问限制时，请按平台要求完成验证。分享原片、音乐或生成物前，请确认授权范围。

| 常见问题 | 操作或说明 |
| --- | --- |
| 能选择哪些模型服务？ | 配置页提供蜂桥、深度求索、火山引擎和阿里云百炼。启用蜂桥并配置官方密钥后，首页右上角可查看账户余额，点「充值 ↗」打开蜂桥网站。 |
| 作品太占空间怎么办？ | 在「配置 → 媒体存储位置」选择可写目录。可迁移已有媒体，也可以只更改后续文件的保存位置。 |
| 为什么有视频却没有逐字稿？ | 客户端优先使用平台字幕，缺失时尝试本机语音识别。纯音乐可能没有人声。转写失败可以重试，博主作品还支持补充本地字幕。 |
| 数据存在哪里？ | 作品索引、专家版本、会话和任务进度保存在本机 SQLite 中。API 密钥与平台会话保存在本机应用目录，请妥善保护本地账户和备份。 |
| 哪些操作会联网？ | 授权、同步、余额查询和首次下载组件需要网络。蒸馏、问答、生成形象和内容分析等功能会将任务所需的文字、评论或图像发给所选模型服务商，可能消耗服务额度。 |

## 源码构建

使用 Flutter 稳定版（项目要求 ≥ 3.35.6，本文验证环境为 3.41.9）。macOS 需要 13.5 或更高版本、Xcode 和 CocoaPods。Windows 构建需要 Visual Studio 2022 的 C++ 桌面开发工具和 WebView2 Runtime。

```bash
git clone https://github.com/lightarrives/CreatorDistill.git
cd CreatorDistill
flutter pub get
flutter analyze
flutter test
python3 -B test/creator_roundtable/douyin_adapter_test.py
```

在目标系统上选择相应命令运行或构建。

```bash
# macOS
flutter run -d macos
./scripts/build_macos.sh --release

# macOS 仅构建 Apple Silicon
FLUTTER_XCODE_ARCHS=arm64 FLUTTER_XCODE_ONLY_ACTIVE_ARCH=YES ./scripts/build_macos.sh --release

# Windows x64
flutter run -d windows
flutter build windows --release
```

<details>
<summary>发布维护 · macOS 双架构签名与公证</summary>

1. **确认版本。** 核对当前提交、`pubspec.yaml` 的 `version`、上一份已交付安装包的版本。按用户指定的版本打包。发布新代码时，沿用版本规则并递增构建号。同一份应用仅重新压缩 DMG 时，沿用原构建号。
2. **构建 Release。** 在 APFS 工作区分别执行 `bash scripts/package_macos.sh arm64` 和 `bash scripts/package_macos.sh x64`。脚本自动完成下面各步。读取 `build/macos/Build/Products/Release/博主蒸馏.app/Contents/Info.plist` 的 `CFBundleShortVersionString` 和 `CFBundleVersion`，与源码版本核对。用 `lipo -archs` 确认主程序分别为 `arm64` 和 `x86_64`。
3. **签名应用。** 将应用复制到本次打包专用的临时目录，用本项目团队的 **Developer ID Application** 证书，从内层到外层签名嵌套框架和应用。签名启用 Hardened Runtime 和安全时间戳，主应用使用 `macos/Runner/Release.entitlements`，展开其中的 Bundle ID。完成后运行 `codesign --verify --deep --strict`。
4. **生成 LZMA DMG。** 临时目录只放已签名的 `博主蒸馏.app` 和指向 `/Applications` 的快捷链接。新建镜像时用 `hdiutil create` 的 `-format ULMO`。已有同一构建的有效签名包时，可用 `hdiutil convert -format ULMO` 输出新镜像。正式发布文件名用 `CreatorDistill_<版本>_macos_arm64.dmg` 和 `CreatorDistill_<版本>_macos_x64.dmg`。生成后用 Developer ID 对 DMG 签名并加安全时间戳。
5. **提交 Apple 公证。** 使用打包机已配置的团队公证凭据。用钥匙串配置时，调用 `xcrun notarytool submit`，指定 `--keychain-profile`，并加 `--no-s3-acceleration --wait --timeout 60m`。凭据通过打包机的安全渠道配置，日志只记录提交 ID 和状态。Apple 状态为 `Accepted` 后，用 `xcrun stapler staple` 嵌入票据。若提交仍在处理，沿用提交 ID 查询。若被拒，用 `xcrun notarytool log` 读取诊断。
6. **验收并交付。** 用 `xcrun stapler validate` 检查票据，用 `spctl --assess --type open --context context:primary-signature` 检查 DMG。将成品只读挂载，再核对包内版本、架构，用 `codesign --verify --deep --strict` 和 `spctl --assess --type execute` 检查应用。仅重新压缩已有包时，逐文件比对两个镜像中应用的 SHA-256。交付时报告实际文件路径、大小、版本和公证结果，保留用户已有的安装包。

</details>

## 在线升级

v1.0.0 需要先从[官网](https://lightarrives.com/creator-distill)下载安装一次新版。从 v1.0.1 起，正式版会在启动和使用期间检查更新。打开「配置 → 通用设置 → 软件更新」可手动检查，或关闭自动下载。下载完成后可选「稍后」或「重启并更新」。同步、转写和生成任务进行时，应用会等任务结束再提醒，请先保存手头的工作。

## 桌面发布与官网下载

在 Codex 中用 `$desktop-release`，项目参数是 `CreatorDistill`。发布仓库为 `lightarrives/CreatorDistill`。先核对版本和构建号。普通编译不触发发布。

1. **macOS** 在 APFS 工作目录中配置本机签名身份 `DEVELOPER_ID_APPLICATION` 和公证钥匙串配置名 `NOTARY_PROFILE`。运行 `bash scripts/package_macos.sh arm64` 或 `bash scripts/package_macos.sh x64`。脚本构建、签名、公证、挂载验收，默认输出到 `artifacts/`。加 `--plan` 只查看版本与文件名。**Windows** 见 [Windows 打包](windows/packaging/README.md)。
2. 使用 `vX.Y.Z` 标签在 GitHub 创建 Release，上传本次验收通过的包和 SHA-256 校验文件。对应文件名为 `CreatorDistill_X.Y.Z_macos_arm64.dmg`、`CreatorDistill_X.Y.Z_macos_x64.dmg`、`CreatorDistill_X.Y.Z_windows_x64.exe`。允许单独发一个平台。每次升级同时递增版本号和构建号。公证、嵌票及校验全部完成后，在安装了本项目 Sparkle Pod 的签名机运行 `python3 scripts/sign_update.py arm64 artifacts`，按实际产物分别替换参数为 `arm64`、`x64` 或 `windows` 和对应输出目录。脚本只使用钥匙串里的 CreatorDistill 账号，校验内置公钥并签署最终文件与版本摘要。将对应的 `appcast-macos-arm64.xml`、`appcast-macos-x64.xml` 或 `appcast-windows-x64.xml` 随包上传，签名后不要改动安装包。
3. 发布后检查 [同步到 R2](.github/workflows/sync-desktop-releases.yml)。工作流会在正式发布、编辑、手动触发及每半小时补查时按平台选取最新稳定版，写入私有桶的 `creator-distill/desktop/`。只有包验证通过才更新对应平台的清单。
4. 在已配置 OSS 凭据的 Mac 上从项目根目录运行下面的命令。默认只读，发布时按实际架构添加 `--target`。脚本将安装包、签名升级清单和渠道清单同步到国内 CDN 的独立目录。官网 AI 应用页按已有安装包显示下载入口，GitHub 作为后备。

```sh
mirror="$HOME/.codex/skills/desktop-release/scripts/desktop.sh"
bash "$mirror" CreatorDistill
version=$(awk '/^version:/ {split($2, v, "+"); print v[1]}' pubspec.yaml)
bash "$mirror" CreatorDistill --version "$version" --target arm64 --publish
```

首次上线由维护者部署共享的 downloads 与 release-sync Worker 以及官网。生成独立随机值，分别配置为同步 Worker 和本仓库 Actions 的 `CREATOR_RELEASE_SYNC_TOKEN`，不复用 ReadyAgent 的令牌。确认 Mac 上的 OSS 写权限覆盖 `zhiban-new/creator-distill/desktop/*`。不要在仓库中保存密钥。官网接口为 `/api/creator-distill/download?target=arm64`，也可用 `x64` 和 `windows`，逐个核验跳转、文件名和断点续传。

## 参与开发

主要界面和工作流在 [creator_roundtable](lib/pages/creator_roundtable)，模型接入在 [model_service](lib/pages/model_service)，本机存储在 [local_workspace](lib/pages/local_workspace)。[设计文档](docs/design.md)与[产品流程图](docs/product-map.svg)随当前实现更新。

提交反馈时请附系统版本、复现步骤和脱敏后的日志。请勿附带 API 密钥、登录凭据、私人作品或完整数据库。
