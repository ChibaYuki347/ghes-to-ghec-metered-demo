# 02. Option B: REST API mass invitation (推奨 ⭐)

**本シナリオでの第一推奨パス**。

---

## 2.1 全体フロー / End-to-end flow

```
[1] GHES site admin が user list を CSV 抽出
        │
        ├─ scripts/01-extract-ghes-users.sh
        ▼
[2] GHEC 既存 member list を取得 → 差分計算
        │
        ├─ gh api /orgs/{org}/members --paginate
        ├─ scripts/02-compute-user-diff.py
        ▼
[3] dry run (5-10 名で動作確認)
        │
        ├─ scripts/03-mass-invite.{sh,py}
        ▼
[4] 本番 mass invitation (rate limit 遵守、複数日分割)
        │
        ├─ scripts/03-mass-invite.{sh,py}
        ▼
[5] tracker で pending invitations 監視 + 未 accept ユーザー追い込み
        │
        ├─ scripts/04-invitation-tracker.sh
        ▼
[6] Azure subscription を GHEC Enterprise account に紐付け
        │
        └─ docs/05-azure-subscription-linking.md
```

---

## 2.2 Step 1: GHEC Org owner + PAT 準備

### 2.2.1 既存 GHEC Org owner の確認

- お客様の GHEC Enterprise account の **enterprise owner** 権限を確認
- 配下に Org (例: `example-org`) が 1 つあることを確認
- Org owner 権限を持つ既存アカウントを 1 つ特定 (enterprise owner = org owner なら同じアカウントで OK)

### 2.2.2 PAT (Personal Access Token) の発行

**Option B-1: Classic PAT** (シンプル):

1. Org owner として https://github.com/settings/tokens にアクセス
2. **Generate new token (classic)** → expiration: 30 days
3. Scopes 選択: **`admin:org`** (組織への invitation 送信に必要)
4. **Generate token** → token 文字列を安全な場所に保管 (Azure Key Vault / 1Password 等)

**Option B-2: Fine-grained PAT** (推奨、scope 最小化):

1. Org owner として https://github.com/settings/personal-access-tokens/new にアクセス
2. **Resource owner**: 対象 Org (`example-org`) を選択
3. **Repository access**: "Public Repositories (read-only)" で OK (invitation には repo access 不要)
4. **Organization permissions**:
   - **Members: Read and write** (= invitation 送信権限)
5. **Expiration**: 30 days
6. **Generate token** → 保管

> ⚠️ **注意**: PAT は **個人アカウント単位** で発行される。退職リスク対策として、可能なら **dedicated service account** (例: `example-org-bot`) を別途作成して owner 化し、その account で PAT 発行することを推奨。**ただし service account は GHEC 1 seat 消費** — Option A の OAuth Authorizer と同じトレードオフ。

**チェックリスト**:
- [ ] PAT が発行され、scope は `admin:org` (classic) or Members:RW (fine-grained) のみ
- [ ] PAT は有効期限 30 日設定
- [ ] PAT 保管場所が明確 (Key Vault / 1Password / KeePass 等)
- [ ] 発行者 (Org owner) が PAT 紛失時の再発行責任を持つ

---

## 2.3 Step 2: GHES ユーザーリスト抽出

### 2.3.1 GHES site admin shell から CSV 抽出

GHES site admin の SSH access が必要。デフォルト port は 122。

```bash
# 直接 GHES の SSH に入って ghe-user-csv を実行
ssh -p 122 admin@${GHES_ADMIN_HOST} 'ghe-user-csv' > ./work/ghes-users.csv
```

または本リポの helper script:

```bash
source .env
./scripts/01-extract-ghes-users.sh
# → ${GHES_USERS_CSV} (= ./work/ghes-users.csv) に保存
```

**抽出される fields** (GHES version によって若干差):
- `login` — GHES 上の username
- `email` — primary email
- `name` — display name
- `role` — `user` / `admin`
- `suspended` — `true` / `false`
- `last_active_at` — 最終 active 日時

### 2.3.2 既存 GHEC member list を取得

```bash
source .env
mkdir -p ${WORK_DIR}
gh api -X GET "/orgs/${GHEC_ORG}/members?per_page=100" --paginate \
    | jq '[.[]|{login, email: .email, name: .name, role: "member"}]' \
    > ${GHEC_MEMBERS_JSON}
```

> **★ 注意**: `/orgs/{org}/members` endpoint は **public profile email しか返さない**。各 member の `email` が空の場合、SCIM や invite 時の email を別途確認する必要あり。詳細は `06-pitfalls.md` §6.4。

### 2.3.3 差分計算

GHES users − GHEC members = 招待対象。

```bash
python3 scripts/02-compute-user-diff.py \
    --ghes-csv ${GHES_USERS_CSV} \
    --ghec-json ${GHEC_MEMBERS_JSON} \
    --out ${INVITE_TARGET_CSV}
```

差分計算ロジック:
- GHES の `login` または `email` のいずれかが GHEC 側に存在 → スキップ
- どちらも一致しない → 招待対象
- GHES 側で `suspended=true` → スキップ (自社方針による)

**出力例** (`${INVITE_TARGET_CSV}`):

```csv
login,email,name
bob,bob@example.com,Bob Brown
carol,carol@example.com,Carol Chen
heidi,heidi@example.com,Heidi Hernandez
```

---

## 2.4 Step 3: dry run (5-10 名)

本番投入前に **必ず 5-10 名の dry run** を実施。

```bash
# 上から 6 行 (header + 5 名) だけ取り出して dry run
head -n 6 ${INVITE_TARGET_CSV} > ${WORK_DIR}/dry-run.csv
INVITE_TARGET_CSV=${WORK_DIR}/dry-run.csv ./scripts/03-mass-invite.sh
```

dry run の対象は **社内テスト用のメールアドレス** (運用パートナーや Microsoft account team のテストアカウント) を使うこと。

**確認項目**:
- [ ] スクリプトが CSV を読み、PAT で API を叩ける
- [ ] テスト送信 5-10 名が成功
- [ ] 各テストユーザーが invite メール受信 → accept まで完了
- [ ] 既存 dotcom user の場合、その account で accept すると Org に既存 username で join されることを確認
- [ ] rate limit (HTTP 429) ハンドリングがスクリプトに組み込まれている
- [ ] ログ出力で success/failure が分かる

---

## 2.5 Step 4: 本番 mass invitation

### 2.5.1 rate limit 設計

GitHub REST API の invitation endpoint は spam 防止のため reasonable な rate limit がある:

| 項目 | 推奨値 |
|---|---|
| 1 invitation あたりの sleep | **30 秒** (= 約 120/hour) |
| HTTP 429 backoff | **60 秒 sleep + retry** |
| 1 日あたりの送信上限 | **約 600 名** (= 約 6 時間スクリプト稼働) |
| N=1,700 名の分割 | **Day 1: 600 / Day 2: 600 / Day 3: 500** |

### 2.5.2 本番送信

Bash 版:

```bash
source .env
./scripts/03-mass-invite.sh
# → 600 名で自動的に exit (INVITE_DAILY_LIMIT)、翌日に同じコマンドで続きを送る
```

Python 版 (並列 + retry が必要な場合):

```bash
source .env
python3 scripts/03-mass-invite.py
```

スクリプトは:
- CSV の各行を読み、`POST /orgs/{org}/invitations` を叩く
- HTTP 201 → success
- HTTP 422 (`already a member` / `already invited`) → skip
- HTTP 429 → 60 秒 sleep + retry
- それ以外のエラーは log に記録
- 各送信後に `INVITE_SLEEP_SECONDS` だけ sleep
- `INVITE_DAILY_LIMIT` 件送ったら exit

### 2.5.3 進捗確認

```bash
# 送信状況確認 (pending invitations 一覧)
gh api -X GET "/orgs/${GHEC_ORG}/invitations?per_page=100" --paginate \
    | jq '. | length'
# → 期待値: 約 N (送信済) - すでに accept した数

# Failed の確認
grep "FAILED" ${INVITE_LOG}
```

---

## 2.6 Step 5: tracker で未 accept ユーザー追い込み

```bash
source .env
./scripts/04-invitation-tracker.sh
```

このスクリプトは:
1. `${GHEC_ORG}/invitations` を取得し、pending invitations 一覧を生成
2. `${GHEC_ORG}/members` を取得し、accepted 済 member 一覧を生成
3. 元の `${INVITE_TARGET_CSV}` と突き合わせ、**未 accept ユーザー一覧** を `${WORK_DIR}/not-accepted.csv` に出力

未 accept リストを使った追い込みアクション:
- 全社メール / Teams 通知で「**ブリッジ期限 D+30 までに必ず accept してください**」と周知
- accept しないユーザーは GHES 利用継続できないため、自然と動機が高まる
- それでも残るユーザーは「**invitation 有効期限 7 日**」で expire するので、再送 (= 同じ API を再 POST) する

### 2.6.1 ユーザー accept フロー

各ユーザーに GitHub から `"You've been invited to join @example-org"` メールが届く。

1. ユーザーが invite メール内のリンクをクリック
2. 既存 dotcom user の場合: `Sign in with your existing GitHub account` を選択 → 既存 `taro123` のまま Org join
3. 新規ユーザーの場合: signup フォームで GitHub アカウント新規作成 → Org join
4. accept 後、GitHub Connect 経由でライセンスカウント対象に

**注意**:
- **invite の有効期限は 7 日**、放置すると expire → 再送 (= REST API で再度 POST)
- accept しないユーザーは Metered のライセンスカウント対象外 (実質コスト発生なし)
- 既存 dotcom user (例: `taro123`) は **`taro123` のまま Org join**、username は変わらない

---

## 2.7 サポート Q&A (操作中によくあるトラブル)

| Q | A |
|---|---|
| invite メールが届かない | スクリプトログで `POST` 成功確認、CSV の email 列正当性確認、迷惑メールフォルダ確認 |
| accept 時に「他のアカウントで invite を受けたい」 | 個人 PAT 持ちユーザーは別 dotcom user で accept 可。username は accept 時に選んだ side で確定 |
| 「既に member」エラー (HTTP 422) | 想定通り、scripts は skip 扱い |
| HTTP 429 が頻発する | `INVITE_SLEEP_SECONDS` を 60 秒に上げる + 1 日の送信枠を下げる |
| 一部 user の email が CSV に無い | GHES 側 profile に email 未登録の可能性。GHES admin UI で確認 |

詳細な落とし穴は [`06-pitfalls.md`](./06-pitfalls.md) を参照。
