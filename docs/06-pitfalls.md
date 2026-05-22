# 06. 落とし穴と回避策 / Pitfalls


---

## 6.1 N 名の accept オペレーションが期日に間に合わない (全 Option 共通)

**問題**: invite メール送信後、各ユーザーが accept しないと Metered ライセンスカウント対象外。エンドユーザーは GHES 継続利用できるので動機が弱い。

**回避策**:
- **ブリッジライセンス (D+30 まで延長)** を活用
- 社内コミュニケーション (全社メール、Teams 通知) で「ブリッジ期限までに必ず accept してください」と周知
- accept しないユーザーは D+30 以降に GHES 利用継続できないため、自然と動機が高まる
- スクリプトログ + `GET /orgs/{org}/invitations` で毎日 pending 一覧を取得、未 accept ユーザーリストを Teams で配信

→ tracker スクリプト: [`../scripts/04-invitation-tracker.sh`](../scripts/04-invitation-tracker.sh)

---

## 6.2 REST API rate limit による送信遅延 (Option B 採用時)

**問題**: GitHub invitation API の rate limit (実測 ~50-100/hour) に達し、N=1,700 送信が予定より遅延。

**回避策**:
- 送信間隔を **30-60 秒に固定** (= 約 60-120/hour、`.env` の `INVITE_SLEEP_SECONDS`)
- HTTP 429 を検知したら **自動的に 60 秒 sleep → retry** (`INVITE_BACKOFF_SECONDS`)
- **複数日に分割** (Day 1: 600 / Day 2: 600 / Day 3: 500) で安全に
- `.env` の `INVITE_DAILY_LIMIT` を 600 程度に設定し、その日の上限到達で自動 exit
- 万一遅延しても **ブリッジライセンス D+30 まで** あるので 1 週間程度の遅延は許容範囲

> **注意**: GitHub から公式の数値は公開されていない。実環境では `INVITE_SLEEP_SECONDS=30` 始まりで様子を見て、HTTP 429 が頻発するなら 60 秒に上げる。

---

## 6.3 SAML session 24h expire で SCIM が止まる (Option A 採用時のみ)

> 詳しい SAML SSO の落とし穴総合は [`08-saml-sso-decision-and-setup.md`](./08-saml-sso-decision-and-setup.md) §8.9 を参照。

**問題**: Org-level SCIM の OAuth Authorizer (dedicated service account) の SAML session が expire すると provisioning が停止することがある。

**回避策**:
- service account の OAuth token は **SAML session とは別に有効** (実装上、24h expire は session であって token ではない)
- ただし長期 (90 日無活動) で token が revoke される可能性 → **月 1 回 service account で sign-in** しておく
- 万一 SCIM が 401 を返したら Entra portal の **Provisioning logs** で原因確認、re-authorize
- **Option B 採用時は本問題は無関係** (= SAML SSO 自体を設定しないため)

---

## 6.4 GHES → GHEC の email 突合がうまくいかない (全 Option 共通)

**問題**: GHES の user profile に email が登録されていない、または GHEC 上の既存 dotcom user の primary email と異なる → 差分計算で誤って「招待対象」と判定し、二重 invite してしまう。

**回避策**:
- GHES 抽出時に `ghe-user-csv` で `email` 列が空のユーザーをリストアップし、GHES site admin に **profile 上の email 補完を依頼**
- GHEC 既存 member の email は **public profile email** しか取れないため、`gh api /orgs/{org}/members` の結果は不完全な可能性あり
- GHEC 側で既に member だが email 突合できないユーザーを抽出するには、SAML 経由 sync 済みなら `external_identity.saml_identity.name_id` を併用 (Option A 採用時)
- Option B 採用時は **二重 invite が来ても害は少ない** (受け取り手が「既に member」を確認して accept しないだけ)。422 はスクリプトで skip 扱い

---

## 6.5 既存お客様 Entra (M365 E5 等) との関係 (説明責任)

**問題**: お客様は M365 E5 を契約しているのに、それを今回流用しない判断 → 「なぜ E5 持ってるのに使わないの?」という社内説明が必要。

**回避策 (説明資料の骨子)**:
- 「将来 EMU 化時に E5 (P2 含む) を **B2B Guest** として代表テナント (= 運用パートナーテナント or 別途新規テナント) に招待する Pattern で活用予定。今回 Metered 切替の短期では Member 直接登録の方が clean」
- 運用パートナーテナントは将来 EMU 用 Entra に転用可能 (お客様テナントは触らない)
- 「Microsoft 契約上、運用パートナーが MCA テナントを保有することで、お客様の既存 Microsoft 契約資産に影響を与えない clean な構造」

---

## 6.6 将来 EMU 化検討時のテナント二重立て上げ問題

**問題**: 今回パートナーテナントに登録した N 名 (Option A 採用時) / GHEC に invite で join した N 名 (Option B 採用時) を、将来 EMU 化時にどうするか。

**回避策の選択肢**:
- **オプション α**: パートナーテナント (ユーザー管理用) をそのまま EMU 用 Entra に昇格 (Enterprise-level SAML/SCIM + P1 購入)
- **オプション β**: お客様 Entra (E5) を EMU 用に使い、パートナーテナントは破棄。N 名は B2B Guest としてお客様 Entra からパートナーテナントに招待
- **オプション γ**: 完全に新規テナントを立てて EMU 用にする (最もクリーンだが工数大)

→ **EMU 化フェーズ開始時に再検討**。今回 (Metered 切替) フェーズでは確定不要。

---

## 6.7 Org-level SCIM の OAuth Authorizer license 消費 (Option A 採用時のみ)

**問題**: dedicated service account を作成すると **GHEC 1 seat 消費** (永続的)。

**回避策**:
- license 消費は受容 (本シナリオでは 1 Org のみなので 1 seat)
- 退職リスクのため必ず **dedicated service account** (人間 owner は避ける)
- service account の credential (UPN + password) は Azure Key Vault / 1Password で厳重管理
- **Option B 採用時は本問題は回避可能** (PAT は通常の Org owner が発行、追加 seat 不要、ただし service account 化推奨)

---

## 6.8 P1 ライセンスを買わずに動的グループが使えない (Option A 採用時のみ)

**問題**: N 名の Entra Enterprise App assignment を **動的グループ** で自動化できない (P1 機能)。

**回避策**:
- Graph API スクリプトで **手動 assignment を batch 実行** (`New-MgServicePrincipalAppRoleAssignment`)
- 新規入社 / 退職時は運用パートナー IT が **月 1 回 batch 実行** (リアルタイム同期は将来 EMU 化時)
- **Option B 採用時は本問題は無関係** (= Entra Enterprise App 自体を使わない)

---

## 6.9 PAT の管理リスク (Option B 採用時)

**問題**: PAT を発行者 (= 個人 Org owner) アカウントで発行すると、その人の退職・異動時に PAT が無効化されるリスク。

**回避策**:
- **dedicated service account を作成** (例: `example-org-bot`) → 1 seat 消費 (Option A の OAuth Authorizer と同等のコスト)
- PAT は使い切りで、**有効期限 30 日設定、終わったら revoke**
- PAT は Azure Key Vault / 1Password で厳重管理、CI/CD には埋め込まない
- 監査ログ: `GET /orgs/{org}/audit-log` で `org.invite_member` イベントを確認

---

## 6.10 PAT の SSO 認可 (= Enterprise-level SAML SSO 有効時に発生)

**問題**: 将来 EMU 化前段階で Enterprise-level SAML SSO が ON になっている場合、PAT は **明示的な SSO 認可** が必要 → 認可しないと API call が 403。

**回避策**:
- 本シナリオでは Enterprise-level SAML を **設定しない** ため本問題は発生しない
- 万一発生したら PAT 設定画面で **Authorize** ボタンクリック (= SAML 経由で再認証)

---

## 6.11 同じ email を持つ既存 dotcom user の username 不一致 (全 Option 共通)

**問題**: ユーザー A の GHES username が `taro-ghes`、既存 dotcom username が `taro-personal`、email は両方とも `taro@example.com`。invite を accept すると **`taro-personal` のまま Org join** され、GHES username との対応関係が失われる。

**影響**:
- 監査ログや権限管理で「同一人物の GHES と GHEC のアカウントが別 username」になる
- 移行後に user mapping ファイルが必要 (= GHES `taro-ghes` ↔ GHEC `taro-personal` の対応表)

**回避策**:
- 移行プロジェクトの一環で **user mapping CSV** を作成・維持
- 重要メンバーには事前に「invite を accept する際に既存 dotcom user を使うか、新規 user を作るか」のガイダンスを配布
- Option A (SCIM) 採用時は SAML federated identity 経由で SCIM が自動 mapping するが、Org-level SCIM では `external_identity.saml_identity.name_id` ベースの単純な対応のみ

---

## 6.12 Connect 経由のライセンス sync 遅延 (Option B 採用後の課金確認時)

**問題**: GHEC に invite で N 名 join 後、Azure Metered 側に反映されるまで **最大 24h のラグ** がある。

**回避策**:
- 紐付け翌日に Metered 課金が始まらなくても、48h 待ってから問い合わせ
- `gh api /enterprises/{slug}/settings/billing/usage` で member 数を確認 (これは即時反映)
- Azure Cost Management 側の遅延も考慮 (= 数時間〜1 日遅れる)

---
