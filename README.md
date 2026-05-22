# ghes-to-ghec-metered-demo

**GHES → GHEC Non-EMU + Azure Metered 最低限セットアップ デモ** / GHES to GitHub Enterprise Cloud (Non-EMU) + Azure Metered Billing — Minimum Setup Demo

> ⚠️ このリポは GHES (GitHub Enterprise Server) を継続利用しつつ、課金だけを **GHEC (GitHub Enterprise Cloud) + Azure Metered (Azure 従量課金)** に切り替える、最小工数の移行シナリオをデモ用に整理した教材リポジトリです。GitHub Solutions Engineer / Microsoft account team / お客様 IT 部門 / 運用パートナーの間で「実際に何をやるのか」を共有するためのリファレンス実装を含みます。

---

## 🎯 このリポは何を解決するか / What this repo solves

GHES → GHEC の課金切替には大きく 3 つの「ユーザー登録手段」があり、どれを選ぶかで作業量・必要 IdP コンポーネント・コストが大きく変わります。本リポは:

1. **3 オプション (SCIM / REST API mass invitation / Web UI) を客観比較**
2. **数千名規模・one-shot 登録の現実的な推奨パス** (= REST API mass invitation) のサンプルスクリプトを提供
3. **EMU (Enterprise Managed Users) や Data Residency に踏み込まないシンプルなスコープ**で、まず Metered 切替の期限を守る
4. **将来 EMU 化したくなった時のために、選択した手段が持つ「再構築コスト」も明記**

を目的にしています。

---

## 📋 シナリオ前提 / Scenario

| 項目 | 値 (本サンプル) |
|---|---|
| 現行 GitHub | **GHES** (オンプレ運用、約 N=2,000 名) |
| 現行課金 | オンプレ per-user license |
| 切替後 | **GHEC standard (Non-EMU)** + **Azure Metered (従量課金)** |
| 既存 cloud user 数 | 約 300 名 → 差分 1,700 名を新規追加 (本サンプル想定) |
| 期限 | **D-Day** (現契約更新タイミング) ※ブリッジライセンスで D+30 まで延長可 |
| GitHub ↔ cloud 関係 | **GHES + GHEC 併用** (GitHub Connect 経由でライセンス sync) |
| Identity 戦略 | GHES 側 SAML/LDAP は変更なし。GHEC 側はユーザーアカウントだけ作る |
| 将来計画 | EMU + GHEC-DR (Data Residency) 移行は別途検討、本リポ範囲外 |

> **★ 規模を変える場合**: ユーザー数 N、既存 cloud user 数、Org 数、期限はすべて本サンプルの値を読み替えてください。基本フローはユーザー数 100〜数万でも変わりません。

---

## 🧭 3 つの選択肢 / Three options (詳細: [`docs/01-three-options-comparison.md`](./docs/01-three-options-comparison.md))

| 手段 | 推奨度 | SAML SSO 必須? | OAuth Authorizer seat? | 1,700 名所要時間 | ライフサイクル管理 |
|---|---|---|---|---|---|
| **Option A: SCIM (Entra Enterprise App)** | △ | ✅ 必須 | ✅ 1 seat 消費 | 数時間 (自動) | 自動 (継続) |
| **Option B: REST API mass invitation (PAT)** | ⭐ **推奨** | ❌ 不要 | ❌ 不要 | 1〜2 日 (rate limit) | 手動 / 別 script |
| **Option C: Web UI bulk invite** | △ | ❌ 不要 | ❌ 不要 | 数日 (50/batch × 34) | なし |

**「1,700 名 one-shot + 将来 EMU で再構築」想定の本シナリオでは Option B (REST API) を第一候補に推奨**。SAML SSO 設定 / Entra テナント追加 / OAuth Authorizer の seat 消費を回避でき、短期間で完了します。詳細根拠は [`docs/01-three-options-comparison.md`](./docs/01-three-options-comparison.md)。

---

## 📚 ドキュメント / Docs

| # | ドキュメント | 内容 |
|---|---|---|
| 00 | [`docs/00-overview.md`](./docs/00-overview.md) | 全体像、アクター / テナント整理、SAML 基礎 |
| 01 | [`docs/01-three-options-comparison.md`](./docs/01-three-options-comparison.md) | 3 オプションの定量比較と推奨マトリクス |
| 02 | [`docs/02-option-b-rest-api-mass-invitation.md`](./docs/02-option-b-rest-api-mass-invitation.md) | **★ Option B 完全手順** (PAT 発行 → mass invite → tracker) |
| 03 | [`docs/03-option-a-scim.md`](./docs/03-option-a-scim.md) | Option A (Entra SCIM) を採る場合の追加手順 |
| 04 | [`docs/04-option-c-web-ui.md`](./docs/04-option-c-web-ui.md) | Option C (Web UI 手動) を採る場合の手順 |
| 05 | [`docs/05-azure-subscription-linking.md`](./docs/05-azure-subscription-linking.md) | GHEC Enterprise account に Azure subscription を紐付け |
| 06 | [`docs/06-pitfalls.md`](./docs/06-pitfalls.md) | 落とし穴と回避策 (rate limit / SAML session / EMU 再構築) |
| 07 | [`docs/07-faq.md`](./docs/07-faq.md) | FAQ + 公式 docs リンク集 |
| 08 | [`docs/08-saml-sso-decision-and-setup.md`](./docs/08-saml-sso-decision-and-setup.md) | **SAML SSO 採用判断と設定方法** (Org-level / Enterprise-level、Entra/Okta 別、落とし穴) |

---

## 🛠 スクリプト / Scripts (詳細: [`docs/02-option-b-rest-api-mass-invitation.md`](./docs/02-option-b-rest-api-mass-invitation.md))

| # | スクリプト | 用途 |
|---|---|---|
| 01 | [`scripts/01-extract-ghes-users.sh`](./scripts/01-extract-ghes-users.sh) | GHES site admin shell から `ghe-user-csv` で全 user 抽出 |
| 02 | [`scripts/02-compute-user-diff.py`](./scripts/02-compute-user-diff.py) | GHES CSV − GHEC member list = 招待対象差分を計算 |
| 03 | [`scripts/03-mass-invite.sh`](./scripts/03-mass-invite.sh) | Bash + gh CLI 版 mass invitation (rate limit 対応) |
| 03 | [`scripts/03-mass-invite.py`](./scripts/03-mass-invite.py) | Python + requests 版 (HTTP 429 backoff + retry) |
| 04 | [`scripts/04-invitation-tracker.sh`](./scripts/04-invitation-tracker.sh) | pending invitations を取得し未 accept リストを生成 |
| 05 | [`scripts/05-link-azure-subscription.md`](./scripts/05-link-azure-subscription.md) | Azure subscription 紐付け手順 (UI 操作なのでスクリプト無し) |

---

## 🚀 クイックスタート / Quickstart

```bash
# 1. 環境変数の準備
cp .env.example .env
# .env を編集して GHEC_ORG / GITHUB_TOKEN / GHES_ADMIN_HOST 等を埋める

# 2. GHES から user list 抽出 (要: GHES site admin 権限)
source .env
./scripts/01-extract-ghes-users.sh
# → ${GHES_USERS_CSV} に保存される

# 3. GHEC member と差分計算
gh api -X GET "/orgs/${GHEC_ORG}/members" --paginate > ${GHEC_MEMBERS_JSON}
python3 scripts/02-compute-user-diff.py \
    --ghes-csv ${GHES_USERS_CSV} \
    --ghec-json ${GHEC_MEMBERS_JSON} \
    --out ${INVITE_TARGET_CSV}

# 4. dry run (5-10 名で検証)
head -n 6 ${INVITE_TARGET_CSV} > ${WORK_DIR}/dry-run.csv
INVITE_TARGET_CSV=${WORK_DIR}/dry-run.csv ./scripts/03-mass-invite.sh

# 5. 本番送信 (1 日 600 名ペース × 数日)
./scripts/03-mass-invite.sh

# 6. 進捗確認
./scripts/04-invitation-tracker.sh
```

> 📝 **PAT のスコープ**: classic PAT なら `admin:org`、fine-grained PAT なら `Organization permissions → Members: Read and write` のみで十分。詳細は [`docs/02-option-b-rest-api-mass-invitation.md`](./docs/02-option-b-rest-api-mass-invitation.md) §2 を参照。

---

## ✋ このリポでカバー**しない**こと / Out of scope

- **EMU (Enterprise Managed Users) への移行** — 別フェーズ。本リポは Non-EMU のみ。
- **GHEC-DR (Data Residency, `*.ghe.com`) への移行** — 別フェーズ。本リポは `github.com` 上の GHEC standard のみ。
- **Enterprise-level SAML / SCIM** — 本リポは Org-level (Option A 採用時のみ) で完結。Enterprise-level は EMU 化時に検討。
- **GHES サーバ自体の Azure 上デプロイ** — 姉妹リポ [`ChibaYuki347/ghes-to-ghecdr-verification`](https://github.com/ChibaYuki347/ghes-to-ghecdr-verification) を参照。
- **Cross-tenant Sync (CTS) を使った IdP 集約** — EMU 化時に検討。
- **GitHub Actions / Packages / Codespaces などのサービス利用設計** — 本リポはユーザー登録 + 課金切替に集中。

---

## 📜 ライセンス / License

[MIT](./LICENSE) — Copyright (c) 2026 ChibaYuki347

> ⚠️ 本リポに含まれる情報は教育目的であり、実環境への適用にあたっては必ず最新の [GitHub Docs](https://docs.github.com) および [Microsoft Learn](https://learn.microsoft.com) を参照してください。API rate limit / 価格 / GUI フローは変更される可能性があります。
