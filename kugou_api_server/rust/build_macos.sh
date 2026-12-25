#!/usr/bin/env bash
#
# 构建 macOS 桌面版 libkugou_server.dylib（本地酷狗 API 服务器 + 频谱 FFI）。
#
# 前置要求：
#   1. rustup 已安装（cargo >= 1.85，依赖树含 edition2024 crate）
#   2. macOS 两个 target（未装时本脚本自动安装）：
#        rustup target add aarch64-apple-darwin x86_64-apple-darwin
#   3. Xcode Command Line Tools（提供 linker / SDK）：
#        xcode-select --install
#
# 产物：
#   - 分架构：target/aarch64-apple-darwin/release/libkugou_server.dylib
#             target/x86_64-apple-darwin/release/libkugou_server.dylib
#   - 合并后的 universal dylib 默认复制到：
#       <repo>/macos/Runner/libkugou_server.dylib
#     （由 scripts/tasks/macos.sh 通过 Xcode "Copy Files" 打进 App bundle 的
#      Contents/MacOS/，Dart 侧 DynamicLibrary.open 从可执行文件同目录加载）
#
# 用法：
#   ./build_macos.sh                    # 编译两个架构 + lipo 合并 + 复制
#   ./build_macos.sh --no-copy          # 只编译合并，不复制到 Runner
#   ./build_macos.sh --out /path/to/dir # 复制到指定目录
#   ./build_macos.sh --debug            # debug 构建（便于调试）
#
set -euo pipefail

cd "$(dirname "$0")"

REPO_ROOT="$(cd ../.. && pwd)"
DEFAULT_OUT="$REPO_ROOT/macos/Runner"
OUT_DIR="$DEFAULT_OUT"
DO_COPY=1
BUILD_TYPE="release"

for arg in "$@"; do
  case "$arg" in
    --no-copy) DO_COPY=0 ;;
    --debug)   BUILD_TYPE="debug" ;;
    --out)     echo "错误：--out 需要跟一个路径参数（如 --out /path/to/dir）" >&2; exit 1 ;;
    --out=*)   OUT_DIR="${arg#--out=}" ;;
    -h|--help)
      echo "用法：./build_macos.sh [--no-copy] [--debug] [--out=<目录>]"
      exit 0 ;;
    *)
      echo "未知参数：$arg" >&2
      echo "用法：./build_macos.sh [--no-copy] [--debug] [--out=<目录>]" >&2
      exit 1 ;;
  esac
done

# ---------- 1. 前置检查 ----------
if ! command -v rustup >/dev/null 2>&1; then
  echo "错误：未找到 rustup。请先安装 Rust：https://rustup.rs" >&2
  exit 1
fi

cargo_ver="$(cargo --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"
if [ -n "$cargo_ver" ]; then
  major="${cargo_ver%%.*}"
  minor_rest="${cargo_ver#*.}"; minor="${minor_rest%%.*}"
  if [ "$major" -lt 1 ] || { [ "$major" -eq 1 ] && [ "$minor" -lt 85 ]; }; then
    echo "错误：cargo $cargo_ver 过低，依赖树要求 cargo >= 1.85。请执行 rustup update stable" >&2
    exit 1
  fi
fi

if ! xcode-select -p >/dev/null 2>&1; then
  echo "错误：未找到 Xcode Command Line Tools。请执行 xcode-select --install" >&2
  exit 1
fi

# ---------- 2. 安装 apple target ----------
for t in aarch64-apple-darwin x86_64-apple-darwin; do
  if ! rustup target list --installed | grep -qx "$t"; then
    echo "安装 rustup target：$t"
    rustup target add "$t"
  fi
done

# ---------- 3. 分架构构建 ----------
release_flag=""
[ "$BUILD_TYPE" = "release" ] && release_flag="--release"

for target in aarch64-apple-darwin x86_64-apple-darwin; do
  echo "==> 构建 $target ($BUILD_TYPE)"
  cargo build --target "$target" $release_flag
done

ARM="target/aarch64-apple-darwin/$BUILD_TYPE/libkugou_server.dylib"
X86="target/x86_64-apple-darwin/$BUILD_TYPE/libkugou_server.dylib"
for f in "$ARM" "$X86"; do
  if [ ! -f "$f" ]; then
    echo "错误：产物缺失 $f" >&2
    exit 1
  fi
done

# ---------- 4. lipo 合并为 universal ----------
UNIVERSAL="target/universal/$BUILD_TYPE/libkugou_server.dylib"
mkdir -p "target/universal/$BUILD_TYPE"
lipo -create "$ARM" "$X86" -output "$UNIVERSAL"
echo "==> Universal dylib: $UNIVERSAL"
lipo -info "$UNIVERSAL"

# ---------- 5. 复制 ----------
if [ "$DO_COPY" = "1" ]; then
  mkdir -p "$OUT_DIR"
  cp "$UNIVERSAL" "$OUT_DIR/libkugou_server.dylib"
  # Xcode 对 app bundle 签名时会校验内嵌 dylib 的签名；ad-hoc 签名即可满足本地构建，
  # 否则打包会在 `CodeSign failed: code object is not signed at all` 处失败。
  if command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - --timestamp=none "$OUT_DIR/libkugou_server.dylib"
    echo "==> 已对 libkugou_server.dylib 做 ad-hoc 签名"
  fi
  echo "完成：已复制 libkugou_server.dylib 到 $OUT_DIR"
  echo "下一步：运行 scripts/tasks/macos.sh 完成 Flutter 打包，或用 Xcode 打开 macos/Runner.xcworkspace"
else
  echo "完成（--no-copy）：产物位于 $UNIVERSAL"
fi
