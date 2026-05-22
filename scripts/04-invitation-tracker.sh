#!/usr/bin/env bash
# ============================================================================
# scripts/04-invitation-tracker.sh
# ----------------------------------------------------------------------------
# GHEC Org の invitations / members を取得し、
# 招待対象 CSV と突き合わせて「未 accept」「accepted」「不明」を分類する。
#
# 前提:
#   - gh CLI v2+ がインストール済
#   - .env で GHEC_ORG / GITHUB_TOKEN (scope: read:org) を設定済
#
# 使い方:
#   source .env
#   ./scripts/04-invitation-tracker.sh
#
# Output:
#   ${WORK_DIR}/pending-invitations.csv  : まだ accept してない (login or email)
#   ${WORK_DIR}/accepted-members.csv     : 既に member になっている
#   ${WORK_DIR}/not-accepted.csv         : 招待対象 CSV と差し引いた「追い込み対象」
# ============================================================================
set -euo pipefail

: "${GHEC_ORG:?Set GHEC_ORG in .env}"
: "${GITHUB_TOKEN:?Set GITHUB_TOKEN in .env (scope: read:org)}"
: "${WORK_DIR:=./work}"
: "${INVITE_TARGET_CSV:=${WORK_DIR}/invite-target.csv}"

export GH_TOKEN="${GITHUB_TOKEN}"

mkdir -p "${WORK_DIR}"

PENDING="${WORK_DIR}/pending-invitations.csv"
MEMBERS="${WORK_DIR}/accepted-members.csv"
NOT_ACCEPTED="${WORK_DIR}/not-accepted.csv"

echo "[*] Org       : ${GHEC_ORG}"
echo "[*] Target    : ${INVITE_TARGET_CSV}"
echo ""

# ---------- 1. Pending invitations ----------
echo "[1/3] Fetching pending invitations..."
gh api -X GET "/orgs/${GHEC_ORG}/invitations?per_page=100" --paginate \
    | jq -r '
        ["email","login","role","invited_at"],
        (.[] | [.email // "", .login // "", .role // "", .created_at // ""])
        | @csv
    ' > "${PENDING}"

PENDING_COUNT=$(($(wc -l < "${PENDING}") - 1))
echo "    → ${PENDING_COUNT} pending invitations -> ${PENDING}"

# ---------- 2. Accepted members ----------
echo "[2/3] Fetching accepted members..."
gh api -X GET "/orgs/${GHEC_ORG}/members?per_page=100" --paginate \
    | jq -r '
        ["login","type"],
        (.[] | [.login // "", .type // ""])
        | @csv
    ' > "${MEMBERS}"

MEMBER_COUNT=$(($(wc -l < "${MEMBERS}") - 1))
echo "    → ${MEMBER_COUNT} accepted members -> ${MEMBERS}"

# ---------- 3. Not accepted = invite target − (pending + members) ----------
echo "[3/3] Computing not-accepted set..."

if [[ ! -f "${INVITE_TARGET_CSV}" ]]; then
    echo "    [warn] ${INVITE_TARGET_CSV} が無いので not-accepted は計算スキップ" >&2
    exit 0
fi

python3 - <<PY > "${NOT_ACCEPTED}"
import csv
from pathlib import Path

target_csv = Path("${INVITE_TARGET_CSV}")
pending_csv = Path("${PENDING}")
members_csv = Path("${MEMBERS}")

def lower(s):
    return (s or "").strip().lower()

pending_emails = set()
pending_logins = set()
with pending_csv.open(newline="", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        pending_emails.add(lower(row.get("email")))
        pending_logins.add(lower(row.get("login")))

member_logins = set()
with members_csv.open(newline="", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        member_logins.add(lower(row.get("login")))

writer = csv.writer(__import__("sys").stdout)
writer.writerow(["login", "email", "name", "status"])

with target_csv.open(newline="", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        login = lower(row.get("login"))
        email = lower(row.get("email"))

        if login in member_logins:
            continue  # already accepted
        if email in pending_emails or login in pending_logins:
            writer.writerow([row.get("login",""), row.get("email",""), row.get("name",""), "pending"])
        else:
            # 招待対象だったのに pending にも members にもない = 送信漏れ / failed
            writer.writerow([row.get("login",""), row.get("email",""), row.get("name",""), "not_sent_or_expired"])
PY

NOT_ACCEPTED_COUNT=$(($(wc -l < "${NOT_ACCEPTED}") - 1))
echo "    → ${NOT_ACCEPTED_COUNT} not yet accepted -> ${NOT_ACCEPTED}"

echo ""
echo "=================== SUMMARY ==================="
echo "  invite target   : $(($(wc -l < "${INVITE_TARGET_CSV}") - 1))"
echo "  accepted        : ${MEMBER_COUNT}  (全 Org member 数; 元から member な人も含む)"
echo "  pending         : ${PENDING_COUNT}"
echo "  not yet accepted: ${NOT_ACCEPTED_COUNT}  (= 追い込み対象)"
echo "==============================================="
echo ""
echo "[hint] 未 accept ユーザーリスト ${NOT_ACCEPTED} を社内通知で活用してください。"
echo "[hint] 'not_sent_or_expired' status のユーザーは scripts/03-mass-invite.sh で再送してください。"
