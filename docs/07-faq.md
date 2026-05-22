# 07. FAQ + 参考リンク / FAQ + References


---

## 7.1 FAQ

### Q1. 運用パートナーは Microsoft CSP パートナーである必要がある?

**A**: 必須ではありません。本シナリオでは運用パートナーが **MCA (Microsoft Customer Agreement) テナント** を保有して GHEC 用 Azure subscription をホストすれば成立します。CSP リセラーモデルで提供する場合は別途 Microsoft とパートナー契約が必要なため、案件ごとに確認してください。

### Q2. SCIM を本当に使うべき? もっとシンプルな方法はない?

**A**: **3 つの選択肢** があり、本シナリオ (N 名 one-shot + 将来 EMU で再構築) では **Option B (REST API mass invitation) が推奨** です。SCIM は **継続的なライフサイクル管理** が必要なケースで威力を発揮しますが、本シナリオのスコープでは Option B の方が短期間 + シンプル + コスト効率良し。詳細比較は [`01-three-options-comparison.md`](./01-three-options-comparison.md)。

### Q3. Option A (SCIM) を採用する場合、SAML SSO は必須?

**A**: Yes。GitHub の SCIM API は SAML SSO が前提 (Org-level SCIM は Org-level SAML SSO 未設定だと 404)。**Org-level SAML SSO は設定する** (= Entra Enterprise App + Org SAML config) が、**`Require SAML SSO for all members` は OFF** にする。ユーザーは SAML 経由で sign-in する必要なし、SAML は provisioning のための前提条件として ON にするだけ。詳細は [`08-saml-sso-decision-and-setup.md`](./08-saml-sso-decision-and-setup.md) §8.1.2、§8.5.3 を参照。

### Q4. Option B (REST API) を採用する場合、SAML SSO は不要?

**A**: Yes、**完全に不要** です。`POST /orgs/{org}/invitations` は PAT (= `admin:org` scope) のみで認証され、SAML SSO の前提はありません。これが Option B の最大のメリット。

### Q5. N 名が GHEC で個人アカウントを既に持っている場合、accept 時に既存アカウントを使う?

**A**: Yes。invite メールクリック後の画面で「**Sign in with your existing GitHub account**」を選べば、既存 `taro123` のまま Org join する。GitHub アカウント自体は変わらない、ライセンスカウントだけが対象 Org にカウントされる。

### Q6. invite を accept しない場合、その user は Metered コスト発生する?

**A**: No。accept しなければ **pending invitation のままで、actual member ではない** ためライセンスカウント対象外。コストは発生しない。

### Q7. 将来 EMU 化する時、今回登録した N 名はどうなる?

**A**: 3 オプション (詳細 [`06-pitfalls.md`](./06-pitfalls.md) §6.6):
- **オプション α**: 運用パートナーテナントをそのまま EMU 用に昇格 (Option A の場合、ただし **P1 ライセンス N 名分の購入 + Enterprise-level SAML/SCIM 再設計** が必要)
- **オプション β**: お客様 Entra (E5) を EMU 用に使う
- **オプション γ**: 完全に新規テナントを立てる

Option B 採用時は Entra 側に user 登録なし → EMU 化時に「Entra に user 登録 + SAML/SCIM 設定 + EMU 移行」を一気に実施する大規模イベントになる。

### Q8. Option B の rate limit は具体的にどれくらい?

**A**: 公式数値は明示されていないが、実測ベースで **50-100/hour 程度** を目安に設計するのが安全。HTTP 429 (Too Many Requests) が返ったら自動 retry すれば対応可能。N=1,700 を 2-3 日に分割すれば余裕。

### Q9. ブリッジライセンスで D+30 まで延長と言うが、それ以上は無理?

**A**: 通常は不可。例外的に 30 日確保するのも特例なので、**D+30 までに完全移行する前提でスケジュール組む**。Microsoft account team に必ず事前に確認すること。

### Q10. 「グループ会社をまたぐ SAML」を今回採用しないなら、将来 EMU 化時にどう設計する?

**A**: 将来 EMU 化検討時には以下 3 つの Pattern から選択 (本リポでは詳細扱わず、将来検討事項):
- **Pattern A**: 各社が個別 IdP (Org-level SAML/SCIM) — N 個の Entra App が必要、分散管理
- **Pattern B**: 代表テナント集約 (Enterprise-level SAML/SCIM + B2B Guest) — 1 Entra App、推奨
- **Pattern C**: Cross-tenant Sync (CTS) — P1 必須、設計複雑

→ EMU 化を本格検討する段階で改めて設計。

### Q11. 5/22 打合せ (= 関係者初回合意) では SCIM 採用が決まったが、Option B 推奨に変える理由は?

**A**: 「Org 単位で SCIM」と言及されただけで、REST API mass invitation との比較は議論されていなかった、というケースが多くあります。本シナリオのスコープ (one-shot + 将来 EMU で再構築) に対し **Option B の方が ROI 高い** ことが追加検討で判明したため、再合意を提案するのが定石。**最終決定は関係者全員 (お客様 / 運用パートナー / Microsoft / GitHub) で合意した方を採用**。

### Q12. このリポにある scripts は production-ready?

**A**: **教育・参考目的** です。production で使う際は:
- PAT は環境変数 or Key Vault からのみロード (今のサンプルは `.env` 想定)
- ログは秘匿情報をマスクして出力する
- retry / error handling は自社の運用ポリシーに合わせて拡張
- N=1,700+ 規模なら concurrent send + adaptive rate limiting も検討 (現サンプルは sequential)

---

## 7.2 参考リンク

### 一次資料 (公式 docs)

| URL | 内容 |
|---|---|
| [GitHub Docs — Create an organization invitation](https://docs.github.com/en/rest/orgs/members?apiVersion=2022-11-28#create-an-organization-invitation) | **★ Option B のコア API** `POST /orgs/{org}/invitations` 仕様 |
| [GitHub Docs — Managing personal access tokens](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens) | PAT (classic / fine-grained) 発行手順 |
| [GitHub Docs — About SCIM for organizations](https://docs.github.com/en/enterprise-cloud@latest/organizations/managing-saml-single-sign-on-for-your-organization/about-scim-for-organizations) | Org-level SCIM の概要 (Option A) |
| [GitHub Docs — Enabling SAML SSO for your organization](https://docs.github.com/en/enterprise-cloud@latest/organizations/managing-saml-single-sign-on-for-your-organization/enabling-and-testing-saml-single-sign-on-for-your-organization) | Org-level SAML SSO 有効化手順 (Option A 前提) |
| [GitHub Docs — Configuring SAML SSO for your enterprise](https://docs.github.com/en/enterprise-cloud@latest/admin/managing-iam/using-saml-for-enterprise-iam/configuring-saml-single-sign-on-for-your-enterprise) | Enterprise-level SAML SSO (将来 EMU 化時に参照) |
| [GitHub Docs — Connecting Azure subscription to your enterprise](https://docs.github.com/en/enterprise-cloud@latest/billing/managing-billing-for-your-products/about-billing-for-your-enterprise#paying-for-your-enterprise-with-an-azure-subscription) | Azure Metered の subscription 紐付け手順 |
| [GitHub Docs — About billing for GitHub Enterprise (metered)](https://docs.github.com/en/billing/managing-the-plan-for-your-github-account/about-pricing-for-github-enterprise) | Metered 課金の仕組み |
| [GitHub Docs — Using `ghe-user-csv` to export users](https://docs.github.com/en/enterprise-server@latest/admin/administering-your-instance/administering-your-instance-from-the-command-line/command-line-utilities#ghe-user-csv) | GHES から user list を CSV 抽出する CLI |
| [MS Learn — GitHub provisioning tutorial (Org-level SCIM)](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-provisioning-tutorial) | Entra Enterprise App での Org-level SCIM 設定手順 (Option A) |
| [MS Learn — Tutorial: Entra SSO integration with GitHub Org](https://learn.microsoft.com/en-us/entra/identity/saas-apps/github-tutorial) | Org-level SAML SSO 設定手順 (Option A 前提) |
| [MS Learn — Microsoft Customer Agreement (MCA) overview](https://learn.microsoft.com/en-us/azure/cost-management-billing/understand/mca-overview) | MCA 概要、subscription transfer 手順 |
