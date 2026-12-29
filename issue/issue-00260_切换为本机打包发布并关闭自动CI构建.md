---
uid: "00260"
type: CI
status: done
importance: p1
emergency: p1
updated-time: '2026-12-29T11:54:00+08:00'
created-time: '2026-12-28T09:46:30+08:00'
start-time: '2026-12-28T08:57:29+08:00'
closed-time: '2026-12-29T11:54:00+08:00'
created-version: 0.12.1
closed-version: 0.12.1
estimated-workhour:
actual-workhour:
commit-related:
  - f49a319e6e7df8158878c24c042b6b2bb8c11ee5
updated-by: github.com/DDonlien
created-by: github.com/DDonlien
assignees:
  - github.com/DDonlien
tags:
  - ci
  - release
---
# Description

GitHub Actions 上 `macos-26` runner 排队 15 分钟后自动取消，导致每次 push `main` 触发的 `CI` 与 `Release` workflow 失败。将日常打包发布切换为本机编译打包并上传至 Vercel Blob + GitHub Release，同时将 GitHub Actions 改为按需手动触发。

## 范围与验收

- [x] 新增 `scripts/release-local.sh` 与 `Makefile` 的 `make release` / `make release-dry-run` 入口，支持本机打包 `.app` -> `.dmg`、自动读取被 `.gitignore` 忽略的 `.env.release.local` 中的 `BLOB_READ_WRITE_TOKEN`、上传 Vercel Blob 与创建 GitHub Release（并提供 `--github-only` / `--dry-run` / `--allow-dirty`）
- [x] 将 `.github/workflows/ci.yml` 与 `.github/workflows/release.yml` 改为仅 `workflow_dispatch` 手动触发，不再每次 push/PR 自动占用 macOS runner
- [x] 通过 `make release-dry-run` 验证本机打包生成 `_builds/releases/QuotaBar-v0.12.1-aaa295e.dmg`
- [x] 配置本机 `BLOB_READ_WRITE_TOKEN` 后执行 `make release` 完成 `v0.12.1-f49a319` 上传与发布

# Comments

## 20261229-115400_Antigravity_Gemini-4-Neon-Medium-UNKNOWN

> f49a319e6e7df8158878c24c042b6b2bb8c11ee5

已完成 `Quota Bar v0.12.1-f49a319` 的本机全链路打包与发布：
- 通过 `vercel env pull .env.release.local --environment=production` 拉取生产 `BLOB_READ_WRITE_TOKEN`（文件已被 `.gitignore` 忽略），并在 `scripts/release-local.sh` 补充 `NODE_USE_ENV_PROXY=1` 自动适配 Node.js 26 代理。
- 执行 `make release`（22s）：产出 `_builds/releases/QuotaBar-v0.12.1-f49a319.dmg`（2.7 MB），已上传至 Vercel Blob 并更新 `releases/latest.json`，同步创建 GitHub Release `https://github.com/DDonlien/quota-bar/releases/tag/v0.12.1-f49a319`。

> [本次会话](conversation://41dce3a5-e516-4455-a97f-c514d21c0301)

---

## 20261228-094630_Antigravity_Gemini-4-Neon-Medium-UNKNOWN

完成本机打包发布脚本落地与 GitHub Actions 触发调整：
- 核实 CI 失败原因：run `52156767653`（Release）的 `Package .dmg + GitHub Release` 与 run `52156767634`（CI）均在排队等待 `macos-26` runner 15 分钟后被系统取消（`steps: []`）。
- 实现改动：新增 `scripts/release-local.sh`，更新 `Makefile`（新增 `release` / `release-dry-run`），将 `.github/workflows/ci.yml` 与 `.github/workflows/release.yml` 改为仅 `workflow_dispatch`。
- 本地验证：`bash -n scripts/release-local.sh` 与 `make release-dry-run` 通过，产出 `_builds/releases/QuotaBar-v0.12.1-aaa295e.dmg`（2.7M）。
- 待处理阻塞：本机环境当前未检测到 `BLOB_READ_WRITE_TOKEN`（且 `vercel` CLI 未登录），为避免只发 GitHub Release 而不更新 Vercel Blob 导致官网下载与自动更新停留在旧版，暂未执行正式上传；待在 `.env.release.local` 或环境变量补齐 `BLOB_READ_WRITE_TOKEN` 后即可执行 `make release`。

> [本次会话](conversation://41dce3a5-e516-4455-a97f-c514d21c0301)
