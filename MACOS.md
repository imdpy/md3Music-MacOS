# MD3Music — macOS 移植说明

本仓库官方支持 Android / Android TV / Windows。本文档记录将其适配到 **macOS** 所做的全部改动、构建方法与功能降级清单。

> 本项目为 GNU AGPL-3.0 开源项目，改动仅用于学习研究，请勿商业使用。

---

## 一、架构回顾

MD3Music = **Flutter(Dart) UI** + **嵌入式 Rust 本地 API 服务器**。

- Rust 服务器（`kugou_api_server/rust`）编译成动态库，监听 `127.0.0.1` 随机端口，所有酷狗 API 请求在本地处理。
- Dart 侧通过 `dart:ffi` 用纯 C ABI（`start_server` / `stop_server` / `is_server_running`）加载动态库。
- 平台库名映射本来就已写好：Windows=`kugou_server.dll`、Linux=`libkugou_server.so`、**macOS=`libkugou_server.dylib`**。

因此 macOS 适配的核心是：**产出 dylib 并让它被正确打包/加载** + **修正少量只认 Windows/Android 的平台判断**。

---

## 二、本次改动清单

### 1. 新增 macOS 平台壳（Flutter runner）
- `macos/` —— 由 `flutter create --platforms=macos --org com.md3music --project-name md3music` 生成。
- `macos/Runner/DebugProfile.entitlements`、`Release.entitlements` —— 补齐沙盒权限：
  - `network.client` / `network.server`：本地 Rust 服务器监听回环 + 请求酷狗外网；
  - `disable-library-validation` / `allow-unsigned-executable-memory`：加载随包分发的 dylib；
  - `files.user-selected.read-write`：用户选择的本地音乐 / 背景图 / 字体。
- `macos/Runner.xcodeproj/project.pbxproj` —— 新增 **Copy Native Dylib** 构建阶段（dstSubfolderSpec=6），把 `libkugou_server.dylib` 复制进 App bundle 的 `Contents/MacOS/`。

### 2. Rust 服务器 macOS 构建
- `kugou_api_server/rust/build_macos.sh`（新增）—— 编译 `aarch64-apple-darwin` + `x86_64-apple-darwin` 两个架构，用 `lipo` 合成 universal dylib，默认复制到 `macos/Runner/libkugou_server.dylib`。

### 3. Dart 侧平台适配
| 文件 | 改动 |
|---|---|
| `lib/services/kugou_server.dart` | macOS 下从可执行文件同目录（App bundle `Contents/MacOS/`）解析 dylib 绝对路径再 `DynamicLibrary.open`，避免 dyld 找不到库 |
| `lib/data/db/listen_stats_db.dart` | 把 macOS 纳入 `sqflite_common_ffi` 分支（sqflite 无 macOS 原生实现，系统自带 libsqlite3.dylib） |
| `lib/core/utils/app_toast.dart` | macOS/Linux 无 fluttertoast 实现，改走桌面 SnackBar（`DesktopSnackHost`） |
| `lib/app.dart` | 桌面端统一挂载 `DesktopSnackHost`；macOS 退出直接 `exit(0)`；桌面快捷方式仅在 Android 设置（`supportsDesktopShortcut`） |
| `lib/core/services/folder_picker_service.dart` | 所有桌面端统一走跨平台 `file_selector`（macOS=NSOpenPanel），不再落进 Android SAF 通道 |
| `lib/core/services/background_image_loader.dart` | 同上 |
| `lib/core/services/custom_font_loader.dart` | 同上 |
| `lib/data/repositories/local_music_repository.dart` | MediaStore 扫描改为仅 Android（`isAndroidPlatform`），macOS 全走文件系统扫描 |
| `lib/core/services/wakelock_service.dart` | wakelock 通道调用加 `catchError`，避免 macOS 上未捕获异常 |
| `lib/main.dart` | 歌词偏好 `load()` 加 `.catchError`，防止插件未注册时阻断首帧 |
| `lib/core/utils/secure_storage.dart`（新增） | 统一安全存储工厂：macOS 关闭 `usesDataProtectionKeychain`，解决 ad-hoc 签名下登录凭证保存失败（`-34018 errSecMissingEntitlement`） |

### 4. 一键构建脚本
- `scripts/tasks/macos.sh`（新增）—— 串起 Rust dylib 构建 → `flutter pub get` → `pod install` → `flutter build macos` → 校验 dylib 打进 bundle，支持 `--skip-rust` / `--debug` / `--archive` / `--open`。

---

## 三、构建方法

### 环境要求
- **Flutter stable >= 3.47（Dart >= 3.12）** —— 项目 `pubspec.yaml` 硬约束（`sdk: ^3.12.0`），依赖 `m3e_core` / `material_ui 1.12.0` 需要此版本。
- **Rust stable，cargo >= 1.85** —— 依赖树含 edition2024 crate。
- **Xcode + Command Line Tools**：`xcode-select --install`。
- **CocoaPods**：二选一 —— `brew install cocoapods`；或无需 sudo、装到用户目录的 `gem install --user-install cocoapods`（系统 Ruby 2.6 即可）。`scripts/tasks/macos.sh` 会自动探测 Homebrew 与 `~/.gem/ruby/*/bin` 下的 pod 并补进 PATH。

> 注意：仓库自带的 `third_party/just_audio` 等 fork、以及 `m3e_core`、`material_ui 1.12.0` 均依赖较新 Flutter。若本机 Flutter 版本不足，`flutter pub get` 会报 SDK 版本错误，需先升级 Flutter。

> 若 gem 安装时网络不通（代理 502），可临时去掉代理再装：
> `env -u HTTP_PROXY -u HTTPS_PROXY -u http_proxy -u https_proxy gem install --user-install cocoapods --no-document`

### 环境一键安装（从零开始）
如果本机还没有 Homebrew / CocoaPods / Rust / 官方 Flutter，先在**你自己的终端**（需输入 sudo 密码）跑：
```bash
cd md3Music
./scripts/tasks/setup_macos_env.sh
```
它会装好 Homebrew、Ruby 3.3 + CocoaPods、Rust + Apple targets、官方 Flutter stable（独立目录 `~/flutter-stable`，不覆盖已有的鸿蒙 fork），并在完整 Xcode 就绪后自动接着构建。缺少完整 Xcode 时脚本会提示你从 App Store 安装后再跑构建。

### 一键构建（环境已就绪时）
```bash
cd md3Music

# 首次：编译 Rust dylib + Flutter + 打包（全流程）
bash scripts/tasks/macos.sh

# dylib 已就绪、只改了 Dart 代码时
bash scripts/tasks/macos.sh --skip-rust --open

# 打 zip 分发
bash scripts/tasks/macos.sh --archive
```

产物：`build/macos/Build/Products/Release/md3music.app`

### 分步构建（等价于一键脚本）
```bash
# 1) Rust universal dylib
cd kugou_api_server/rust && ./build_macos.sh && cd -

# 2) Flutter 依赖 + CocoaPods
flutter pub get
cd macos && pod install && cd -

# 3) Flutter 构建
flutter build macos --release
```

### 首次运行的 Gatekeeper
从终端构建出的 `.app` 未签名，首次打开可能被系统拦截。可执行：
```bash
xattr -cr build/macos/Build/Products/Release/md3music.app
open build/macos/Build/Products/Release/md3music.app
```
或在「系统设置 → 隐私与安全性」中允许打开。

---

## 四、功能可用性清单

### ✅ 可用（与桌面版一致）
- 在线音乐、搜索、排行榜、歌单、专辑、歌手、私人 FM、听书等全部在线能力（走本地 Rust 服务器）
- 播放控制、队列、逐字歌词（LRC/KRC）、Apple Music / MD3 两套播放页与歌词样式
- 本地音乐扫描（文件系统）、本地文件播放
- 背景图 / 自定义字体（NSOpenPanel）、均衡器纯 Dart 部分、主题取色
- DLNA 投屏（`dlna_dart`）、MV 播放（avfoundation）

### ⚠️ 降级 / 不可用（依赖 Android 或 Windows 原生实现，macOS 无对应通道）
- **听歌识曲**：`record` 在 macOS 有录音能力，但指纹识别链路的 PCM 前处理/设备选择目前只放行 Android / Windows；设置页入口默认隐藏。
- **音乐频谱**：Android 走 PCM 截取、Windows 走 WASAPI 环回；macOS 缺少系统环回采集通道，入口默认隐藏。
- **桌面悬浮歌词**：依赖 `floating_lyric` 原生窗口通道（Android/Windows 实现），macOS 无原生窗口；面板保留但开关会失败（不崩溃）。
- **系统级音效链**：蝰蛇母带 / 硬件 offload / 音量均衡依赖 Android audiofx 或 Windows AudioGraph，macOS 走内置能力。
- **USB 独占输出 / 桌面小组件 / CarWith 车机 / 状态栏歌词（Flyme）/ 应用换图标**：Android 专属，macOS 隐藏。
- **快捷方式 / 屏幕常亮 / 画中画**：Android 专属，已做门控或异常保护。
- **3D 封面**：`DEPTH_BACKEND=dart_ffi` 编译开关当前仅 Windows 启用（需 ONNX Runtime + 模型）；macOS 默认不含。

### 🔧 需要 macOS 原生实现才能补齐（后续可做）
- `floating_lyric` / `super_lyric` 通道 —— 用 `NSPanel` 实现悬浮歌词窗
- 系统音频环回采集（`SCStream` / `AudioObjectGetPropertyData`）—— 解锁频谱与识曲
- `md3music/window_tray` —— 菜单栏托盘、关闭到托盘、全局快捷键

---

## 五、验证情况（已实测通过）

编译环境：macOS 27.4 (arm64)、Xcode 27.3、Flutter 3.50.3 / Dart 3.14.3、Rust 1.101（aarch64 + x86_64-apple-darwin）、CocoaPods 1.17.0。

- ✅ `kugou_api_server/rust/build_macos.sh`：编译出 universal `libkugou_server.dylib`（x86_64 + arm64，9.0MB），已 ad-hoc 签名并复制到 `macos/Runner/`。
- ✅ `flutter pub get`：208 个依赖解析成功，含 `url_launcher_macos`、`video_player_avfoundation`、`sqflite` 等 macOS 实现。
- ✅ `pod install`：安装 FlutterMacOS、sqflite 两个 pod。
- ✅ `flutter build macos --release`：**构建成功**，产物 `build/macos/Build/Products/Release/md3music.app`（98.4MB，universal，ad-hoc 签名）。
- ✅ 启动验证：`open md3music.app` 后进程稳定存活、无崩溃日志，本地 Rust API 服务器在 `127.0.0.1:25134` 正常监听，说明 FFI 动态库加载、沙盒网络权限、后台服务器全部工作正常。

### 编译踩坑与修复（离线/受限网络环境）

1. **sqlite3 native asset hook 下载失败**：`sqlite3` 3.9.4 的构建 hook 会尝试从 GitHub Releases 下载 `libsqlite3.x64.macos.dylib`，网络受限时超时导致 `Target build_hooks failed`。修复：`pubspec.yaml` 新增 `hooks.user_defines.sqlite3.source.macos = system`，仅 macOS 使用系统自带 `/usr/lib/libsqlite3.dylib`，其它平台行为不变。
2. **内嵌 dylib 未签名**：Xcode 对 app bundle 签名时会校验内嵌 dylib，手动复制的 `.dylib` 无签名导致 `CodeSign failed: code object is not signed at all`。修复：`build_macos.sh` 在复制后执行 `codesign --force --sign - --timestamp=none`。
3. **两个 loader 的相对 import 笔误**：`custom_font_loader.dart` / `background_image_loader.dart` 曾误写 `../core/platform_capabilities.dart`，已修正为 `../platform_capabilities.dart`。
4. **系统 Ruby 2.6 装不了 CocoaPods**：macOS 自带 Ruby 2.6 过旧且头文件路径不匹配；本环境采用 Homebrew 官方自包含 `portable-ruby` 3.4.8（自带 OpenSSL 3.5）在用户目录安装 CocoaPods 1.17.0，未改动系统环境。常规 Mac 直接 `brew install cocoapods` 即可。
5. **登录时报「登录凭证保存失败，请重试」**：`flutter_secure_storage` 在 macOS 默认 `usesDataProtectionKeychain = true`，走 Data Protection Keychain，需要 Team ID 与 Keychain Access Group；本仓库 ad-hoc 签名（`codesign -s -`）无 Team ID，导致 `SecItemAdd` 返回 `-34018 (errSecMissingEntitlement)`。修复：新增 `lib/core/utils/secure_storage.dart` 统一工厂，macOS 传 `MacOsOptions(usesDataProtectionKeychain: false)` 改写传统 login keychain（实测 `SecItemAdd` 返回 `0`），其余平台保持默认；`kugou_api_client.dart` / `settings_repository.dart` / `remote_storage_repository.dart` 全部改用该工厂。
