---
name: release
description: exyaml の新バージョンをリリースする。バージョン番号の決定、CHANGELOG.md の確定、mix version によるコミットとタグ作成、main の CI 確認、タグの push、Hex への公開までを正しい順序で行う。「リリースして」「0.3.0 を出して」「バージョンを上げて」「Hex に公開して」「タグを打って」のような依頼や、次のバージョン番号の相談、途中で止まったリリースの再開で必ず使う。
---

# exyaml のリリース

Hex に公開した版は、差し替えも取り消しも**公開から1時間以内**しかできない。そのため、取り消しにくい操作ほど後に置く: ローカルのコミット → `main` の push → CI → タグの push → Hex 公開。

## 確認が必要な操作

ローカルの作業は確認なしで進める。次の操作は**それぞれ直前に**確認を取る。「リリースして」という依頼は、これらの承認を兼ねない。

1. `main` の push
2. タグの push
3. `mix hex.publish`

## 手順

### 1. 状態を確認する

```bash
git switch main
git fetch origin --tags
git status -sb
git log --oneline "$(git describe --tags --abbrev=0)"..HEAD
gh run list --branch main --commit "$(git rev-parse origin/main)"
gh pr list
mix hex.info exyaml
```

作業ツリーに変更がなく、`main` が `origin/main` と一致し、CI が成功していることを確かめる。遅れているだけなら `git pull --ff-only` する。

途中で止まったリリースの再開なら、`mix.exs` の版、ローカルとリモートのタグ(`git ls-remote --tags origin`)、Hex の公開版を比べ、済んでいない手順から続ける。

### 2. バージョンを決める

前回のタグ以降の変更を読み、番号と理由を提案する。ユーザーが番号を指定していれば、それを使う。

| 変更 | 0.x の間 | 1.0 以降 |
|---|---|---|
| 互換性を壊す変更 | minor | major |
| 機能追加 | minor | minor |
| 互換性を保つ修正 | patch | patch |

`dumps` の出力や `loads` の戻り値が変わる修正は、バグ修正でも利用者のテストや保存済みデータに影響しうる。影響を説明し、minor にするかをユーザーに判断してもらう。

`CHANGELOG.md` の `## Unreleased` の節を、前回のタグ以降のコミットと照らし合わせる。利用者に影響する変更(出力や戻り値、例外、対応環境、新しい機能)が漏れていれば、先に PR で追記する(fix-issue スキルの流れ)。整形、CI、テスト、スキルだけの変更は載せない。

- 英語で、利用者から見て何が変わるかを書き、issue へのリンクを付ける
- 互換性に影響する変更は `### Incompatible changes` に、必要な対応と一緒に書く
- 出力例は推測で書かず、前の版と今の版で実際に実行して確かめる

### 3. 公開前の検査をする

```bash
mix test
mix docs
mix hex.build --unpack -o <一時ディレクトリ>
```

パッケージに `CHANGELOG.md` を含む必要なファイルが入り、余計なファイルがないことを確かめる。README の導入例(`{:exyaml, "~> x.y.z"}`)が新しい版を指していなければ、先に PR で直す(fix-issue スキルの流れ)。README と CHANGELOG は Hex のパッケージに含まれるので、公開後に直しても反映されない。

### 4. コミットとタグを作る

`CHANGELOG.md` の見出し `## Unreleased` を `## X.Y.Z (YYYY-MM-DD)` に変える。日付はリリースする日。ほかの行は変えない。

```bash
git add CHANGELOG.md
git status --short
mix version --new-version <X.Y.Z>
git show --stat HEAD
```

`mix version` は、`mix.exs` の更新、コミット `new version X.Y.Z`、注釈付きタグ `vX.Y.Z` の作成をまとめて行う。ステージ済みの変更もコミットに入るので、`CHANGELOG.md` だけがステージされていることを確かめてから実行する。ステージし忘れると、確認の入力待ちで止まる。番号を省いた場合も止まる。

コミットに `CHANGELOG.md` と `mix.exs` の2つだけが入っていることを確かめる。

次の版の `## Unreleased` は、ここでは作らない。リリース後に、載せる変更を含む最初の PR で追加する。

`Exyaml.version/0` はコンパイル時に版を埋め込むので、`mix test` をもう一度通す。

### 5. main だけを push する(要確認)

```bash
git push origin main
```

`--tags` や `--follow-tags` は付けない。CI が落ちたときに、公開済みのタグを動かさずに済むようにするため。

このコミットだけは PR を通さず、管理者のバイパスで直接 push する。PR で squash merge するとコミットが作り直され、タグが `main` にないコミットを指してしまう。バイパスした旨の表示は想定どおり。

### 6. CI の成功を確認する

```bash
gh run list --branch main --commit "$(git rev-parse HEAD)"
gh run watch <run-id> --exit-status
```

push 直後は一覧に出ないことがあるので、少し待って再実行する。失敗したら先へ進まず、「CI が失敗したとき」へ。

### 7. タグを push する(要確認)

```bash
git push origin vX.Y.Z
```

### 8. Hex に公開する(要確認)

HEAD がタグと一致し、作業ツリーに変更がないことを確かめる。公開されるのはタグの内容ではなく、手元のファイルだから。

```bash
git describe --exact-match
git status --short
mix hex.publish --yes
```

`--yes` は対話確認を省くので、ユーザーの承認を得てから実行する。認証やパスワードを求められたら、ユーザー自身の端末で `mix hex.publish` を実行してもらう。認証情報をチャットで受け取らない。

### 9. 結果を確認する

```bash
mix hex.info exyaml
```

新しい版が載っていることを確かめ、版、`CHANGELOG.md` に書いた主な変更点、<https://hex.pm/packages/exyaml> を報告する。

## CI が失敗したとき

タグはまだ push していないので、同じ番号のままやり直せる。

1. 原因を PR で直し、`main` に取り込んで `git pull --ff-only` する。利用者に影響する修正なら、`CHANGELOG.md` の `## X.Y.Z` の節に書き足す。まだ公開していないので `## Unreleased` は作らない
2. タグがリモートにないことを `git ls-remote --tags origin vX.Y.Z` で確かめる
3. ローカルのタグを、修正後の `main` に付け直す

   ```bash
   git tag -d vX.Y.Z
   git tag -a vX.Y.Z -m "new version X.Y.Z"
   ```

4. 手順6から続ける

`mix.exs` は更新済みなので `mix version` は使わない。`--tag-current` も、コミットする変更がなくて失敗する。

## 公開後に問題が見つかったとき

push 済みのタグは動かさず、patch 版を新しく出すのが基本。1時間以内なら `mix hex.publish --revert X.Y.Z` もできるが、すでに取得した利用者に影響するので、必ずユーザーに判断してもらう。
