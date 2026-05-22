# 03. Option A: SCIM (Entra Enterprise App provisioning)

**Option B (REST API) と比べて初期設定コストが高く、本シナリオでは backup 案**。

---

## 3.1 採用判断

Option A を採るのは以下のいずれかに該当する場合:

- ✅ 継続的にユーザーが増減し、Entra をマスタとしたライフサイクル自動化が必要
- ✅ お客様 / 運用パートナー側に既存の Entra Enterprise App 運用ノウハウがある
- ✅ 将来 EMU 化時に Enterprise-level SCIM へスムーズに移行したい
- ❌ N 名 one-shot 登録だけが目的なら **Option B 推奨**

---

## 3.2 全体フロー

```
[A1] ユーザー管理用 Entra テナント新規作成 (テナント ②)
        ▼
[A2] Entra テナント ② に N 名を Member として一括登録 (Graph API)
        ▼
[A3] GHEC Org-level SAML SSO 有効化 (前提条件)
        ▼
[A4] GHEC Org-level SCIM 有効化 + Entra Enterprise App との接続
        ▼
[A5] Entra Enterprise App に N 名を assignment (動的グループ不可 → 手動 batch)
        ▼
[A6] Provisioning 開始 → SCIM POST → GHEC に invite メール送信
        ▼
[A7] 各ユーザーが accept
        ▼
[A8] Azure subscription を GHEC Enterprise account に紐付け (Option B と同じ)
```

---

## 3.3 A1: ユーザー管理用 Entra テナント新規作成 (テナント ②)

**実施者**: 運用パートナー IT 部門

**内容**:
- 新規 Entra ID テナントを作成 (**Entra Free** で OK、料金 $0)
- テナント名: `example-provisioning.onmicrosoft.com` 等の専用名
- Global Admin を運用パートナー IT に設定
- お客様には正式な利用申込書を交わす (テナントの帰属は運用パートナーだが、用途は GitHub 用と明示)

**注意**:
- 課金テナント (テナント ①、`05-azure-subscription-linking.md` 参照) とは別の独立テナント
- Microsoft 365 / Office 365 ライセンスは購入不要
- 後段で SAML/SCIM を設定する対象

---

## 3.4 A2: Entra テナント ② に Member として一括登録

**実施者**: 運用パートナー IT / お客様 IT

**内容**:
- A1 で作成した「ユーザー管理用 Entra テナント」に N 名を **Member として** 登録
- **B2B Guest 招待ではない** (Member 直接登録)
- 登録方法は Graph API + PowerShell スクリプト (推奨) or Entra admin center の CSV import

```powershell
# Connect to Graph
Connect-MgGraph -Scopes "User.ReadWrite.All"

# CSV から user 一括作成
Import-Csv ./work/ghes-users.csv | ForEach-Object {
    $upn = "$($_.login)@example-provisioning.onmicrosoft.com"
    $passwordProfile = @{
        Password                      = "TempPassword!" + (Get-Random)
        ForceChangePasswordNextSignIn = $true
    }
    New-MgUser -DisplayName       $_.name `
               -UserPrincipalName $upn `
               -MailNickname      $_.login `
               -Mail              $_.email `
               -AccountEnabled:$true `
               -PasswordProfile   $passwordProfile
}
```

> **★ 注意**: UPN は新テナントドメインだが、`mail` 属性に **元の業務メール** (例: `taro@example.com`) を設定する。SCIM provisioning 時に GitHub に渡される invite メール宛先はこの `mail` 属性。

---

## 3.5 A3: GHEC Non-EMU の Org-level SAML/SCIM 有効化

> 詳しい判断フローや IdP 別 (Entra / Okta / Ping) のセットアップ手順、落とし穴は専用 doc [`08-saml-sso-decision-and-setup.md`](./08-saml-sso-decision-and-setup.md) を参照。本セクションは Option A 採用時の最短ステップのみ。

### 3.5.1 Org-level SAML SSO 有効化 (前提条件)

> **★ 重要**: SCIM の前提として SAML SSO 設定が必須。Org-level SCIM endpoint は Org-level SAML SSO 未設定だと 404 を返す ([公式 docs](https://docs.github.com/en/enterprise-cloud@latest/organizations/managing-saml-single-sign-on-for-your-organization/about-scim-for-organizations))。**Enterprise-level SAML は今回 ON にしない** ため、Org-level SAML を設定する。

手順:
1. Entra admin center (テナント ②) → **Enterprise applications** → **New application** → "**GitHub Enterprise Cloud - Organization**" gallery app を選択
2. **Single sign-on** → **SAML** → IdP metadata を export
3. GitHub Org → **Settings** → **Authentication security** → **SAML single sign-on** → **Enable SAML authentication**
4. IdP metadata から `Sign on URL` / `Issuer` / `Public Certificate` を貼り付け
5. **`Require SAML SSO authentication for all members of the <Org> organization` は OFF** (本シナリオではエンドユーザーは SAML 認証不要)
6. **Test SAML configuration** で疎通確認、**Save**

公式手順: [MS Learn — Tutorial: Entra SSO integration with GitHub Org](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-tutorial)

### 3.5.2 Org-level SCIM 有効化

1. 同じ Entra Enterprise App で **Provisioning** → **Automatic mode**
2. **Tenant URL**: `https://api.github.com/scim/v2/Organizations/<org_login>` を入力
3. **Secret Token**: GitHub side の **dedicated org owner account** を Entra から authorize (OAuth flow)
   - dedicated account は **GHEC 1 seat 消費** (将来 EMU 化時にも seat 消費する想定)
4. **Attribute Mappings** 確認 (重要: `emails[type eq "work"].value` = `mail` 必須、`userName` = `userPrincipalName`)
5. **Scoping filter**: なし (P1 ないので全 user 対象)
6. Entra Enterprise App → **Users and groups** → N 名を **手動 assignment** (動的グループ使えないため)
7. **Provisioning** → **Start provisioning**
8. GHEC に SCIM POST → 各ユーザー (= `mail` 属性) に **invite メール送信**
9. 各ユーザーが invite メール内のリンクをクリック → **accept**

公式手順: [MS Learn — GitHub provisioning tutorial (Org-level)](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-provisioning-tutorial)

→ Option A の所要時間は **1〜2 週間** (SAML metadata 交換 + テスト + provisioning 含む)、Option B より長くなる傾向。

---

## 3.6 Option A 特有の落とし穴

詳細は [`06-pitfalls.md`](./06-pitfalls.md) §6.3 / §6.6 / §6.7 を参照。要点:

- **SAML session 24h expire**: dedicated service account の SAML session が期限切れになると provisioning 401。月 1 回 sign-in しておく運用が必要。
- **OAuth Authorizer の seat 消費**: dedicated service account = GHEC 1 seat。退職リスクのため必ず service account 化、credential は Key Vault で厳重管理。
- **P1 なしで動的グループ不可**: Entra Enterprise App assignment を batch で実行する必要 (`New-MgServicePrincipalAppRoleAssignment` 等)。

---

## 3.7 Azure subscription 紐付けへ続く

A1-A7 完了後、Option B と同じ手順で Azure subscription を GHEC Enterprise account に紐付け:

→ [`05-azure-subscription-linking.md`](./05-azure-subscription-linking.md)
