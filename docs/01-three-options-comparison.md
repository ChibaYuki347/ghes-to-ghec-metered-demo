# 01. 3 つの選択肢の比較 / Three Options Comparison

**「数千名 one-shot + 将来 EMU で再構築」シナリオでは Option B (REST API) を推奨**。

---

## 1.1 3 つの選択肢 (Three options)

GHEC Org に N 名を一括登録する手段は大きく 3 つあります。

### A. Option A: SCIM (Entra Enterprise App provisioning)

**何**: Entra ID の Enterprise Application で GitHub Org に対する SCIM provisioning を有効化。Entra にユーザーを assignment すると、SCIM API 経由で GitHub に POST → invite メール送信 → ユーザー accept。

**必要なもの**:
- Org-level SAML SSO 有効化 (SCIM API の前提)
- Entra Enterprise App (`GitHub Enterprise Cloud - Organization` gallery app)
- ユーザー管理用 Entra テナント (テナント ②、Entra Free で可)
- OAuth Authorizer = dedicated service account (= **GHEC 1 seat 消費**、ライセンス費別途)
- Entra に N 名を Member 登録 (Graph API or CSV)
- Entra Enterprise App への手動 assignment (P1 なしのため動的グループ不可)

**メリット**:
- 自動同期: Entra でユーザー status 変更 → GitHub に自動反映 (deactivate, role 変更等)
- 標準的なエンタープライズ IdP 統合パターン
- 将来 EMU 化時にも Enterprise-level SCIM に拡張しやすい

**デメリット**:
- 初期設定が複雑 (SAML metadata 交換、cert 管理、OAuth authorize)
- **SAML SSO 設定が前提** (= 作業時間 + 知識が必要)
- **OAuth Authorizer = 1 seat 消費** (永続的)
- SAML session 24h expire の運用課題
- ユーザー管理用 Entra テナントの維持コスト (admin 工数)
- P1 なしでは scoping filter / 動的 group が使えず、Entra Free への N 名 user 登録自体が手作業 batch

**所要時間**:
- 初期設定: 3-5 営業日 (SAML metadata, Entra App, OAuth authorize, テスト含む)
- ユーザー登録: Entra 登録 1 日 (Graph API) + SCIM provisioning 数時間
- **合計: 1-2 週間**

→ 詳細手順: [`03-option-a-scim.md`](./03-option-a-scim.md)

---

### B. Option B: REST API mass invitation (PAT) ⭐ 推奨

**何**: GitHub Org owner の PAT を使い、`POST /orgs/{org}/invitations` REST API endpoint を叩いて N 名分の invitation を batch で送信。ユーザーはメール受信 → accept で Org join。

**必要なもの**:
- GHEC Org owner アカウント (既存の 1 アカウントで OK、推奨: dedicated service account)
- PAT (scope: `admin:org`) — classic or fine-grained PAT 両方対応
- ユーザーのメールアドレスリスト (CSV) — GHES からの差分抽出データ
- Shell / Python / PowerShell スクリプト
- **Entra テナント ② は不要** (= テナント ① の課金用だけで完結)

**メリット**:
- **SAML SSO 設定不要** (= テナント ② の SAML 設定一式が不要)
- **OAuth Authorizer の seat 消費不要**
- Entra Enterprise App 設定不要
- スクリプトで自動化、レビュー可能
- one-shot 登録のシンプルなオペレーション
- **テナント数を半分に削減** (課金用テナント ① のみで OK)
- 将来 EMU 化時には全 user を改めて Enterprise-level SCIM に移行する想定なので、現フェーズで SCIM に投資する ROI が低い

**デメリット**:
- **ライフサイクル管理は別途必要**: ユーザー deactivate, role 変更等は別 script で `DELETE /orgs/{org}/members/{username}` 等を呼ぶ
- **rate limit に注意**: GitHub の invitation API は spam 防止のため reasonable な rate limit あり (公式数値は明示されていない、実測ベースで 50-100/hour を推奨)

**所要時間**:
- 初期設定: 1-2 営業日 (PAT 発行、スクリプト作成、テスト)
- ユーザー登録: rate limit 考慮し N=1,700 で 2-3 営業日で完了
- **合計: 3-5 営業日**

→ 詳細手順: [`02-option-b-rest-api-mass-invitation.md`](./02-option-b-rest-api-mass-invitation.md)

---

### C. Option C: Web UI bulk invite (手動)

**何**: GHEC Org → People → "Invite a member" UI で email を貼り付け、batch (~50 件 / batch) で invitation 送信。

**必要なもの**:
- GHEC Org owner アカウント (Web ブラウザ操作)
- N=1,700 / 50 = 34 batch の手作業 (約 30 分〜1 時間 / 1 admin)

**メリット**:
- 技術スキル不要 (admin が web ブラウザで操作)
- PAT 発行も不要
- SCIM/SAML 設定不要

**デメリット**:
- 手作業のため **人的ミスのリスク**
- 監査ログが薄い (GitHub audit log 頼み)
- スクリプト化できないため、追加分の handling が手作業に
- N=1,700 規模だと作業者が疲れる (現実的でない)

**所要時間**: 1-2 営業日 (集中作業)、ただし作業ミス頻発リスク。

→ 詳細手順: [`04-option-c-web-ui.md`](./04-option-c-web-ui.md)

---

## 1.2 推奨マトリクス / Recommendation matrix

| シナリオ | 推奨 Option | 理由 |
|---|---|---|
| **N 名 one-shot + 将来 EMU で再構築** (= **本シナリオ**) | ⭐ **B (REST API)** | SCIM の自動化メリット < 設定コスト + seat 消費の負担 |
| 継続的にユーザーが増減し、自動同期が必要 | A (SCIM) | ライフサイクル自動化の ROI が高い |
| 100 名以下の小規模 | C (UI) | 手作業でも回る |
| EMU 化済 + 大規模 (1,000+ 名) | A (Enterprise-level SCIM) | EMU は SAML/SCIM 強制 + Enterprise-level SCIM が前提 |

---

## 1.3 「Option B 推奨」を関係者に説明する論点

5 つのポイントで関係者の懸念に答える形で整理:

1. **SAML SSO は今回必須ではない**
   - エンドユーザーは GHES で sign-in を続ける。GHEC 側は **ライセンスカウント目的でのアカウント存在だけ** あれば成立。
   - SAML SSO は将来 EMU 化時に Enterprise-level で改めて設計する。今回は **暫定構成** であって、SCIM に「投資」する価値が低い。

2. **OAuth Authorizer seat の永続コストを避けられる**
   - Option A は dedicated service account を OAuth Authorizer として消費し続ける。
   - Option B は PAT 発行者 (org owner) が既存アカウントで OK (ただし退職リスク対策に dedicated service account 化は推奨)。

3. **EMU 化フェーズへの「乗り換えコスト」が小さい**
   - Option A で組んだ Entra テナント ② + SCIM 設定は EMU 化時に **作り直し** (Enterprise-level SCIM に切替が必要)。
   - Option B は Entra 側に投資ゼロなので、EMU 化時の「破棄コスト」がない。

4. **rate limit リスクは管理可能**
   - 30〜60 秒 sleep、HTTP 429 で 60 秒 backoff、複数日分割で回避可能。
   - N=1,700 でもブリッジ期限 (D+30) まで十分余裕。

5. **監査ログは Option A と同等**
   - `GET /orgs/{org}/audit-log` で `org.invite_member` イベントを記録。SCIM provisioning logs と情報量は同等。

---

## 1.4 Option B を選んだ後にやることサマリ

→ [`02-option-b-rest-api-mass-invitation.md`](./02-option-b-rest-api-mass-invitation.md) を参照。

1. GHEC Org owner で PAT 発行 (scope: `admin:org`)
2. GHES から user list 抽出 (`ghe-user-csv`)
3. GHEC 既存 member list と差分計算 → 招待対象 CSV
4. dry run (5-10 名で動作確認)
5. 本番 mass invitation (rate limit 遵守)
6. tracker で pending invitations 監視
7. Azure subscription を GHEC Enterprise account に紐付け
