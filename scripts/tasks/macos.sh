#!/usr/bin/env bash
#
# macOS 桌面一键打包：构建 Rust dylib + Flutter macOS app，可选打成 .app / .dmg / zip。
#
# 完整流程：
#   1. 前置检查：Flutter SDK（>=3.47 / Dart >=3.12）、rustup、Xcode CLT、CocoaPods
#   2. 构建 Rust universal dylib（走 kugou_api_server/rust/build_macos.sh），
#      结果复制到 macos/Runner/libkugou_server.dylib（由 Xcode Copy Files 打进
#      App bundle 的 Contents/MacOS/）
#   3. flutter pub get + pod install（macos/Podfile）
#   4. flutter build macos --release（默认不含 3D 封面编译期开关）
#   5. 校验 dylib 已打进 .app，输出到 build/macos/
#
# 产物：build/macos/macos/Runner.app（可用 --archive 打 zip）
#
# 前置要求：
#   - Flutter stable >= 3.47（Dart >= 3.12）——项目 pubspec 硬约束
#   - Rust stable，cargo >= 1.85；rustup target add aarch64-apple-darwin x86_64-apple-darwin
#   - Xcode + Command Line Tools（xcode-select --install）
#   - CocoaPods（sudo gem install cocoapods 或 brew install cocoapods）
#
# 用法：
#   ./scripts/tasks/macos.sh                  # 全流程构建 release
#   ./scripts/tasks/macos.sh --skip-rust      # 跳过 Rust（dylib 已就绪时）
#   ./scripts/tasks/macos.sh --debug          # debug 构建
#   ./scripts/tasks/macos.sh --archive        # 构建后把 Runner.app 打成 zip
#   ./scripts/tasks/macos.sh --open           # 构建后用 open 启动 app
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$REPO_ROOT"

SKIP_RUST=0
BUILD_TYPE="release"
DO_ARCHIVE=0
DO_OPEN=0

for arg in "$@"; do
  case "$arg" in
    --skip-rust) SKIP_RUST=1 ;;
    --debug)     BUILD_TYPE="debug" ;;
    --archive)   DO_ARCHIVE=1 ;;
    --open)      DO_OPEN=1 ;;
    -h|--help)
      echo "用法：$0 [--skip-rust] [--debug] [--archive] [--open]"
      exit 0 ;;
    *)
      echo "未知参数：$arg" >&2; exit 1 ;;
  esac
done

echo "==> [1/5] 前置检查"
command -v flutter >/dev/null 2>&1 || { echo "错误：未找到 flutter，请安装 Flutter stable >= 3.47" >&2; exit 1; }

# CocoaPods 常见于三处：Homebrew(/opt/homebrew 或 /usr/local)、用户 gem 目录。
# 用户目录安装时 bin 不一定在 PATH，这里主动探测并补进 PATH，避免误报"未找到"。
for pod_candidate in \
    /opt/homebrew/bin/pod \
    /usr/local/bin/pod \
    "$HOME"/.gem/ruby/*/bin/pod \
    "$HOME"/.rbenv/shims/pod \
    "$HOME"/.rvm/gems/*/bin/pod; do
  if [ -x "$pod_candidate" ]; then
    export PATH="$(dirname "$pod_candidate"):$PATH"
    break
  fi
done
if ! command -v pod >/dev/null 2>&1; then
  echo "错误：未找到 CocoaPods。任选一种安装：" >&2
  echo "  A) brew install cocoapods" >&2
  echo "  B) gem install --user-install cocoapods  （无需 sudo，装到 ~/.gem）" >&2
  exit 1
fi
echo "    CocoaPods: $(pod --version 2>/dev/null | head -1)"
xcode-select -p >/dev/null 2>&1 || { echo "错误：未找到 Xcode CLT，请执行 xcode-select --install" >&2; exit 1; }

# Dart SDK 版本下限提醒（不强制解析，版本过低时 pub get 会自行报错）
dart_ver="$(flutter --version 2>/dev/null | grep -oE 'Dart [0-9]+\.[0-9]+' | head -1 | grep -oE '[0-9]+\.[0-9]+' || true)"
echo "    Flutter: $(flutter --version 2>/dev/null | head -1)"

if [ "$SKIP_RUST" = "0" ]; then
  echo "==> [2/5] 构建 Rust universal dylib"
  bash kugou_api_server/rust/build_macos.sh
else
  echo "==> [2/5] 跳过 Rust（--skip-rust）"
  [ -f macos/Runner/libkugou_server.dylib ] || {
    echo "错误：--skip-rust 但 macos/Runner/libkugou_server.dylib 不存在" >&2; exit 1; }
fi

echo "==> [3/5] flutter pub get + pod install"
flutter pub get
(cd macos && pod install)

echo "==> [4/5] flutter build macos --$BUILD_TYPE"
flutter build macos --$BUILD_TYPE

APP="build/macos/Build/Products/$( [ "$BUILD_TYPE" = "debug" ] && echo 'Debug' || echo 'Release' )/md3music.app"
if [ ! -d "$APP" ]; then
  # 兼容不同 Flutter 版本的输出路径
  APP="$(find build/macos -name 'md3music.app' -type d | head -1)"
fi
[ -d "$APP" ] || { echo "错误：找不到构建产物 md3music.app" >&2; exit 1; }
echo "    App: $APP"

echo "==> [5/5] 校验 dylib"
if [ -f "$APP/Contents/MacOS/libkugou_server.dylib" ]; then
  echo "    dylib 已打进 Contents/MacOS/ ✓"
else
  echo "警告：Contents/MacOS/ 下未找到 libkugou_server.dylib，本地 API 服务可能无法启动" >&2
fi

if [ "$DO_ARCHIVE" = "1" ]; then
  mkdir -p build/macos/dist
  ZIP="build/macos/dist/md3music-macos-$(date +%Y%m%d-%H%M%S).zip"
  (cd "$(dirname "$APP")" && zip -rq "$REPO_ROOT/$ZIP" "$(basename "$APP")")
  echo "    归档: $ZIP"
fi

if [ "$DO_OPEN" = "1" ]; then
  open "$APP"
fi

echo "完成。"
