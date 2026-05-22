#!/usr/bin/env python3
# ============================================================================
# scripts/02-compute-user-diff.py
# ----------------------------------------------------------------------------
# GHES user list (CSV) と GHEC member list (JSON) を突合し、
# 「GHEC にまだ存在しない = 招待対象」のユーザーを CSV で出力する。
#
# 使い方:
#   python3 scripts/02-compute-user-diff.py \
#       --ghes-csv ./work/ghes-users.csv \
#       --ghec-json ./work/ghec-members.json \
#       --out ./work/invite-target.csv
#
# 突合ルール:
#   - GHES の login または email のいずれかが GHEC 側に存在 → 招待対象から除外
#   - GHES 側で suspended=true → 招待対象から除外
#   - email が空 → 招待対象から除外 (要 GHES 側で profile 補完)
# ============================================================================
import argparse
import csv
import json
import sys
from pathlib import Path


def normalize_email(value: str | None) -> str:
    """email を比較しやすいよう小文字 + strip。"""
    return (value or "").strip().lower()


def normalize_login(value: str | None) -> str:
    """login を比較しやすいよう小文字 + strip。"""
    return (value or "").strip().lower()


def load_ghes_csv(path: Path) -> list[dict]:
    with path.open(newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def load_ghec_json(path: Path) -> list[dict]:
    """`gh api /orgs/{org}/members --paginate` の出力 (= JSON array) を読む。"""
    with path.open(encoding="utf-8") as f:
        data = json.load(f)
    if isinstance(data, dict):
        # `--paginate` で list が wrap される場合に備えて
        data = data.get("items") or data.get("data") or []
    return data


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ghes-csv", required=True, type=Path)
    parser.add_argument("--ghec-json", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument(
        "--include-suspended",
        action="store_true",
        help="suspended=true のユーザーも招待対象に含める (デフォルト: 除外)",
    )
    args = parser.parse_args()

    ghes_users = load_ghes_csv(args.ghes_csv)
    ghec_members = load_ghec_json(args.ghec_json)

    # ---------- GHEC 側の既存 set を構築 ----------
    ghec_logins = {normalize_login(m.get("login")) for m in ghec_members}
    ghec_emails = {
        normalize_email(m.get("email"))
        for m in ghec_members
        if m.get("email")
    }

    # ---------- 差分計算 ----------
    invite_targets: list[dict] = []
    skipped_existing = 0
    skipped_suspended = 0
    skipped_no_email = 0

    for user in ghes_users:
        login = normalize_login(user.get("login"))
        email = normalize_email(user.get("email"))
        suspended = (user.get("suspended") or "").lower() in {"true", "1", "yes"}

        if not email:
            skipped_no_email += 1
            continue

        if suspended and not args.include_suspended:
            skipped_suspended += 1
            continue

        if login in ghec_logins or email in ghec_emails:
            skipped_existing += 1
            continue

        invite_targets.append({
            "login": user.get("login", ""),
            "email": user.get("email", ""),
            "name": user.get("name", ""),
        })

    # ---------- 出力 ----------
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=["login", "email", "name"])
        writer.writeheader()
        writer.writerows(invite_targets)

    # ---------- サマリ ----------
    print(f"[OK] {args.out}", file=sys.stderr)
    print(f"  total GHES users    : {len(ghes_users)}", file=sys.stderr)
    print(f"  total GHEC members  : {len(ghec_members)}", file=sys.stderr)
    print(f"  invite target       : {len(invite_targets)}", file=sys.stderr)
    print(f"  skipped (existing)  : {skipped_existing}", file=sys.stderr)
    print(f"  skipped (suspended) : {skipped_suspended}", file=sys.stderr)
    print(f"  skipped (no email)  : {skipped_no_email}", file=sys.stderr)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
