# 05. Azure subscription を GHEC Enterprise account に紐付ける手順

> **このステップにはスクリプトはありません**。GHEC Enterprise admin の Web UI と Microsoft Entra の OAuth consent を組み合わせる手作業フローです。本リポでは手順だけドキュメント化しています。

完全な手順説明は [`../docs/05-azure-subscription-linking.md`](../docs/05-azure-subscription-linking.md) を参照。

## クイックチェックリスト

- [ ] **Step 1**: 課金用 Entra テナント (テナント ①) と Azure subscription を準備
  - subscription ID を控える
  - subscription owner role を運用パートナーの担当者に付与済み
- [ ] **Step 2**: MCA agreement への切替申込 (Microsoft account team 経由)
- [ ] **Step 3**: GHEC Enterprise admin → Billing → Payment information → Azure subscription を入力
- [ ] **Step 4**: 運用パートナー Global Admin の OAuth consent で subscription owner 認証
- [ ] **Step 5**: `gh api /enterprises/${GHEC_ENTERPRISE_SLUG}/settings/billing/usage` で `azure_subscription_id` を確認
- [ ] **Step 6**: 翌日に Azure Cost Management で GitHub の課金が始まっていることを確認
- [ ] **Step 7**: 必要なら Microsoft account team にブリッジライセンス申請 (D+30 まで延長)

## 紐付け確認 API スニペット

```bash
source .env
gh api /enterprises/${GHEC_ENTERPRISE_SLUG}/settings/billing/usage | jq '.'
```

期待される出力に以下が含まれていれば紐付け成功:

```json
{
  "azure_subscription_id": "00000000-0000-0000-0000-000000000000",
  ...
}
```
