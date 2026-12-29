---
name: fix-issue
description: exyaml の GitHub issue を、再現テスト → 修正 → PR → CI確認の流れで直す。「#1 を直して」「issue を修正して」「このバグを直して」のような依頼や、dump/load の不具合修正、小さな機能追加で必ず使う。issue 番号がなくても、コードを変更して PR にする作業なら使う。リリースやバージョン更新には release スキルを使う。
---

# issue の修正から PR まで

`main` は常にリリース可能に保ち、変更はすべて短命ブランチと PR を通す。1つの issue につき1ブランチ・1PR にする。squash merge なので、混ぜると1コミットに潰れて後から分けられない。

## 確認が必要な操作

ローカルの作業とコミットは確認なしで進める。**リモートに影響する操作は、実行前に内容を示して確認を取る。**

- ブランチの push と PR の作成(まとめて1回の確認でよい)
- レビュー対応などでの追加の push
- PR のマージ
- issue へのコメント、編集、クローズ

push の承認はマージの承認を兼ねない。

## 手順

### 1. issue を理解する

```bash
gh issue view <番号> --comments
git status --short
git fetch origin
```

未コミットの変更があれば、勝手に退避や破棄をせずユーザーに聞く。issue の「原因」や「修正案」は仮説として扱い、コードと実際の動作で確かめる。

### 2. ブランチを切る

```bash
git switch -c fix/<番号>-<短い英語の説明> --no-track origin/main
```

接頭辞は、バグ修正が `fix/`、機能追加が `feat/`、CI・依存関係・文書などが `chore/`。issue がなければ番号は省く。

### 3. 失敗するテストを先に書く

修正前に、issue の症状どおりに失敗することを確認する。先に失敗を見ておかないと、そのテストが不具合を検出できるのか分からない。

- 公開 API の動作は `test/exyaml_test.exs`、出力形式の詳細は `test/exyaml/dumper_test.exs`
- `lib/` の `iex>` の例は doctest として実行される。出力が変わるなら例も更新する
- dump の修正では、出力文字列だけでなく `data |> Exyaml.dumps() |> Exyaml.loads()` で元の値に戻ることも確認する。値だけでなくマップのキー、リストの要素、入れ子も対象にする
- ファイルを使うテストは固定パス `/tmp/test.yml` を共有しているので、`async: true` にしない。新しいテストでは ExUnit の `@tag :tmp_dir` を使う

### 4. 修正する

issue の解決に必要な範囲に絞る。別の問題を見つけたら、直さずに報告する。

コードは `mix format` で整形する。CI の `latest`(Elixir 1.19)でも検査しており、整形されていないとマージできない。整形で無関係な行まで変わったら、手元と CI の Elixir の版の違いを疑い、差分を混ぜずに報告する。

### 5. 検証してコミットする

```bash
mix format
mix test
MIX_ENV=test mix dialyzer
git diff
```

Dialyzer の初回実行は、解析用データ(PLT)の作成に1分ほどかかる。警告が出たら原因を直す。誤検知と判断した場合も、無視設定を黙って足さずにユーザーに相談する。

`mix.exs` は Elixir `~> 1.18` を宣言しているので、1.19 以降にしかない関数は使わない。バージョン番号は変更しない(release スキルで行う)。

コミットメッセージは英語で、1行目に変更内容、本文に理由を書く。

### 6. 確認を取って push し、PR を作る

変更の要約、テスト結果、互換性への影響(既存の入力で出力や戻り値が変わるか)を示して確認を取る。承認されたら:

```bash
git push -u origin HEAD
gh pr create --base main --title "<英語の要約>" --body-file <本文ファイル>
gh pr checks --watch
```

本文は日本語で、概要、原因、変更点、互換性への影響、テスト内容を書き、`Fixes #<番号>` を含める(マージ時に issue が閉じる)。

`Build and test (minimum)`、`Build and test (latest)`、`Dialyzer` のすべてが成功してからマージする。作成直後はチェックが未登録で `gh pr checks` がエラーになることがあるので、少し待って再実行する。失敗したら `gh run view <run-id> --log-failed` で原因を調べる。

### 7. マージの確認を取る

CI の成功を報告し、マージしてよいか聞く。承認されたら:

```bash
gh pr merge <PR番号> --squash --match-head-commit "$(git rev-parse HEAD)"
git switch main
git pull --ff-only
```

管理者はルールセットをバイパスできるが、`--admin` で必須チェックを飛ばさない。リモートブランチは自動で削除される。ローカルブランチは、PR が `MERGED` であることを確かめてから `git branch -D` で消す(squash merge では `-d` が未マージと判定するため)。
