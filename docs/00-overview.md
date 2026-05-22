# 00. 全体像 / Overview

---

## 0.1 30 秒サマリ

### 何をやる / やらないか

| 観点 | 今回やる | 今回やらない (将来検討) |
|---|---|---|
| GitHub の課金切替 | ✅ Azure Metered に切替 (D-Day まで) | — |
| GitHub の認証 | GHES のまま (オンプレ認証維持) | GHEC への SSO 集約 (将来 EMU 化時) |
| クラウド側ユーザー登録 | ✅ Non-EMU GHEC Org に N 名追加 (本サンプル 1,700 名) | EMU 化 / Data Residency 移行 |
| Entra ID テナント | **1〜2 つ新規作成** (Option B: 1 つ / Option A: 2 つ) | 既存お客様 Entra テナントは流用しない |
| Entra ID ライセンス | **P1 は購入しない** (= 動的グループ・SCIM scoping 使わない) | EMU 化時に P1 + 動的グループ + CTS |
| SAML SSO | **設定しない** (Option B 採用時) / **Org-level のみ** (Option A 採用時) | EMU 化時に Enterprise-level SAML |
| Guest 招待 (B2B) | **使わない** (Member として直接登録) | EMU + B2B Guest 集約 (Pattern B) |

### 推奨手段

| 手段 | 推奨度 | SAML SSO 必須? | OAuth Authorizer seat? | N=1,700 名所要時間 |
|---|---|---|---|---|
| Option A: SCIM (Entra) | △ | ✅ 必須 | ✅ 消費 | 数時間 (自動) |
| **Option B: REST API invitation** | ⭐ **推奨** | ❌ 不要 | ❌ 不要 | 1〜2 日 |
| Option C: Web UI bulk invite | △ | ❌ 不要 | ❌ 不要 | 数日 |

**Option B を推奨する根拠**: one-shot N 名登録 + 将来 EMU 化で再構築前提なら、SCIM の自動化メリットは活かしにくい。むしろ SAML SSO 設定の作業時間と OAuth Authorizer の運用負荷を回避できる Option B が短期的に最適。

詳細比較は [`01-three-options-comparison.md`](./01-three-options-comparison.md) を参照。

### 最低限の 7 アクション (Option B 採用時)

1. **課金用 Entra テナント整備** (運用パートナー作業)
2. **MCA への切替申込** (お客様 + 運用パートナー + Microsoft account team)
3. **GHES からユーザーリスト抽出** (差分 N 名)
4. **GHEC Org owner で PAT 発行** (scope: `admin:org`)
5. **REST API で mass invitation** (スクリプト batch、rate limit 考慮)
6. **Azure Subscription を GHEC Enterprise account に紐付け**
7. **(任意) ブリッジライセンス申請** (期限延長が必要な場合)

→ Option A (SCIM) を採用する場合の追加手順は [`03-option-a-scim.md`](./03-option-a-scim.md) を参照。

---

## 0.2 前提条件

### 案件の前提 (本サンプル想定値)

| 項目 | 値 (本サンプル) |
|---|---|
| 現行 GitHub | GHES、約 N=2,000 名利用 |
| 現行課金 | オンプレライセンス (per-user) |
| 切替後 | **GHEC standard (Non-EMU)** + **Azure Metered (従量課金)** |
| 既存 cloud user 数 | 約 300 名 (差分 1,700 名を新規追加) |
| 期限 | **D-Day** (契約更新タイミング)、ブリッジで D+30 まで延長可 |
| GitHub ↔ cloud | **GHES + GHEC 併用** (GitHub Connect 経由でライセンス sync) |
| Identity | GHES 側 SAML/LDAP は変更なし、GHEC 側はユーザーアカウントだけ作る |

### アクター・テナント整理

| Actor | Tenant | 役割 |
|---|---|---|
| **お客様 (Customer)** = エンドユーザー所属 | 既存 M365 テナント (E5 等) | GHES の利用者。本案件で新規 Entra テナントは作らない |
| **運用パートナー (Operating Partner)** | パートナー自社 M365 テナント | **MCA agreement の主体**。お客様の Azure / GitHub 運用を代行。**本案件で 1〜2 つの新 Entra テナントを作成** |
| **GitHub (Microsoft)** | github.com の Enterprise account | GHEC Enterprise account を保有。Connect で GHES と接続 |
| **Microsoft (account team)** | — | Metered 切替の手順支援、ブリッジライセンス手配 |

> **運用パートナーの位置付け**: パートナーは「Microsoft CSP リセラー」ではなく、**お客様グループ内の運用代行子会社 / 提携 SIer** を想定。MCA テナントを保有して GitHub 用 Azure subscription をホストする。CSP リセラーモデルで提供する場合の細部はパートナーと別途確認すること。

### 2 つの Entra テナント (Option A 採用時のみ必要)

| 観点 | ① 課金用テナント | ② ユーザー管理用テナント |
|---|---|---|
| 目的 | MCA agreement + Azure subscription owner | GHEC ユーザー provisioning (SCIM 時のみ) |
| 所有者 | 運用パートナー | 運用パートナー |
| 必要性 | **必須** (全 Option 共通) | **Option A 採用時のみ必要** |
| ユーザー登録 | 課金管理者のみ (1-2 名) | N 名の GHEC ユーザー (Option A 時) |
| ライセンス | Azure subscription の owner role のみ | **Entra Free** (= license なし) |

**Option B (REST API) を採用すれば ② は不要**、テナント数は半分に減らせる。

### お客様既存 Entra (M365 E5 等) を流用しない理由

- **ライセンス条項**: 既存 M365 E5 同梱の Entra ID P2 を「運用パートナー MCA agreement 配下の運用」で使うには、Microsoft のマルチテナント / 関係会社利用条項の整合が必要 → 通常の契約形態では成立しにくい。
- **B2B Guest 招待は別パターン**: 既存 Entra を流用するなら「お客様 Entra の Member → パートナーテナントに B2B Guest として招待」する Pattern が必要だが、CTS + P1 前提で今回スコープ外。
- **二重請求懸念**: 既存 Entra ライセンス + GitHub Metered の両方を運用パートナー経由で請求すると、グループ内費用按分が複雑化。
- **clean な分離**: 運用パートナーが独自に Entra Free テナントを立てることで、お客様の既存 Microsoft 契約資産を触らずに済む。

### P1 ライセンスを今回購入しない理由

- 既存お客様 E5 を流用すると **ライセンス二重請求 + 契約条項上の問題**。
- 新規 Entra に P1 だけ追加購入する案も、N 名規模だと月額負担が大きく金額的に non-acceptable のケースが多い。
- → **P1 なし** (= Entra Free) の制約下で運用設計を行う。

**P1 なしの制約**:
- ❌ **動的グループ** (Dynamic Groups) → グループ membership 変更による自動 provisioning 不可
- ❌ **SCIM の scoping filter** → 全 Entra user が SCIM 対象に
- ❌ **Conditional Access** → MFA 等は GHES 側で担保
- ✅ **手動でユーザー登録**: Graph API / CSV import で一括登録 (Option A 時)
- ✅ Option B 採用時は **Entra への user 登録自体が不要**

---

## 0.3 SAML 基礎 (GitHub 特有の動作に集中)

### 用語整理 (1 分で理解)

| 用語 | 意味 |
|---|---|
| **SAML** | Security Assertion Markup Language。SSO の業界標準プロトコル |
| **SP (Service Provider)** | サービス側 (= GitHub) |
| **IdP (Identity Provider)** | 認証側 (= Entra ID / Okta 等) |
| **SAML Assertion** | IdP が SP に渡す「この人は xx です」という XML 署名済データ |
| **SP-initiated SSO** | ユーザーが SP から sign-in 開始 → IdP にリダイレクト |
| **IdP-initiated SSO** | ユーザーが IdP (My Apps 等) から sign-in 開始 → SP に飛ぶ |
| **SAML session** | SAML 認証成功後、SP が保持するセッション (GitHub は 24 時間 expire) |
| **JIT provisioning** | SAML 認証時に SP 側ユーザーアカウントを自動作成 |

### GitHub における SAML SSO の 2 階層

| 階層 | 対象 | IdP の数 |
|---|---|---|
| **Enterprise level** SAML SSO | Enterprise account 配下の全 Org に強制 | 1 IdP (Enterprise 全体で共通) |
| **Org level** SAML SSO | 1 Org のみ (legacy) | Org 毎に IdP 設定可能 |

> **★ 重要な制約**: Enterprise-level SAML を ON にすると、配下の全 Org の独立 SAML/SCIM 設定が無効化される ([公式 docs](https://docs.github.com/en/enterprise-cloud@latest/organizations/managing-saml-single-sign-on-for-your-organization/about-scim-for-organizations) "If your enterprise uses SAML single sign-on at the enterprise account level, organization-level SCIM is disabled")。Enterprise level と Org level は **排他的**。

### 本シナリオで SAML SSO を「今回設定しない」理由

1. エンドユーザーは **GHES (オンプレ) を使い続ける** → GHEC 側にユーザー登録だけして、認証は GHES 側のまま
2. GHEC 側にユーザーアカウントだけ存在すれば **Metered のライセンスカウントは成立**
3. SAML SSO 設定には Entra Enterprise App + 証明書 + IdP metadata + SCIM の調整が必要で、D-Day 期限内では作業時間が足りない
4. 将来 EMU 化時には Enterprise-level SAML SSO を改めて設計する想定

### SCIM と SAML の関係 (重要)

SCIM (User provisioning) と SAML (Authentication) は **別機能** だが、GitHub では **SCIM API は SAML SSO 有効化が前提**:

- Org-level SCIM endpoint (`/scim/v2/Organizations/{org}/Users`) は Org に SAML SSO が設定されていない場合 **404 Not Found** を返す
- 公式: [GitHub Docs — About SCIM for organizations](https://docs.github.com/en/enterprise-cloud@latest/organizations/managing-saml-single-sign-on-for-your-organization/about-scim-for-organizations)

→ **Option A (SCIM) を採用するなら最低限 SAML SSO を ON にする必要がある**。本シナリオの Option A 採用時:
- **Org-level SAML SSO** を有効化 (Enterprise-level は今回設定しない)
- IdP は **ユーザー管理用 Entra テナント (テナント ②)**
- SAML Assertion は **provisioning のためだけ** に使い、エンドユーザーはこの IdP では sign-in しない

> **★ 認識のポイント**: 「SAML SSO ON」=「全員が必ず SAML で sign-in 必須」ではない。`Require SAML SSO authentication` を **OFF** にすれば、SAML SSO の設定はあっても **強制はされない**。SCIM provisioning の前提として SAML 設定だけはしておく形。

### SAML session 24 時間 expire の注意 (Option A 採用時のみ)

GitHub の SAML session は 24 時間で expire。Org-level SCIM の OAuth Authorizer (= active な SAML session を持つ org owner) は 24h ごとに re-authorize 必要 (実際には token は有効期限長いが re-authorize イベントが発生しうる)。

→ **Option B (REST API mass invitation) を採用すれば本制約は無関係** (= SAML SSO 自体を設定しないため)。

---

## 0.4 次のステップ

- **3 オプションを比較**: [`01-three-options-comparison.md`](./01-three-options-comparison.md)
- **推奨パス (Option B) を実行**: [`02-option-b-rest-api-mass-invitation.md`](./02-option-b-rest-api-mass-invitation.md)
- **SCIM (Option A) を採る場合**: [`03-option-a-scim.md`](./03-option-a-scim.md)
- **手動 UI (Option C) を採る場合**: [`04-option-c-web-ui.md`](./04-option-c-web-ui.md)
- **Azure subscription 紐付け**: [`05-azure-subscription-linking.md`](./05-azure-subscription-linking.md)
- **落とし穴を事前確認**: [`06-pitfalls.md`](./06-pitfalls.md)
- **SAML SSO の採用判断 / 設定詳細**: [`08-saml-sso-decision-and-setup.md`](./08-saml-sso-decision-and-setup.md) ← §0.3 で触れた SAML SSO の判断フローチャート / Org-level / Enterprise-level / Entra-Okta 別手順 / 落とし穴をまとめた専用 doc
