#!/bin/zsh
#
# MD3Music macOS 构建环境一键安装（在【你自己的终端】里执行，需要输入 sudo 密码）
#
#   执行方式：
#     chmod +x scripts/tasks/setup_macos_env.sh
#     ./scripts/tasks/setup_macos_env.sh
#
# 本机现状（写这份脚本时）：
#   - 无 Homebrew、sudo 需密码、系统 Ruby 2.6 太老（装不了 CocoaPods）
#   - Flutter 是鸿蒙 fork 3.27.5 / Dart 3.6.2，低于项目要求的 Flutter>=3.47 / Dart>=3.12
#   - 无 Rust、无 CocoaPods、无完整 Xcode
#
# 本脚本安装：
#   1. Homebrew
#   2. Ruby 3.3（brew 版）+ CocoaPods（brew 版，自带正确 Ruby）
#   3. Rust stable + 两个 Apple 编译目标
#   4. 官方 Flutter stable（装到独立目录 ~/flutter-stable，不动你的鸿蒙 fork）
#   5. Xcode Command Line Tools（完整 Xcode 需 App Store 装，脚本给出提示）
#   6. 全部依赖就位后，构建 macOS app
#
# 注意：脚本用【干净的 PATH】调用新装的 flutter，避免 .zshrc 里鸿蒙 fork 抢先。

set -e

echo "=========================================="
echo " MD3Music macOS 环境安装"
echo "=========================================="

# ---------- 0. Xcode Command Line Tools ----------
echo ""
echo "==> [0/6] Xcode Command Line Tools"
if ! xcode-select -p >/dev/null 2>&1; then
  xcode-select --install
  echo "请在弹窗里点「安装」，完成后重新运行本脚本。"
  exit 0
else
  echo "    已安装：$(xcode-select -p)"
fi

# ---------- 1. Homebrew ----------
echo ""
echo "==> [1/6] Homebrew"
if ! command -v brew >/dev/null 2>&1; then
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  if [ -x /opt/homebrew/bin/brew ]; then
    echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> "$HOME/.zprofile"
    eval "$(/opt/homebrew/bin/brew shellenv)"
  else
    echo 'eval "$(/usr/local/bin/brew shellenv)"' >> "$HOME/.zprofile"
    eval "$(/usr/local/bin/brew shellenv)"
  fi
else
  echo "    已安装：$(brew --version | head -1)"
fi

# ---------- 2. Ruby + CocoaPods ----------
echo ""
echo "==> [2/6] Ruby 3.3 + CocoaPods"
brew install ruby
BREW_RUBY_BIN="$(brew --prefix ruby)/bin"
# brew 版 Ruby 的 gem 可执行目录
GEM_BIN="$(brew --prefix ruby)/lib/ruby/gems/3.3.0/bin"
[ -d "$GEM_BIN" ] || GEM_BIN="$(find "$(brew --prefix ruby)/lib/ruby/gems" -maxdepth 2 -type d -name bin | head -1)"
export PATH="$BREW_RUBY_BIN:$GEM_BIN:$PATH"
env PATH="$PATH" gem install cocoapods --no-document
echo "    CocoaPods: $(pod --version)"

# ---------- 3. Rust ----------
echo ""
echo "==> [3/6] Rust stable + Apple targets"
if ! command -v rustup >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  source "$HOME/.cargo/env"
fi
rustup toolchain install stable
rustup default stable
rustup target add aarch64-apple-darwin x86_64-apple-darwin
echo "    Rust: $(rustc --version) / cargo $(cargo --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')"

# ---------- 4. Flutter stable（独立目录，不动鸿蒙 fork）----------
echo ""
echo "==> [4/6] Flutter stable -> ~/flutter-stable"
FLUTTER_DIR="$HOME/flutter-stable"
if [ ! -d "$FLUTTER_DIR/.git" ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 "$FLUTTER_DIR"
fi
FLUTTER_BIN="$FLUTTER_DIR/bin"
# 关键：把新 Flutter 放到 PATH 最前，盖住 .zshrc 里的鸿蒙 fork
export PATH="$FLUTTER_BIN:$PATH"
# 国内镜像加速（可选，dl.google.com 通的话可删这两行）
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
flutter --version

# ---------- 5. 完整 Xcode 提示 ----------
echo ""
echo "==> [5/6] 检查完整 Xcode"
if [ ! -d "/Applications/Xcode.app" ]; then
  echo "    ⚠️  macOS 构建需要【完整 Xcode】（App Store 安装），仅有 CLT 不够。"
  echo "    请打开 App Store 安装 Xcode，装好后执行：sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  echo "    安装完成后重新运行：./scripts/tasks/macos.sh"
  exit 0
else
  echo "    已安装：$(xcode-select -p)"
fi

# ---------- 6. 构建 ----------
echo ""
echo "==> [6/6] 构建 MD3Music macOS app"
echo "    使用 Flutter: $(which flutter)"
bash scripts/tasks/macos.sh --open

echo ""
echo "=========================================="
echo " 完成！"
echo "=========================================="
