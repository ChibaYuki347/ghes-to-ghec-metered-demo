#!/usr/bin/env bash
# ============================================================================
# scripts/01-extract-ghes-users.sh
# ----------------------------------------------------------------------------
# GHES site admin shell から `ghe-user-csv` で全 user 一覧を CSV 出力する。
#
# 前提:
#   - GHES 管理 SSH (port 122) に admin ユーザーでアクセスできること
#   - SSH 公開鍵が GHES の admin ユーザーに登録されていること
#   - `.env` に GHES_ADMIN_HOST / GHES_ADMIN_SSH_PORT / GHES_ADMIN_SSH_KEY / GHES_USERS_CSV を設定済
#
# 使い方:
#   source .env
#   ./scripts/01-extract-ghes-users.sh
#
# Output:
#   ${GHES_USERS_CSV} (デフォルト: ./work/ghes-users.csv)
#   フィールド: login, email, name, role, suspended, last_active_at
# ============================================================================
set -euo pipefail

# ---------- 環境変数チェック ----------
: "${GHES_ADMIN_HOST:?Set GHES_ADMIN_HOST in .env (例: ghes.example.com)}"
: "${GHES_ADMIN_SSH_PORT:=122}"
: "${GHES_ADMIN_SSH_KEY:=$HOME/.ssh/id_ed25519}"
: "${GHES_USERS_CSV:=./work/ghes-users.csv}"

mkdir -p "$(dirname "${GHES_USERS_CSV}")"

echo "[*] Extracting GHES users from ${GHES_ADMIN_HOST}:${GHES_ADMIN_SSH_PORT}"
echo "[*] Output -> ${GHES_USERS_CSV}"

# ---------- SSH で ghe-user-csv 実行 ----------
# ghe-user-csv はデフォルトで全 user の CSV を stdout に出す。
# GHES version によってフィールドが微妙に違うので、念のため -h で header を確認可能:
#   ssh -p 122 -i ${GHES_ADMIN_SSH_KEY} admin@${GHES_ADMIN_HOST} 'ghe-user-csv -h'
ssh \
    -o StrictHostKeyChecking=accept-new \
    -p "${GHES_ADMIN_SSH_PORT}" \
    -i "${GHES_ADMIN_SSH_KEY}" \
    "admin@${GHES_ADMIN_HOST}" \
    'ghe-user-csv' \
    > "${GHES_USERS_CSV}"

# ---------- 件数表示 ----------
TOTAL=$(($(wc -l < "${GHES_USERS_CSV}") - 1))   # ヘッダ 1 行を除く
echo "[OK] Exported ${TOTAL} users -> ${GHES_USERS_CSV}"
echo ""
echo "[hint] 上位 5 件を確認:"
head -n 6 "${GHES_USERS_CSV}" | column -t -s,
