# 08. SAML SSO 採用判断と設定方法 / SAML SSO Decision & Setup

> GHEC で SAML SSO を「**設定するかしないか**」「**設定するならどのレベル (Org / Enterprise) で、どこまで強制するか**」を判断するための実用ガイド。Non-EMU Metered 切替フェーズ (= 本リポのメインシナリオ) を起点に、将来 EMU 化までを見通せる粒度で整理。

---

## 8.1 まず判断: SAML SSO を設定すべきか?

### 8.1.1 30 秒判断フローチャート

```
[Q1] エンドユーザーは GHEC で直接 sign-in する?
        │
   ┌────┴────┐
   │ No      │ Yes
   ▼         ▼
[Q2]      [SAML SSO 必須] → 8.5 or 8.6 へ
ユーザー
登録を
SCIM で
やる?
   │
┌──┴──┐
│ No  │ Yes
▼     ▼
SAML  Org-level SAML SSO 設定必須
SSO   (`Require SAML SSO` は OFF にする) → 8.5 へ
不要
(= 本リポ
推奨パス)
```

### 8.1.2 「SAML SSO を有効化する」の 3 段階の意味

GitHub の SAML SSO は **3 つの段階** に分けて理解するのが正確です。

| 段階 | 設定 | 効果 |
|---|---|---|
| **(A) 設定なし** | SAML を ON にしていない | SCIM API も 404、エンドユーザーは GitHub login or 既存 dotcom user で自由 sign-in |
| **(B) SAML 設定済 + Require=OFF** | SAML metadata 登録済、`Require SAML SSO authentication for all members` は **OFF** | SCIM API が 200 で動く ✅。エンドユーザーは「SAML 経由」と「既存方法」両方で sign-in 可能 (= 強制しない) |
| **(C) SAML 設定済 + Require=ON** | `Require SAML SSO authentication for all members` を **ON** | すべての member は **SAML 経由でしか sign-in できない**。PAT / SSH key も SSO 認可必須 |

> **重要**: 本シナリオ (Non-EMU Metered + Option A SCIM) で必要なのは **(B) の状態のみ**。エンドユーザーは GHES (オンプレ) で sign-in を続けるため、Require=ON にする必要は無い。

### 8.1.3 本シナリオ別 推奨設定

| 採用パス | SAML SSO の必要度 | 理由 |
|---|---|---|
| **Option B (REST API mass invitation)** ⭐ 推奨 | (A) **不要** | invitation API は PAT (`admin:org`) のみで動作。SAML SSO の前提なし |
| **Option A (Entra SCIM)** | (B) **Org-level で必須** | Org-level SCIM API は **Org-level SAML SSO 設定済が前提** (未設定なら 404)。ただし `Require=OFF` で OK |
| **Option C (Web UI bulk invite)** | (A) **不要** | 手動 UI 操作のみ。SAML SSO の前提なし |
| **将来 EMU 化** | (C) **Enterprise-level + Require=ON 必須** | EMU は SAML/SCIM 強制が前提。Standard 側 user は移行されない |

### 8.1.4 SAML SSO が「**必須になる**」条件

以下のいずれかに該当すれば SAML SSO 設定が **不可避**:

- ✅ SCIM provisioning を使ってユーザーを自動同期したい (SCIM API は Org-level SAML SSO が前提のため)
- ✅ EMU (Enterprise Managed Users) に移行する
- ✅ エンドユーザーが GHEC で直接コード作業を行う + 監査要件で SSO 経由ログインを強制する必要がある
- ✅ Conditional Access (Entra) でログイン時の IP / device チェックを GHEC に伝播させたい

### 8.1.5 SAML SSO が「**あった方がいい**」条件

以下のいずれかに該当する場合は採用検討:

- 🟡 N=数百〜数千のユーザーで、退職時の deactivate を IdP マスタで一元管理したい
- 🟡 PAT / OAuth token の SAML SSO 認可で「**organization 単位の API access 統制**」を効かせたい
- 🟡 ユーザーが「個人 dotcom account を会社ワークでも使い続ける」運用を制限したい

### 8.1.6 SAML SSO が「**今は不要**」な条件 (= 本リポ推奨)

- ❌ GHES (オンプレ) が継続稼働しており、エンドユーザーは GHES でしか作業しない
- ❌ クラウド側 (GHEC) は **ライセンスカウント目的のアカウント存在** だけが目的
- ❌ N 名 one-shot 登録で、ライフサイクル自動化は要らない
- ❌ 将来 EMU 化時に全体再構築する予定で、過渡期の投資は最小にしたい

→ **Option B (REST API mass invitation) で SAML SSO 完全スキップが最適**。

---

## 8.2 SAML SSO の 2 階層と排他性

### 8.2.1 Org-level vs Enterprise-level

GHEC の SAML SSO は **2 つの階層** で設定できます。

| 階層 | 対象 | IdP の数 | 主な用途 |
|---|---|---|---|
| **Enterprise level** SAML SSO | Enterprise account 配下の **全 Org に強制** | 1 IdP (Enterprise 全体で共通) | EMU 必須、Standard でも採用可 |
| **Org level** SAML SSO | 1 Org のみ | Org 毎に IdP 設定可能 | Non-EMU Standard で多用、Org 単位の IdP 分離 |

### 8.2.2 排他性のルール

> **★ 重要な制約**: Enterprise-level SAML を **ON にすると、配下の全 Org の独立 SAML/SCIM 設定が無効化される**。

GitHub の公開ドキュメントで明示されている挙動:

| 状態 | Org-level SCIM API の挙動 |
|---|---|
| Enterprise-level SAML SSO **ON** | Org-level SCIM endpoint は **403 Forbidden** ("SCIM is not enabled for this organization: SAML SSO is configured on the enterprise account.") |
| Org-level SAML SSO 未設定 | Org-level SCIM endpoint は **404 Not Found** |
| Org-level SAML SSO 設定済み + Enterprise-level OFF | Org-level SCIM endpoint が **200 OK** で動作 |

→ 以下が読み取れる:
- **Org-level SCIM は Org-level SAML SSO 設定済が前提**
- **Enterprise-level SAML が ON の場合、Org-level SCIM は 403** (排他)
- Enterprise-level SCIM を使う場合は別 endpoint (`/scim/v2/enterprises/{ent}/Users`)

公式: [GitHub Docs — About SCIM for organizations](https://docs.github.com/en/enterprise-cloud@latest/organizations/managing-saml-single-sign-on-for-your-organization/about-scim-for-organizations) — "If your enterprise uses SAML single sign-on at the enterprise account level, organization-level SCIM is disabled" を参照。

### 8.2.3 「どっちで設定するか」の判断

| シナリオ | 推奨階層 |
|---|---|
| Non-EMU + 1 Org のみ + SCIM 採用 (= 本リポ Option A) | **Org-level** |
| Non-EMU + 複数 Org に **異なる IdP** を割り当てたい | Org-level (Org 毎) |
| Non-EMU + 全 Org を **1 IdP に集約**したい | Enterprise-level Standard SSO |
| EMU 化 | Enterprise-level (必須) |

> **★ 注意**: Enterprise-level SAML SSO (Standard) を Non-EMU で有効化するには、GitHub Account Manager 経由で feature flag `enterprise_idp_provisioning` の有効化を依頼する必要がある場合があります (案件により異なる)。

---

## 8.3 SAML vs OIDC

### 8.3.1 GHEC 全体での違い

| 項目 | SAML | OIDC |
|---|---|---|
| **EMU 必須かどうか** | No (Standard SSO でも利用可) | **Yes** (EMU 限定機能) |
| **対応 IdP** | 任意 (Entra / Okta / Auth0 / OneLogin / PingFederate / etc.) | **Entra ID 限定** |
| **1 IdP tenant に複数 GHEC enterprise** | 可 | **不可** (1 Entra tenant = 1 GHEC enterprise) |
| **IdP-initiated SSO** | 可 | **不可** (SP-initiated only) |
| **Conditional Access (CAP / CAE)** | login 時のみ評価 | **継続評価** (Continuous Access Evaluation 対応) |
| **Custom claims / attributes** | 限定的に可 | **不可** |
| **Initial setup の IdP 側権限** | Application Administrator | **Global Administrator** (Entra の `emu-azure-admin-consent` の reusable で warning 明記) |
| **Setup の click 数** | 多 (metadata 交換) | 少 ("one-click setup") |
| **SCIM provisioning** | optional (推奨) | **必須** (OIDC では JIT provisioning 不可) |

### 8.3.2 「ふつうは SAML」

以下のいずれかなら SAML 必須:
- ✅ Entra 以外の IdP を使う (Okta / Ping / OneLogin / Auth0 / ...)
- ✅ 1 つの Entra tenant で複数 GHEC enterprise を管理したい
- ✅ EMU を使わない (Non-EMU Standard 構成)
- ✅ 複数 IdP の併用 (Entra と Okta 等)

→ **本リポのシナリオ (Non-EMU + Option A SCIM) では必然的に SAML**。OIDC は EMU 化時に再度検討。

### 8.3.3 OIDC を選ぶ条件

以下を **すべて** 満たす場合のみ OIDC を検討:
- ✅ EMU 化済 (または同時に EMU 化する)
- ✅ IdP が Entra ID のみで、将来も Entra に集約
- ✅ 1 GHEC enterprise = 1 Entra tenant の構造で十分
- ✅ **CAE (Continuous Access Evaluation)** を効かせて Conditional Access policy を strict に適用したい

---

## 8.4 IdP 別 セットアップガイド

### 8.4.1 Entra ID (Azure AD)

| 環境 | Marketplace gallery app |
|---|---|
| **Non-EMU GHEC standard, Org-level SAML/SCIM** | `GitHub Enterprise Cloud - Organization` |
| EMU GHEC standard, Enterprise-level SAML | `GitHub Enterprise Managed User` |
| EMU GHEC-DR (`<SUB>.ghe.com`) | `GitHub Enterprise Managed User` (Microsoft Learn の GHEC-DR 用 tutorial 別に存在) |

公式手順:
- Org-level SAML: [MS Learn — Entra SSO integration with GitHub Org](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-tutorial)
- Org-level SCIM: [MS Learn — GitHub provisioning tutorial](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-provisioning-tutorial)
- EMU SAML: [MS Learn — Tutorial: Microsoft Entra SSO integration with GitHub Enterprise Managed User](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-enterprise-managed-user-tutorial)
- EMU OIDC: [GitHub Docs — Configuring OIDC for EMU](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/configuring-authentication-for-enterprise-managed-users/configuring-oidc-for-enterprise-managed-users)

**Provisioning interval (default)**: ~ 40 分。

### 8.4.2 Okta

| 環境 | Okta Integration Network app |
|---|---|
| **Non-EMU GHEC standard, Org-level SAML/SCIM** | `GitHub` (Org-level SAML) |
| EMU GHEC standard, Enterprise-level | [`GitHub Enterprise Managed User`](https://www.okta.com/integrations/github-enterprise-managed-user) |
| EMU GHEC-DR (`<SUB>.ghe.com`) | **専用 app**: [`GitHub Enterprise Managed User - ghe.com`](https://www.okta.com/integrations/github-enterprise-managed-user-ghe-com/) |
| GHES (オンプレ) | ジェネリック SAML 2.0 app (専用 connector なし) |

> **重要**: EMU GHEC-DR では **必ず "-ghe-com" 版** を使う (ACS URL の差異)。GHEC standard 用 app を `<SUB>.ghe.com` にポインティングしても動かない。

**Provisioning interval**: **リアルタイム** (event-driven、Entra より速い)。
**OIDC 非サポート**: Okta + GHEC で OIDC は不可。SAML 一択。

### 8.4.3 PingFederate / OneLogin / Auth0

- ✅ **SAML 2.0** で動作 (gallery app は IdP により有無あり)
- ✅ **SCIM 2.0** で動作 (PingOne / OneLogin / Auth0 とも対応)
- ❌ **OIDC for EMU** は **非サポート** (Entra 限定)

公式 docs: [GitHub Docs — About SAML for enterprise IAM](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/using-saml-for-enterprise-iam/about-saml-for-enterprise-iam) — 対応 IdP リストを確認。

### 8.4.4 ADFS (Active Directory Federation Services) は推奨しない

| 観点 | ADFS |
|---|---|
| 動作するか | ✅ SAML 2.0 として動作する |
| 推奨度 | ❌ **新規採用は非推奨** |
| 理由 | SHA-1 デフォルト (要 SHA-256 切替)、Conditional Access 等のモダン機能なし、Microsoft 側で Entra への移行を推奨 |
| 代替 | **Entra ID に移行** + Cross-tenant Sync 等で legacy AD と federate |

---

## 8.5 Org-level SAML SSO セットアップ手順 (Non-EMU、Option A 採用時)

> 本リポでは **Option A (SCIM) を採用する場合のみ** この手順が必要。Option B/C 採用時は **このセクションをスキップ**。

### 8.5.1 必要なもの

- [ ] GHEC Org owner 権限 (お客様 IT)
- [ ] **ユーザー管理用 Entra テナント (テナント ②)** が作成済 (詳細 [`03-option-a-scim.md`](./03-option-a-scim.md) §3.3)
- [ ] テナント ② で **Application Administrator** 以上の Entra 権限を持つ管理者 (運用パートナー IT)
- [ ] 連絡用メールアドレス (緊急時の SAML 設定 lockout 対策)
- [ ] **Recovery codes 保管場所** (Azure Key Vault / 1Password 等)

### 8.5.2 共通ステップ (Entra ID 編)

#### Step 1: Entra Enterprise App を作成

1. Entra admin center (テナント ②) → **Enterprise applications** → **New application**
2. Gallery で "**GitHub Enterprise Cloud - Organization**" を検索 → **Create**
3. App 名は任意 (例: `GHEC SSO - example-org`)

#### Step 2: SAML 設定

1. 作成した app → **Single sign-on** → **SAML**
2. **Basic SAML Configuration** で以下を入力:
   - **Identifier (Entity ID)**: `https://github.com/orgs/example-org`
   - **Reply URL (ACS URL)**: `https://github.com/orgs/example-org/saml/consume`
   - **Sign on URL**: `https://github.com/orgs/example-org/sso`
3. **SAML Certificates** → **Federation Metadata XML** を **Download** または **App Federation Metadata URL** をコピー
4. **Set up GitHub** セクションから以下 3 値を控える:
   - **Sign on URL** (= IdP login URL)
   - **Microsoft Entra Identifier** (= Issuer)
   - **Certificate (Base64)** (= Signing certificate)

#### Step 3: GHEC Org で SAML を有効化

1. GHEC Org owner として https://github.com/organizations/example-org/settings/security にアクセス
2. **SAML single sign-on** セクション → **Enable SAML authentication**
3. Step 2 で控えた 3 値を貼り付け:
   - **Sign on URL**
   - **Issuer**
   - **Public certificate**
4. **Signature method** = `RSA-SHA256`、**Digest method** = `SHA256` (デフォルトで OK)
5. **`Require SAML SSO authentication for all members of the <Org> organization` を OFF のまま** (← 本シナリオの key point)
6. **Test SAML configuration** で疎通確認 (= Entra にリダイレクト → sign-in できれば OK)
7. **Save**

> **★ Recovery codes 必須**: SAML 設定保存時に Recovery codes が表示される。**必ず安全な場所に保管** (Azure Key Vault / 1Password / 印刷して金庫)。これを失うと SAML 設定ミス時に lockout して **GitHub Support に問い合わせるしかなくなる**。

### 8.5.3 `Require SAML SSO authentication for all members` の判断

| 設定 | 効果 | 本シナリオでの推奨 |
|---|---|---|
| **OFF** | SAML SSO 設定はあるが、エンドユーザーは「SAML 経由」と「既存方法」両方で sign-in 可。SCIM API は 200 で動く | ⭐ **推奨** (= ユーザー体験変えない) |
| **ON** | すべての member は SAML 経由でしか sign-in できない。PAT / SSH key も SSO 認可必須 | エンドユーザーが GHEC で作業を始めた段階で再検討 |

> **★ 本リポ推奨**: **OFF 固定**。エンドユーザーは GHES で sign-in を続けるため、SAML 経由ログインを強制する理由がない。Require=ON にすると PAT/SSH の SSO 認可で予期せぬトラブル (8.9.3 参照) が出るため、過渡期は避ける。

### 8.5.4 SCIM との併設 (前提条件)

SAML SSO が ON になった後、同じ Entra Enterprise App で SCIM provisioning を有効化:

1. App → **Provisioning** → **Get started** → **Automatic mode**
2. **Tenant URL**: `https://api.github.com/scim/v2/Organizations/example-org`
3. **Secret Token**: GHEC 側 **dedicated org owner account** を Entra から OAuth 認可 (consent flow)
   - dedicated account = **GHEC 1 seat 消費**、Azure Key Vault に credential 厳重管理
4. **Attribute Mappings** 確認 (必須: `emails[type eq "work"].value = mail`, `userName = userPrincipalName`)
5. **Scoping filter**: なし (P1 ないので全 user 対象)
6. **Users and groups** → N 名を手動 assignment (動的グループ使えないため)
7. **Start provisioning**

→ 詳細は [`03-option-a-scim.md`](./03-option-a-scim.md) §3.5.2 を参照。

### 8.5.5 既存 dotcom user の取り扱い (linked identity)

SAML SSO が ON になると、各 member は **GHEC 上の dotcom user** と **IdP 上の Entra user** を **link** する必要があります。

- 既存 dotcom user (例: `taro123`) が初めて SAML 経由で sign-in すると、GitHub が「**Linked identity を作成しますか?**」と聞く
- 「Yes」とすると、**Entra UPN ↔ dotcom username** の対応が記録される
- 以降、その user の SAML assertion `NameID` を変えると linked identity が外れ、別人扱いになる (= 重要な落とし穴)

詳細は §8.9.3 を参照。

---

## 8.6 Enterprise-level SAML SSO セットアップ (将来 EMU 化時の予習)

> **本リポでは詳細手順は扱わない** (= EMU 化フェーズの作業)。ここでは概要だけ示します。

### 8.6.1 必要なもの

- [ ] **EMU 有効化された Enterprise account** (= Microsoft 経由で provision)
- [ ] **Entra ID Premium P1 ライセンス** (Conditional Access / 動的グループを使う場合)
- [ ] Setup user `<short_code>_admin` (= EMU bootstrap user) の credential
- [ ] Recovery codes 保管場所

### 8.6.2 手順の流れ

1. Setup user で EMU enterprise に sign-in (この時点では SSO bypass)
2. Enterprise admin → **Authentication security** → **SAML single sign-on** → **Require SAML SSO** を ON
3. IdP (Entra Enterprise App: `GitHub Enterprise Managed User`) と metadata 交換
4. **Test SAML configuration** で疎通確認
5. **Recovery codes 保管** (必須)
6. Enterprise SCIM `https://api.github.com/scim/v2/enterprises/<ent>/Users` 経由で **EMU user を SCIM provision** (= user account を実体化)
7. SCIM provisioned user で sign-in 確認
8. setup user は **bootstrap 後は使わない** (SSO bypass で残るが、運用では touched しない)

詳細手順:
- [GitHub Docs — Configuring SAML SSO for your enterprise](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/using-saml-for-enterprise-iam/configuring-saml-single-sign-on-for-your-enterprise)
- [GitHub Docs — Configuring SAML SSO for EMU](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/configuring-authentication-for-enterprise-managed-users/configuring-saml-single-sign-on-for-enterprise-managed-users)

### 8.6.3 Non-EMU → EMU 移行の注意

- **既存 dotcom user は EMU enterprise に移行できない** (= identity が別世界)
- すべての user は **EMU user として新規作成** (SCIM で provision、`username_<shortcode>` 形式)
- 既存 repository / issue / PR は **GEI (GitHub Enterprise Importer)** で migration
- linked identity / contribution history は失われるケースがある (要事前確認)

→ EMU 化時は本リポと別の検討が必要。本リポは「**EMU 化までは Non-EMU で粘る**」シナリオ。

---

## 8.7 SAML attribute mapping reference

GHEC が IdP から受け取る SAML assertion で **必須 / 期待する attribute**:

| GitHub 期待 attribute | 説明 | Entra デフォルトマッピング | Okta デフォルトマッピング |
|---|---|---|---|
| **`NameID`** (= SAML subject) | user の primary identifier | `user.userprincipalname` | `user.email` または `user.login` |
| **`emails`** | invite 送信先 / profile 表示 | `user.mail` | `user.email` |
| **`name.familyName`** | 姓 | `user.surname` | `user.lastName` |
| **`name.givenName`** | 名 | `user.givenname` | `user.firstName` |
| **`external_id`** (SCIM 連動時) | SCIM `userName` と一致 | `user.objectid` | `user.userName` |

### NameID format の選択

| Format | 用途 | 推奨 |
|---|---|---|
| `urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress` | email address (`taro@example.com`) | ⭐ Non-EMU で一般的 |
| `urn:oasis:names:tc:SAML:2.0:nameid-format:persistent` | 不変の opaque ID | EMU で推奨 (email 変更で identity 切断しない) |
| `urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified` | IdP 任意 | 避ける (互換性問題) |

> **★ EMU username 命名規則** (将来 EMU 化時): GitHub login は `<userName>_<shortcode>` 形式 (例: SCIM `userName = john.smith` → GitHub login = `john-smith_octocorp`)。SCIM 設定で `userName` をそのまま push し、GitHub 側で `_<shortcode>` が自動付加される。

---

## 8.8 PAT / SSH key の SSO 認可 (Authorization)

### 8.8.1 いつ発生するか

**Enterprise-level SAML SSO** が ON、または Org-level SAML SSO で **`Require SAML SSO` = ON** の場合、PAT / SSH key は **明示的な SSO 認可** が必要。認可しないと API call / git push が **403 Forbidden**。

> **本リポ推奨設定 (`Require=OFF`) では本問題は発生しない**。エンドユーザーが GHEC で git push し始めた段階、または EMU 化検討時に再確認。

### 8.8.2 認可手順

1. https://github.com/settings/tokens (classic PAT) または https://github.com/settings/personal-access-tokens (fine-grained) にアクセス
2. 対象 PAT の右側 **"Configure SSO"** ボタンクリック
3. 対象 Org / Enterprise を選択 → **Authorize**
4. SAML IdP にリダイレクト → 再認証
5. PAT が SSO 認可済 = ✅ になれば OK

SSH key も同様の手順 ([Authorizing an SSH key for SAML SSO](https://docs.github.com/en/enterprise-cloud@latest/authentication/authenticating-with-saml-single-sign-on/authorizing-an-ssh-key-for-use-with-saml-single-sign-on))。

---

## 8.9 落とし穴

### 8.9.1 SAML session 24h expire

**問題**: GitHub の SAML session は **24 時間で expire**。Org-level SCIM の OAuth Authorizer (= active な SAML session を持つ org owner) は 24h ごとに re-authorize が発生しうる。

**回避策**:
- service account の OAuth token は **SAML session とは別に有効** (24h expire は session であって token ではない)
- ただし長期 (90 日無活動) で token が revoke される可能性 → **月 1 回 service account で sign-in** しておく
- SCIM が 401 を返したら IdP の Provisioning logs で原因確認、re-authorize

### 8.9.2 Certificate rotation

**問題**: SAML signing certificate は **有効期限あり** (Entra 默认 3 年)。期限切れで sign-in が全停止。

**回避策**:
- Entra: Certificates が **自動 rotate** される。GitHub 側に Federation Metadata URL を登録しておけば自動追従 (推奨)
- 手動 cert 登録の場合: 期限の 1-2 ヶ月前に **新 cert を GitHub 側に「Secondary」として追加** → IdP で primary 切替 → 旧 cert 削除
- カレンダーに **期限の 3 ヶ月前** リマインダ設定 (= 余裕を持って計画)

### 8.9.3 NameID 変更による identity 切断 (★ 致命的)

**問題**: ユーザー A の SAML assertion `NameID` が変わると (例: 結婚で email 変更、社内 UPN 規則変更)、GHEC は **別人として扱う**。古い linked identity は外れ、過去の contribution 履歴が現 user から見えなくなる。

**回避策**:
- `NameID` は **不変の値** にマッピング (Entra なら `user.objectid` の persistent format、または UPN を「変えない」運用ポリシー)
- `emails` claim と `NameID` を分離 (email 変更しても NameID は不変)
- 万一 NameID が変わってしまったら **`linked-identity:repair`** API で修正可能 (要 enterprise owner、Support 経由)
- IdP 側で UPN 変更時の運用フローを事前定義

### 8.9.4 既存 dotcom user の email mismatch

**問題**: ユーザー A の GHES username `taro-ghes`、既存 dotcom username `taro-personal`、email は両方とも `taro@example.com`。SAML 経由 sign-in 時に **既存 `taro-personal` が link される vs 別 user が作られる** で挙動が分かれる。

**回避策**:
- 初回 sign-in 時の **link 操作画面** で「既存 GitHub account を link する」を選んでもらうユーザー教育
- user mapping CSV を作成・維持 (GHES `taro-ghes` ↔ dotcom `taro-personal`)
- 重要メンバーには事前に「初回 sign-in 時に既存 dotcom user を link するか、新規にするか」のガイダンスを配布
- Option A 採用時の SCIM provisioning では SAML `external_identity.saml_identity.name_id` ベースで自動 link

### 8.9.5 IdP-initiated SSO で「default URL」設定漏れ

**問題**: ユーザーが Entra の My Apps から GitHub タイルをクリックしても、GitHub のホームに飛ばず 404 / sign-in 画面に戻る。

**回避策**:
- Entra Enterprise App の **Single sign-on** → **Basic SAML Configuration** → **Relay State** に `https://github.com/orgs/example-org` を設定
- ユーザーには **My Apps からのアクセス手順** を docs 化

### 8.9.6 Recovery codes 紛失 → 設定変更で lockout

**問題**: SAML 設定の certificate を誤って差し替えた直後に IdP 側で問題発生 → GitHub に sign-in できず、enterprise/org owner が **lockout**。Recovery codes がないと GitHub Support に問い合わせるしかない (= 営業日対応で復旧に数日かかる)。

**回避策**:
- Recovery codes は **必ず複数箇所に保管** (Azure Key Vault + 物理金庫 + Org owner 複数名で分散保管)
- SAML 設定変更は **本番反映前に test 環境** で動作確認
- Test SAML configuration が成功してから Save する

### 8.9.7 ADFS の SHA-1 default

**問題**: ADFS は default で **SHA-1** signing。GitHub 側は SHA-256 推奨で SHA-1 を deprecated 扱い。

**回避策**:
- ADFS Console → Relying Party Trusts → 該当 RP → **Properties** → **Advanced** → **Secure hash algorithm** を **SHA-256** に変更
- ADFS の新規採用は避け、Entra ID への移行を検討

---

## 8.10 採用パス別 サマリ表

| 採用パス | SAML SSO 設定 | `Require SSO` | SCIM | 工数 (初期) |
|---|---|---|---|---|
| **Option B (REST API)** ⭐ | **なし** | — | — | 1-2 営業日 |
| **Option A (SCIM)** | Org-level | **OFF** | Org-level SCIM | 3-5 営業日 |
| Non-EMU + Enterprise-level SSO | Enterprise-level Standard | OFF or ON | Enterprise-level SCIM (optional) | 5-7 営業日 + feature flag リードタイム |
| **EMU 化 (将来)** | Enterprise-level | **ON** (必須) | Enterprise-level SCIM (必須) | 2-4 週間 + IdP 設計 |

---

## 8.11 参考リンク

### 一次資料 (公式 docs)

| URL | 内容 |
|---|---|
| [GitHub Docs — About identity and access management with SAML SSO](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/using-saml-for-enterprise-iam/about-saml-for-enterprise-iam) | SAML SSO の全体像 |
| [GitHub Docs — Enabling and testing SAML SSO for your organization](https://docs.github.com/en/enterprise-cloud@latest/organizations/managing-saml-single-sign-on-for-your-organization/enabling-and-testing-saml-single-sign-on-for-your-organization) | **Org-level SAML SSO 有効化手順** (本リポ Option A の前提) |
| [GitHub Docs — Configuring SAML SSO for your enterprise](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/using-saml-for-enterprise-iam/configuring-saml-single-sign-on-for-your-enterprise) | Enterprise-level SAML SSO (将来 EMU 化時に参照) |
| [GitHub Docs — Configuring SAML SSO for EMU](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/configuring-authentication-for-enterprise-managed-users/configuring-saml-single-sign-on-for-enterprise-managed-users) | EMU 化時の SAML 構成 |
| [GitHub Docs — Configuring OIDC for EMU](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/configuring-authentication-for-enterprise-managed-users/configuring-oidc-for-enterprise-managed-users) | EMU + Entra OIDC |
| [GitHub Docs — About SCIM for organizations](https://docs.github.com/en/enterprise-cloud@latest/organizations/managing-saml-single-sign-on-for-your-organization/about-scim-for-organizations) | Org-level SCIM |
| [GitHub Docs — Authorizing a PAT for SAML SSO](https://docs.github.com/en/enterprise-cloud@latest/authentication/authenticating-with-saml-single-sign-on/authorizing-a-personal-access-token-for-use-with-saml-single-sign-on) | PAT SSO 認可手順 |
| [GitHub Docs — Authorizing an SSH key for SAML SSO](https://docs.github.com/en/enterprise-cloud@latest/authentication/authenticating-with-saml-single-sign-on/authorizing-an-ssh-key-for-use-with-saml-single-sign-on) | SSH key SSO 認可手順 |
| [GitHub Docs — Recovery codes for SAML SSO](https://docs.github.com/en/enterprise-cloud@latest/authentication/authenticating-with-saml-single-sign-on/recovering-your-account-with-a-recovery-code) | Recovery codes 利用方法 |
| [MS Learn — Entra SSO integration with GitHub (Org-level)](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-tutorial) | Org-level SAML SSO チュートリアル |
| [MS Learn — Entra SCIM provisioning for GitHub (Org-level)](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-provisioning-tutorial) | Org-level SCIM チュートリアル |
| [MS Learn — Entra SSO integration with EMU](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-enterprise-managed-user-tutorial) | EMU SAML SSO チュートリアル |
| [Okta — GitHub Enterprise Managed User integration](https://www.okta.com/integrations/github-enterprise-managed-user) | Okta + EMU GHEC standard |
| [Okta — GitHub Enterprise Managed User - ghe.com](https://www.okta.com/integrations/github-enterprise-managed-user-ghe-com/) | Okta + EMU GHEC-DR (専用 app) |

### 関連 docs (本リポ内)

| Doc | 用途 |
|---|---|
| [`01-three-options-comparison.md`](./01-three-options-comparison.md) | 3 オプション比較 (= SAML SSO 必要度の判断材料) |
| [`02-option-b-rest-api-mass-invitation.md`](./02-option-b-rest-api-mass-invitation.md) | SAML SSO **不要** な推奨パス |
| [`03-option-a-scim.md`](./03-option-a-scim.md) | SAML SSO **必須** な代替パス |
| [`06-pitfalls.md`](./06-pitfalls.md) | 落とし穴総合 (本 doc §8.9 と一部重複) |
