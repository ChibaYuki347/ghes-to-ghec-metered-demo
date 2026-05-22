# 04. Option C: Web UI bulk invite (手動)

**スクリプトを動かせない環境での緊急回避策**、または極小規模 (100 名以下) 限定で推奨。

---

## 4.1 採用判断

Option C を採るのは以下のいずれかに該当する場合:

- ✅ N が 100 名以下で、Web UI でも現実的に処理できる
- ✅ お客様 / 運用パートナー側に **PAT を発行できる管理者がいない** (= サードパーティ運用)
- ✅ Option B のスクリプトが動かない緊急回避 (= 一時的な fallback)
- ❌ N が 100 名超なら手作業ミスのリスクが高く、Option B 推奨

---

## 4.2 全体フロー

```
[C1] GHEC Org owner で Web UI にログイン
        ▼
[C2] People → Invite a member → email を batch (~50 件 / batch) で貼り付け
        ▼
[C3] 全 batch (例: N=1,700 / 50 = 34 batch) を順番に処理
        ▼
[C4] tracker (CSV diff) で漏れチェック
        ▼
[C5] 各ユーザーが accept
        ▼
[C6] Azure subscription 紐付け
```

---

## 4.3 C1: GHEC Org owner で Web UI にログイン

1. https://github.com/orgs/${GHEC_ORG} にアクセス
2. Org owner アカウントで sign-in
3. **People** タブを開く

---

## 4.4 C2: Invite a member — batch 入力

1. **People** → 右上 **Invite member** ボタンクリック
2. 検索ボックスに **email address を 1 行 1 件で複数貼り付け**
   - Web UI は 1 度に **約 50 件まで** 入力可能 (GitHub 側の UI 仕様)
3. **Role** = `Member` を選択 (デフォルト)
4. **Send invitations** クリック

---

## 4.5 C3: 全 batch を処理

N=1,700 の場合、**1,700 / 50 = 34 batch** の手作業。

| Batch | 範囲 | 所要時間 (目安) |
|---|---|---|
| 1 | 1-50 | 2-3 分 |
| 2 | 51-100 | 2-3 分 |
| ... | ... | ... |
| 34 | 1,651-1,700 | 2-3 分 |
| **合計** | 1-1,700 | **約 60-90 分 (集中作業)** |

**運用上のポイント**:
- email を CSV から列だけ抽出して clipboard にコピー (例: `awk -F, '{print $2}' ${INVITE_TARGET_CSV} | tail -n +2 | head -n 50 | xclip -selection clipboard`)
- 各 batch 完了後に **People → Pending invitations** で件数を確認
- ミスを避けるため **1 人が連続作業する** より **複数人で分担** + 進捗共有
- 集中力低下を避けて 1 batch 後に小休憩 (= 過信が事故の元)

---

## 4.6 C4: tracker (CSV diff) で漏れチェック

batch を全部送ったあと、**実際に invitation が記録された数** と **CSV 上の対象数** を突き合わせる必要があります。Option B のスクリプトを「tracker としてだけ」使うのが便利。

```bash
source .env
./scripts/04-invitation-tracker.sh
# → ${WORK_DIR}/not-accepted.csv に未 accept リストが出る
#    Web UI 経由で送ったものも GitHub の invitations API で取得できるため、tracker は同じく動く
```

漏れがあれば該当 batch の email リストを再度 Web UI に投入。

---

## 4.7 Option C 特有の落とし穴

| 落とし穴 | 影響 | 回避策 |
|---|---|---|
| email を 1 文字ミスしてもエラーにならず別人に invite が飛ぶ | データプライバシー違反相当 | CSV 元データを必ず保持、batch ごとに送信前 review |
| 同じ email が 2 batch に重複していると 2 通 invite が飛ぶ | 受け取り手が混乱 | CSV を sort + uniq でクリーニングしてから貼り付け |
| 監査ログが薄い | 「誰がいつ何を送ったか」が GitHub audit log 頼み | `GET /orgs/{org}/audit-log` で `org.invite_member` イベントを記録、CSV 差分と突き合わせ |
| Web UI が rate limit 警告を出す | 一時的に送信不可 | 10-15 分待ってから再開 |
| 中断して再開する時の「どこまで送ったか」が分からない | 重複 / 漏れ発生 | tracker を併用、各 batch を CSV 上にチェックマーク管理 |

---

## 4.8 Option C を選んだ後、Option B / A への切替を検討すべきタイミング

実際にやってみると以下のサインが出たら、Option B (REST API) への切替を検討してください:

- 1 batch 送るのに 5 分以上かかっている (= UI 応答遅延 + 集中力低下)
- batch 送信後の pending invitations カウントが期待値と合わない
- ミス頻発で audit log の "rollback" 作業に時間を取られる
- 残り N > 200 件あり、明らかに数時間で終わらない

→ Option B への切替: PAT 発行さえできれば 1 日以内に切替可能。詳細は [`02-option-b-rest-api-mass-invitation.md`](./02-option-b-rest-api-mass-invitation.md)。

---

## 4.9 Azure subscription 紐付けへ続く

C1-C5 完了後、Option B と同じ手順で Azure subscription を GHEC Enterprise account に紐付け:

→ [`05-azure-subscription-linking.md`](./05-azure-subscription-linking.md)
