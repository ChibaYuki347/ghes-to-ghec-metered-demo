# 05. Azure Subscription を GHEC Enterprise account に紐付け

**Option A/B/C 共通の最終ステップ**。

---

## 5.1 全体フロー

```
[1] 課金用 Entra テナント (テナント ①) と Azure subscription を準備
        ▼
[2] MCA agreement への切替申込 (運用パートナー + Microsoft account team)
        ▼
[3] GHEC Enterprise admin で Billing → Payment information に Azure subscription を入力
        ▼
[4] 運用パートナー Global Admin の同意で subscription owner 認証 (OAuth consent flow)
        ▼
[5] 紐付け完了 → 翌日から Metered の課金開始
        ▼
[6] (必要に応じ) ブリッジライセンス申請で期限延長
```

---

## 5.2 Step 1: 課金用 Entra テナント + Azure subscription 準備

**実施者**: 運用パートナー IT 部門

**内容**:
- 運用パートナーが保有する Azure 管理用 Entra テナント (= テナント ①) を利用
- Global Admin を確認 (MCA 切替時の同意で必要)
- Azure subscription 1 つ準備 (新規 or 既存)、**subscription ID を控える**
- subscription owner role が運用パートナーの担当者に付与済みであることを確認

> **Cost center 設計は本フェーズではスキップ**: Enterprise level で 1 Azure subscription を紐付ければ最低限の Metered は成立。部署別請求が必要になった時点で cost center 追加検討。

**チェックリスト**:
- [ ] 運用パートナーの Entra テナント Global Admin 1 名以上を確保
- [ ] Azure subscription ID を控えた
- [ ] subscription owner role が運用パートナーの担当者に付与済み

---

## 5.3 Step 2: MCA への切替申込

**実施者**: 運用パートナー + Microsoft account team が手順支援 + お客様の購買承認

**内容**:
- 現行 EA (お客様契約) から **MCA (運用パートナー契約)** に切り替える申込書を提出
- 運用パートナー = MCA の主契約者として登録
- subscription ownership transfer の手順 (Microsoft account team からガイダンス)
- お客様内の購買 / 内部統制部門の承認を取得 (グループ内取引扱い)

**注意**:
- 本シナリオでは **subscription の中身 (リソース) は最小限** (課金キャプチャ用なので)、移行作業負荷は小さい
- 切替時に subscription ID は変わらない (= 後段の GHEC 紐付け作業に影響なし)

公式手順: [Microsoft Learn — Microsoft Customer Agreement (MCA) onboarding](https://learn.microsoft.com/en-us/azure/cost-management-billing/understand/mca-overview)

---

## 5.4 Step 3-4: GHEC Enterprise admin で紐付け

**実施者**: Microsoft account team + お客様 GHEC owner + 運用パートナー (Global Admin)

**内容**:

1. お客様 GHEC owner が https://github.com/enterprises/${GHEC_ENTERPRISE_SLUG}/settings/billing にアクセス
2. **Payment information** → **Add subscription** → **Azure subscription** を選択
3. **Sign in with Microsoft** ボタンクリック → 運用パートナー Global Admin で Microsoft tenant にサインイン
4. **Azure subscription ID を選択** (Step 1, 2 で確定したもの)
5. **運用パートナー Global Admin の同意** で subscription owner 認証 (OAuth consent flow)
6. 紐付け完了 → 翌日から Metered の課金開始

公式手順: [GitHub Docs — Connecting an Azure subscription to your enterprise](https://docs.github.com/en/enterprise-cloud@latest/billing/managing-billing-for-your-products/about-billing-for-your-enterprise#paying-for-your-enterprise-with-an-azure-subscription)

### 5.4.1 紐付け確認 API

```bash
gh api /enterprises/${GHEC_ENTERPRISE_SLUG}/settings/billing/usage
# → "azure_subscription_id" フィールドに subscription ID が表示されれば OK
```

### 5.4.2 Cost center 設計 (本フェーズではスキップ)

- 現時点では Enterprise level 1 subscription にフラット計上
- 将来お客様内の部署別請求が必要になった時点で cost center 追加検討

> 公式 docs: [GitHub Docs — Enhanced Billing platform for enterprises](https://docs.github.com/en/enterprise-cloud@latest/billing/managing-your-billing/about-enhanced-billing-for-enterprises) — Enhanced Billing endpoint (`/enterprises/{slug}/settings/billing/cost-centers` etc.) は **GHEC 専用**。classic / fine-grained PAT 両方で読み取り可能 (実テナント検証済み)。

---

## 5.5 Step 6: (任意) ブリッジライセンス申請

**実施者**: Microsoft account team

**内容**:
- GHES オンプレライセンスキーが D-Day で執行 → **1 ヶ月延長 (D+30 まで)** の特例ライセンス
- 通常 1〜2 日しか出せない短期延長を特例的に 30 日まで
- コミット額の調整: 翌月分のオンプレ N=2,000 名分相当を除外して再見積もり

**条件 (典型例)**:
- これ以上の延長は不可
- クラウド (GHEC) への移行が前提
- GHES サーバの更新は不可

**ブリッジを使うかどうかの判断**:
- N=1,700 の accept が D-Day までに 70% 程度しか進まなさそう → 申請推奨
- accept が D-Day までに 95%+ 進む見込み → ブリッジ不要

---

## 5.6 紐付け後の Metered 課金確認

紐付け翌日以降、Azure Cost Management で課金状況を確認可能:

```
Azure Portal → Cost Management → Cost analysis
  → Subscription = (Step 1 で紐付けた sub ID)
  → Service name = "GitHub Enterprise" でフィルタ
```

**確認項目**:
- [ ] **active member 数** が GHEC Org の accepted member 数と一致
- [ ] 課金単価が想定通り (per-user/month)
- [ ] **10% multiplier** が掛かるサービス (例: GitHub Copilot Enterprise on GHEC) があれば計上されている
- [ ] outage / 課金中断のサインがない

---

## 5.7 トラブルシューティング

| 症状 | 想定原因 | 対処 |
|---|---|---|
| **Sign in with Microsoft** で運用パートナーテナントが出てこない | お客様 GHEC owner の dotcom account が運用パートナー Entra に access していない | お客様 GHEC owner を運用パートナー Entra に B2B Guest 招待してから再試行、または運用パートナー社員の dotcom account で紐付け実行 |
| OAuth consent で「権限不足」エラー | 運用パートナー Entra で **Admin consent が必要** | Global Admin が改めて consent 操作 |
| 紐付けたが Metered 課金が始まらない | Connect が disabled / billing sync が止まっている | GHEC Enterprise admin で Connect の status を確認、GitHub support に問い合わせ |
| `gh api /enterprises/.../billing/usage` が 404 | classic PAT の場合 scope 不足 | `read:enterprise` scope 付き PAT を発行し直す。または `read:org` 付き PAT で Org 単位で確認 |
| Azure Cost Management に GitHub の料金行が出ない | subscription ID が間違っている / 紐付け失敗 | GHEC 側で subscription ID を確認、Microsoft account team に問い合わせ |

---

## 5.8 完了後のチェックリスト

- [ ] Azure subscription が GHEC Enterprise account に紐付いている
- [ ] `gh api /enterprises/{slug}/settings/billing/usage` で azure_subscription_id が返る
- [ ] Azure Cost Management で GitHub の課金が発生している
- [ ] N 名のうち accepted 数 / pending 数を把握済み
- [ ] 未 accept ユーザーに対する全社周知が完了
- [ ] (必要なら) ブリッジライセンスの申請が完了し、期限延長が確定
- [ ] お客様内の経理 / 購買担当に「課金切替完了」を報告
