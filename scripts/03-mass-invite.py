#!/usr/bin/env python3
# ============================================================================
# scripts/03-mass-invite.py
# ----------------------------------------------------------------------------
# scripts/03-mass-invite.sh の Python 版。
# requests + HTTP 429 / 5xx 自動 retry + exponential backoff。
#
# 前提:
#   - Python 3.9+
#   - pip install requests
#   - .env で GITHUB_TOKEN (scope: admin:org) を設定済
#
# 使い方:
#   source .env
#   python3 scripts/03-mass-invite.py
#
# dry run:
#   source .env
#   head -n 6 ${INVITE_TARGET_CSV} > ${WORK_DIR}/dry-run.csv
#   INVITE_TARGET_CSV=${WORK_DIR}/dry-run.csv python3 scripts/03-mass-invite.py
# ============================================================================
from __future__ import annotations

import csv
import os
import sys
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path

try:
    import requests
except ImportError:
    print("[ERROR] `requests` not installed. Run: pip install requests", file=sys.stderr)
    raise SystemExit(2)


# ---------- 設定 ----------
@dataclass(frozen=True)
class Config:
    org: str
    token: str
    csv_path: Path
    log_path: Path
    sleep_seconds: float
    backoff_seconds: float
    daily_limit: int
    max_retries: int = 3


def load_config() -> Config:
    try:
        org = os.environ["GHEC_ORG"]
        token = os.environ["GITHUB_TOKEN"]
    except KeyError as missing:
        print(f"[ERROR] Required env var not set: {missing}", file=sys.stderr)
        raise SystemExit(2)

    return Config(
        org=org,
        token=token,
        csv_path=Path(os.environ.get("INVITE_TARGET_CSV", "./work/invite-target.csv")),
        log_path=Path(os.environ.get("INVITE_LOG", "./work/invitation-log.txt")),
        sleep_seconds=float(os.environ.get("INVITE_SLEEP_SECONDS", "30")),
        backoff_seconds=float(os.environ.get("INVITE_BACKOFF_SECONDS", "60")),
        daily_limit=int(os.environ.get("INVITE_DAILY_LIMIT", "600")),
    )


# ---------- ログ ----------
def log(handle, line: str) -> None:
    ts = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    msg = f"{ts} {line}"
    print(msg)
    handle.write(msg + "\n")
    handle.flush()


# ---------- メインロジック ----------
def invite_user(
    session: requests.Session, cfg: Config, email: str, log_fp,
) -> str:
    """Return: 'ok' / 'skip' / 'fail'."""
    url = f"https://api.github.com/orgs/{cfg.org}/invitations"
    payload = {"email": email, "role": "direct_member"}

    for attempt in range(1, cfg.max_retries + 1):
        try:
            r = session.post(url, json=payload, timeout=30)
        except requests.RequestException as exc:
            log(log_fp, f"FAILED {email} (request exception: {exc!r})")
            return "fail"

        if r.status_code == 201:
            log(log_fp, f"OK {email}")
            return "ok"

        if r.status_code == 422:
            # already_a_member / already_invited
            body_lower = r.text.lower()
            if "already" in body_lower:
                log(log_fp, f"SKIP {email} (already member or invited)")
                return "skip"
            log(log_fp, f"FAILED {email} (422 unprocessable: {r.text[:200]})")
            return "fail"

        if r.status_code in (429, 502, 503, 504):
            wait = cfg.backoff_seconds * attempt  # linear backoff
            log(log_fp, f"HTTP {r.status_code} — sleeping {wait:.0f}s (attempt {attempt}/{cfg.max_retries})")
            time.sleep(wait)
            continue

        log(log_fp, f"FAILED {email} (HTTP {r.status_code}: {r.text[:200]})")
        return "fail"

    log(log_fp, f"FAILED {email} (max retries exhausted)")
    return "fail"


def main() -> int:
    cfg = load_config()

    if not cfg.csv_path.exists():
        print(f"[ERROR] {cfg.csv_path} not found. Run scripts/02-compute-user-diff.py first.", file=sys.stderr)
        return 1

    cfg.log_path.parent.mkdir(parents=True, exist_ok=True)

    session = requests.Session()
    session.headers.update({
        "Authorization": f"Bearer {cfg.token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    })

    ok = skip = fail = sent = 0

    with cfg.log_path.open("a", encoding="utf-8") as log_fp, \
         cfg.csv_path.open(newline="", encoding="utf-8") as csv_fp:

        reader = csv.DictReader(csv_fp)
        for row in reader:
            email = (row.get("email") or "").strip()
            if not email:
                continue

            if sent >= cfg.daily_limit:
                log(log_fp, f"Daily limit {cfg.daily_limit} reached. Stopping. Re-run tomorrow.")
                break

            sent += 1
            result = invite_user(session, cfg, email, log_fp)
            if result == "ok":
                ok += 1
            elif result == "skip":
                skip += 1
            else:
                fail += 1

            time.sleep(cfg.sleep_seconds)

    print("")
    print("=================== SUMMARY ===================")
    print(f"  attempted : {sent}")
    print(f"  ok        : {ok}")
    print(f"  skipped   : {skip}")
    print(f"  failed    : {fail}")
    print("===============================================")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
