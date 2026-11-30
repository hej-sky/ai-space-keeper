#!/usr/bin/env bash
# Linux 构建脚本：在 Ubuntu/Debian 上生成 .deb 与可执行文件
# 用法：bash desktop/scripts/build-linux.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/app"

if ! command -v npm >/dev/null 2>&1; then
  echo "缺少 npm，请先安装 Node.js 20+" >&2
  exit 1
fi
if ! command -v cargo >/dev/null 2>&1; then
  echo "缺少 cargo，请先安装 Rust 1.90+" >&2
  exit 1
fi

cd "$APP"
npm ci
npm run tauri build -- --bundles deb

echo
echo "构建完成："
echo "  可执行文件：$APP/src-tauri/target/release/ai-spacekeeper"
echo "  deb 安装包：$APP/src-tauri/target/release/bundle/deb/"
