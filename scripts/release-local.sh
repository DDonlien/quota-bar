#!/bin/bash
set -euo pipefail

# 本机打包 .app -> .dmg，并发布到 Vercel Blob + GitHub Release。
#
# 用法：
#   ./scripts/release-local.sh [--dry-run] [--allow-dirty] [--github-only]
#
# 环境变量：
#   BLOB_READ_WRITE_TOKEN  已配置时上传 .dmg + releases/latest.json 到 Vercel Blob，
#                          GitHub Release 仅保留 tag + 源码归档（与原 release.yml 一致）；
#                          未配置或传 --github-only 时，将 .dmg 直接作为 GitHub Release 附件上传。

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CONTAINER="$(cd "$REPO_ROOT/.." && pwd)"
BUILD_ROOT="$CONTAINER/_builds"
RELEASES_DIR="$BUILD_ROOT/releases"
TOOLS_DIR="$BUILD_ROOT/.release-tools"

APP_NAME="QuotaBar"
APP_BUNDLE_NAME="Quota Bar"
REPO_SLUG="DDonlien/quota-bar"

DRY_RUN=false
ALLOW_DIRTY=false
GITHUB_ONLY=false

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    --allow-dirty) ALLOW_DIRTY=true ;;
    --github-only) GITHUB_ONLY=true ;;
    -h|--help)
      echo "用法: $0 [--dry-run] [--allow-dirty] [--github-only]"
      exit 0
      ;;
    *)
      echo "ERROR: 未知参数: $arg" >&2
      exit 1
      ;;
  esac
done

cd "$REPO_ROOT"

# 若当前 shell 未注入 BLOB_READ_WRITE_TOKEN，自动尝试从被 git 忽略的 .env.release.local 加载
if [ -z "${BLOB_READ_WRITE_TOKEN:-}" ] && [ -f "$REPO_ROOT/.env.release.local" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$REPO_ROOT/.env.release.local"
  set +a
fi

# Node.js 24+ 内置 fetch 默认忽略 HTTP(S)_PROXY，配了代理时自动开启
if [ -n "${HTTPS_PROXY:-}${HTTP_PROXY:-}" ] && [ -z "${NODE_USE_ENV_PROXY:-}" ]; then
  export NODE_USE_ENV_PROXY=1
fi

# 1. 检查版本号与 Git 状态
VERSION_FILE="$REPO_ROOT/VERSION"
if [ ! -f "$VERSION_FILE" ]; then
  echo "ERROR: 找不到 VERSION 文件: $VERSION_FILE" >&2
  exit 1
fi
BASE_VERSION="$(tr -d '[:space:]' < "$VERSION_FILE")"
if ! echo "$BASE_VERSION" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "ERROR: VERSION 文件内容必须是 X.Y.Z 形式（收到: '$BASE_VERSION'）" >&2
  exit 1
fi

if [ "$ALLOW_DIRTY" = false ]; then
  if [ -n "$(git status --porcelain -- macos VERSION)" ]; then
    echo "ERROR: macos/ 或 VERSION 存在未提交改动，请先提交后再发布（或传 --allow-dirty 跳过）" >&2
    git status -sb -- macos VERSION >&2
    exit 1
  fi
fi

FULL_SHA="$(git rev-parse HEAD)"
SHORT_SHA="$(git rev-parse --short HEAD)"
TAG="v${BASE_VERSION}-${SHORT_SHA}"

echo "==> 准备发布 Quota Bar ${TAG} (commit ${FULL_SHA})"

# 2. 检查 gh 登录状态、远端 commit 可达性、以及 tag 是否已存在
if [ "$DRY_RUN" = false ]; then
  command -v gh >/dev/null 2>&1 || { echo "ERROR: 未找到 gh CLI" >&2; exit 1; }
  gh auth status --hostname github.com >/dev/null 2>&1 || {
    echo "ERROR: gh 未登录 github.com，请先执行 gh auth login" >&2
    exit 1
  }
  if [ -z "$(git branch -r --contains "$FULL_SHA")" ]; then
    echo "ERROR: 当前 commit ${SHORT_SHA} 尚未推送到远端分支，请先 git push 再发布" >&2
    exit 1
  fi
  if gh release view "$TAG" --repo "$REPO_SLUG" >/dev/null 2>&1; then
    echo "ERROR: GitHub Release ${TAG} 已存在，停止发布以避免覆盖" >&2
    exit 1
  fi
fi

# 3. 本机打包 .app
echo "==> 本机打包 .app..."
(cd "$REPO_ROOT/macos" && ./scripts/build-app.sh)

APP_PATH="$BUILD_ROOT/latest/${APP_BUNDLE_NAME}.app"
if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: build-app.sh 未生成预期产物: $APP_PATH" >&2
  exit 1
fi

# 4. 打包 .dmg
echo "==> 打包 .dmg..."
mkdir -p "$RELEASES_DIR"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/quotabar-release.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

STAGE="$TMP_DIR/dmg-stage"
mkdir -p "$STAGE"
cp -R "$APP_PATH" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

DMG_PATH="$RELEASES_DIR/${APP_NAME}-${TAG}.dmg"
hdiutil create \
  -volname "$APP_BUNDLE_NAME" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

ls -lh "$DMG_PATH"

USE_BLOB=false
if [ "$GITHUB_ONLY" = false ]; then
  if [ -n "${BLOB_READ_WRITE_TOKEN:-}" ]; then
    USE_BLOB=true
  elif [ "$DRY_RUN" = false ]; then
    echo "ERROR: 缺少 BLOB_READ_WRITE_TOKEN，无法更新 Vercel Blob 上的 releases/latest.json。" >&2
    echo "       请将 BLOB_READ_WRITE_TOKEN=... 写入 ${REPO_ROOT}/.env.release.local（已 gitignore）" >&2
    echo "       或导出到环境变量后重试；如确需仅上传到 GitHub Release，请追加 --github-only。" >&2
    exit 1
  fi
fi

if [ "$DRY_RUN" = true ]; then
  echo ""
  echo "✅ [dry-run] 本地打包完成: $DMG_PATH"
  if [ "$USE_BLOB" = true ]; then
    echo "   实际发布将：上传 .dmg + manifest 到 Vercel Blob，并创建 source-only GitHub Release (${TAG})"
  elif [ "$GITHUB_ONLY" = true ]; then
    echo "   实际发布将：仅上传 .dmg 到 GitHub Release (${TAG})"
  else
    echo "   ⚠️  当前未检测到 BLOB_READ_WRITE_TOKEN：正式执行 make release 前请先在 .env.release.local 配置该 token（或传 --github-only）"
  fi
  exit 0
fi

# 5. 上传 Vercel Blob（如已配置）并创建 GitHub Release
GH_NOTES="$TMP_DIR/gh-release-notes.md"

if [ "$USE_BLOB" = true ]; then
  echo "==> 上传 .dmg 与 manifest 到 Vercel Blob..."
  BLOB_NOTES="$TMP_DIR/blob-release-notes.txt"
  cat > "$BLOB_NOTES" <<'NOTE'
Local macOS build from this commit. Install: open the dmg and drag Quota Bar into Applications.
First launch requires right-click → Open (unsigned / not notarized).
NOTE

  if [ ! -d "$TOOLS_DIR/node_modules/@vercel/blob" ]; then
    mkdir -p "$TOOLS_DIR"
    npm --prefix "$TOOLS_DIR" install --no-save @vercel/blob
  fi
  cp "$REPO_ROOT/scripts/upload-release.mjs" "$TOOLS_DIR/upload-release.mjs"
  node "$TOOLS_DIR/upload-release.mjs" "$DMG_PATH" "$TAG" "$BASE_VERSION" "$BLOB_NOTES"

  cat > "$GH_NOTES" <<EOF
Local macOS build from \`${FULL_SHA}\`.

**下载安装包**：<https://quotabar.ddonlien.com/>

安装包托管在官网（Vercel Blob），本 Release 保留 tag 与源码归档；源码始终开源，可自行编译。
EOF

  echo "==> 创建 GitHub Release (${TAG}, source-only)..."
  gh release create "$TAG" \
    --repo "$REPO_SLUG" \
    --target "$FULL_SHA" \
    --title "Quota Bar ${TAG}" \
    --notes-file "$GH_NOTES"
else
  echo "==> 未配置 BLOB_READ_WRITE_TOKEN（或指定了 --github-only），直接将 .dmg 上传至 GitHub Release..."
  cat > "$GH_NOTES" <<EOF
Local macOS build from \`${FULL_SHA}\`.

**Install**

1. Download \`${APP_NAME}-${TAG}.dmg\` below.
2. Open it (double-click).
3. Drag **Quota Bar** into **Applications** — or just double-click it inside the DMG window to run from there.

> First launch requires right-click → Open. The binary is ad-hoc signed and not notarized.
EOF

  echo "==> 创建 GitHub Release (${TAG}, with .dmg)..."
  gh release create "$TAG" "$DMG_PATH" \
    --repo "$REPO_SLUG" \
    --target "$FULL_SHA" \
    --title "Quota Bar ${TAG}" \
    --notes-file "$GH_NOTES"
fi

RELEASE_URL="$(gh release view "$TAG" --repo "$REPO_SLUG" --json url --jq .url)"
echo ""
echo "✅ 发布完成: Quota Bar ${TAG}"
echo "   DMG:     ${DMG_PATH}"
echo "   Release: ${RELEASE_URL}"
