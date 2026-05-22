#!/usr/bin/env bash
# ============================================================================
# scripts/03-mass-invite.sh
# ----------------------------------------------------------------------------
# CSV (login, email, name) を読み、GHEC Org に invitation を batch 送信する。
# rate limit 配慮: 各送信後に INVITE_SLEEP_SECONDS 秒 sleep、
# HTTP 429 を踏んだら INVITE_BACKOFF_SECONDS 秒 sleep + retry。
# 1 日上限 INVITE_DAILY_LIMIT 件で自動 exit (翌日同じコマンドで続行可能)。
#
# 前提:
#   - gh CLI v2+ がインストール済 (`gh --version`)
#   - .env で GITHUB_TOKEN (scope: admin:org) を設定済
#
# 使い方:
#   source .env
#   ./scripts/03-mass-invite.sh
#
# dry run (5-10 名で動作確認):
#   source .env
#   head -n 6 ${INVITE_TARGET_CSV} > ${WORK_DIR}/dry-run.csv
#   INVITE_TARGET_CSV=${WORK_DIR}/dry-run.csv ./scripts/03-mass-invite.sh
# ============================================================================
set -euo pipefail

# ---------- 環境変数 ----------
: "${GHEC_ORG:?Set GHEC_ORG in .env (例: example-org)}"
: "${GITHUB_TOKEN:?Set GITHUB_TOKEN in .env (scope: admin:org)}"
: "${INVITE_TARGET_CSV:=./work/invite-target.csv}"
: "${INVITE_LOG:=./work/invitation-log.txt}"
: "${INVITE_SLEEP_SECONDS:=30}"
: "${INVITE_BACKOFF_SECONDS:=60}"
: "${INVITE_DAILY_LIMIT:=600}"

mkdir -p "$(dirname "${INVITE_LOG}")"

if [[ ! -f "${INVITE_TARGET_CSV}" ]]; then
    echo "[ERROR] ${INVITE_TARGET_CSV} not found. 先に scripts/02-compute-user-diff.py を実行してください。" >&2
    exit 1
fi

# gh CLI に PAT を渡す
export GH_TOKEN="${GITHUB_TOKEN}"

# ---------- カウンタ ----------
sent_count=0
ok_count=0
skip_count=0
fail_count=0

echo "[*] Org             : ${GHEC_ORG}"
echo "[*] Source CSV      : ${INVITE_TARGET_CSV}"
echo "[*] Log file        : ${INVITE_LOG}"
echo "[*] Sleep per send  : ${INVITE_SLEEP_SECONDS}s"
echo "[*] Daily limit     : ${INVITE_DAILY_LIMIT}"
echo ""

# ---------- 送信ループ ----------
# CSV ヘッダをスキップして email 列 (= 2 列目) を読む
tail -n +2 "${INVITE_TARGET_CSV}" | while IFS=, read -r login email name _rest; do
    # 空行スキップ
    [[ -z "${email}" ]] && continue

    # 日次上限到達でループを抜ける
    if (( sent_count >= INVITE_DAILY_LIMIT )); then
        echo "[!] Daily limit ${INVITE_DAILY_LIMIT} reached. Stopping. Re-run tomorrow." | tee -a "${INVITE_LOG}"
        break
    fi

    sent_count=$((sent_count + 1))

    # ---------- gh api で POST ----------
    # HTTP 201 → OK
    # HTTP 422 (already_a_member / already_invited) → skip
    # HTTP 429 → backoff + retry (1 回まで)
    # 他 → fail
    attempt=0
    while true; do
        attempt=$((attempt + 1))

        if response=$(gh api \
                --method POST \
                -H "Accept: application/vnd.github+json" \
                "/orgs/${GHEC_ORG}/invitations" \
                -f "email=${email}" \
                -f "role=direct_member" \
                2>&1); then
            ok_count=$((ok_count + 1))
            echo "$(date -u +'%Y-%m-%dT%H:%M:%SZ') OK ${email}" | tee -a "${INVITE_LOG}"
            break
        else
            # gh api は non-2xx で stderr にエラー JSON を含む
            if echo "${response}" | grep -qi "already a member\|already_invited\|already exists"; then
                skip_count=$((skip_count + 1))
                echo "$(date -u +'%Y-%m-%dT%H:%M:%SZ') SKIP ${email} (already member or invited)" | tee -a "${INVITE_LOG}"
                break
            fi

            if echo "${response}" | grep -qi "429\|rate.limit"; then
                if (( attempt >= 2 )); then
                    fail_count=$((fail_count + 1))
                    echo "$(date -u +'%Y-%m-%dT%H:%M:%SZ') FAILED ${email} (rate limit after retry)" | tee -a "${INVITE_LOG}"
                    break
                fi
                echo "[!] HTTP 429 — sleeping ${INVITE_BACKOFF_SECONDS}s before retry" | tee -a "${INVITE_LOG}"
                sleep "${INVITE_BACKOFF_SECONDS}"
                continue
            fi

            fail_count=$((fail_count + 1))
            echo "$(date -u +'%Y-%m-%dT%H:%M:%SZ') FAILED ${email} (response: ${response//$'\n'/ })" | tee -a "${INVITE_LOG}"
            break
        fi
    done

    # 各送信後の rate limit guard
    sleep "${INVITE_SLEEP_SECONDS}"
done

echo ""
echo "=================== SUMMARY ==================="
echo "  attempted : ${sent_count}"
echo "  ok        : ${ok_count}"
echo "  skipped   : ${skip_count}"
echo "  failed    : ${fail_count}"
echo "==============================================="
