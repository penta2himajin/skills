# skills

penta2himajin が自作したエージェント用のスキルと、ほかの人のスキルに微調整を加えた版2つを置いている。手元に入れているほかの人のスキルは [recommendation.md](recommendation.md) にまとめてある。

## スキルの一覧

| スキル | 内容 | 想定するエージェント |
|---|---|---|
| [`antigravity-cli`](skills/antigravity-cli/SKILL.md) | Google Antigravity CLI（`agy`）を非対話モードで呼び、作業を委任する。`agy` に校正させ、修正案を Claude が判定して適用するモードもある | Claude Code |
| [`save`](skills/save/SKILL.md) | セッションの作業状態を記録ファイルに書き出して git にコミットし、compaction・/clear・次の起動の後にフックで読み戻す。compaction の要約も同じ構成で書かせる | Claude Code |
| [`converge`](skills/converge/SKILL.md) | 長く続けたセッションで散らかった話題を棚卸しする。compaction より前を含むログを Sonnet のサブエージェントに読ませ、今の話題から遡る順で、いつ何を話し、どこでどう止まったかを示す | Claude Code |
| [`research`](skills/research/SKILL.md) | 調べものをバックグラウンドのエージェントに任せ、一次情報に当たった結果を出典付きの Markdown にまとめさせる。mattpocock/skills の research に、エージェント向けの規則を3つ追加した版（[recommendation.md](recommendation.md#research-を微調整した版)） | Claude Code |
| [`japanese-tech-writing`](skills/japanese-tech-writing/SKILL.md) | 日本語の技術文書の文章規範。k16shikano 氏の gist に微調整を加えた版で、ライセンスは Unlicense（[recommendation.md](recommendation.md#japanese-tech-writing)） | 問わない |
| [`codex-cli`](skills/codex-cli/SKILL.md) | OpenAI Codex CLI（`astra` / `luna` / `sol`）を呼ぶ。effort は `low` が既定で、`--high` / `--max` も指定できる | Cursor |
| [`opencode-go`](skills/opencode-go/SKILL.md) | OpenCode Go を呼ぶ。既定のモデルは `MiMo-V2.6-Flash` | Cursor |
| [`ollama-cli`](skills/ollama-cli/SKILL.md) | ローカルの Ollama CLI からクラウドモデル（`glm-5.3-flash` / `deepseek-v4.1-flash`）を呼ぶ | Cursor |

## 入れ方

### skills CLI で入れる

[skills CLI](https://github.com/vercel-labs/skills) は `skills/` 配下のスキルを見つけ、指定したエージェントのディレクトリに入れる。

```sh
# 一覧から選ぶ
npx skills add penta2himajin/skills -g

# 名前を指定する
npx skills add penta2himajin/skills --skill save --skill antigravity-cli -g -a claude-code
```

### Claude Code のプラグインとして入れる

`antigravity-cli`、`save`、`converge`、`research`、`japanese-tech-writing` の5つを、1つのプラグインとしてまとめて入れる。

```sh
claude plugin marketplace add penta2himajin/skills
claude plugin install penta2himajin-skills@penta2himajin-skills
```

### Cursor に入れる

clone したうえで、スキルのディレクトリを Cursor の Agent Store の `skills/` か、プロジェクトの `.cursor/skills/` にリンクする。

```sh
git clone https://github.com/penta2himajin/skills.git ~/skills
mkdir -p .cursor/skills
ln -s ~/skills/skills/codex-cli .cursor/skills/codex-cli
```

Cursor 用の3つのスキルは、スクリプトを直接実行しても使える。

```sh
~/skills/skills/codex-cli/scripts/run.sh --model astra -- "PROMPT"
```

## スキルごとの前提条件

- **antigravity-cli**: Antigravity CLI（`agy`）とそのログイン
- **save**: 下の「save のフック」にあるフックとステータスラインの設定。`jq`、`python3`、`git`
- **converge**: `python3`。Claude Code のセッションログ（`~/.claude/projects/` の下）を読む
- **codex-cli**: ChatGPT デスクトップ版か Codex CLI と、ChatGPT のログイン
- **opencode-go**: OpenCode CLI と OpenCode Go の認証
- **ollama-cli**: Ollama と、クラウドモデル用の `ollama signin`

## save のフック

`save` は、記録を書き出してコミットする部分だけならスキル単体で動く。記録の読み戻しと compaction の要約の誘導には、`~/.claude/settings.json` に次のフックを追加する。パスは `~/.claude/skills/save` に入れた場合の例である。

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "startup|resume|clear|compact",
        "hooks": [
          { "type": "command", "command": "sh \"$HOME/.claude/skills/save/scripts/restore.sh\"", "timeout": 10 }
        ]
      }
    ],
    "PreCompact": [
      {
        "matcher": "auto|manual",
        "hooks": [
          { "type": "command", "command": "sh \"$HOME/.claude/skills/save/scripts/precompact.sh\"", "timeout": 10 }
        ]
      }
    ],
    "UserPromptSubmit": [
      {
        "hooks": [
          { "type": "command", "command": "sh \"$HOME/.claude/skills/save/scripts/nudge.sh\"", "timeout": 5 }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "sh \"$HOME/.claude/skills/save/scripts/guard.sh\"", "timeout": 5 }
        ]
      }
    ]
  }
}
```

- `restore.sh` は、compact では同じセッションの記録を、startup・resume・clear では直前の `/save` の記録を一度だけ注入する。後者は記録が 24 時間より古ければ注入しない。
- `precompact.sh` は、save の書き方の規則と記録の構成を compaction の要約への追加指示として出力する。PreCompact フックの標準出力が要約の指示に追加されるのは文書化されていない挙動で、Claude Code 2.1.308 で確かめた。挙動がなくなっても、通常の要約に戻るだけである。標準出力があると事前に用意された要約が使われないため、compaction は遅くなる。
- 記録は `~/.claude/projects/<作業ディレクトリ>/save/` に置き、そのディレクトリの git リポジトリにコミットする。リポジトリがなければ作る。`git` が要る。

`nudge.sh` と `guard.sh` は、コンテキスト量がしきい値を超えたセッションを、compaction か `/clear` まで自動保存モードにする。既定のしきい値は auto-compact のウィンドウの 80% で、400K のウィンドウなら 320K になる。この割合は環境変数 `SAVE_NUDGE_PERCENT` で変更できる。環境変数 `SAVE_NUDGE_TOKENS` にトークン数（`300000` か `300k`）を指定すると、割合による指定の代わりにその値がしきい値になる。

- `nudge.sh`（UserPromptSubmit）は、初めてしきい値を超えたターンで `/save` の実行を指示し、以後のターンでは記録の更新とコミットを指示する。どのターンでも、応答の最後に `/compact` か `/clear` を勧めさせる。
- `guard.sh`（Stop）は、そのターンに `finish.sh commit` が実行されていなければ、応答の終了を一度だけ止めて記録の更新を指示する。終了させるときは、`/compact` か `/clear` の実行を促す文をユーザーに表示する。
- 環境変数 `SAVE_SUGGEST_COMPACT` を `0` にすると、`/compact` と `/clear` を勧めなくなる。compaction を auto-compact に任せ、記録の更新だけを続けたい場合に使う。`guard.sh` は記録の更新に失敗したときだけメッセージを表示し、ステータスラインは `⚠ /compact or /clear` の代わりに `autosave` と表示する。
- モードの状態は `~/.claude/save/.over-<セッション ID>` に置く。compaction では `restore.sh` がこれを削除する。`/clear` ではセッション ID が変わるので、新しいセッションは自動保存モードにならない。
- auto-compact の後は、`restore.sh` が記録の先頭に、圧縮の直前にしていた作業を止まらずに続けるよう指示を追加する。compaction の契機（auto か manual）は、`precompact.sh` が `~/.claude/save/.compact-<セッション ID>` に残す。

auto-compact のウィンドウは、compaction が起きるまでに使えるトークン数で、`window.sh` が Claude Code と同じ優先順位で求める。環境変数 `CLAUDE_CODE_AUTO_COMPACT_WINDOW`、設定ファイルの `modelSettings.<モデル>.autoCompactWindow`（`/autocompact` が保存する値）、`autoCompactWindow` の順に参照し、どれもなければ既定の `auto` とみなす。Claude Code 2.1.334 から、1M のモデルの `auto` は 400K である。ステータスラインの `used_percentage` はモデルのウィンドウ（1M）に対する割合なので、判定には使わない。400K のウィンドウでは、`used_percentage` が 40% に達する前に compaction が起きる。

`nudge.sh` は、コンテキスト量、モデルのウィンドウ、モデル ID を `~/.claude/statusline/ctx/<セッション ID>.json` から読む。このファイルは、save に同梱のステータスライン（`statusline.sh`）が書き出す。`~/.claude/settings.json` に次の設定を追加する。

```json
{
  "statusLine": { "type": "command", "command": "sh \"$HOME/.claude/skills/save/scripts/statusline.sh\"" }
}
```

このステータスラインは、ディレクトリとブランチ、モデル、コンテキスト量、レート制限、記録の最終更新時刻を1行で表示する。コンテキスト量は auto-compact のウィンドウに対する値で、`ctx 225K/400K (56%)` のように表示する。60% から黄、`SAVE_NUDGE_PERCENT`（既定 80%）から赤で表示する。レート制限は 5 時間と週の使用率とリセットまでの時間を `5h 42% (2h01m) / wk 61% (3d)` のように表示し、75% から黄、90% から赤で表示する。自動保存モードの間は、末尾に `⚠ /compact or /clear` を追加する。

```text
~/repos/skills (master) | Opus 5.5 (high) | ctx 225K/400K (56%) | 5h 42% (2h01m) / wk 61% (3d) | last saved: 12m ago
```

ディレクトリは、ホームディレクトリの部分を `~` に置き換えたパスで表示する。環境変数 `SAVE_STATUSLINE_SHORTENED` を `1` にすると、ディレクトリ名だけを表示する（`skills (master)`）。設定の `env` に追加するか、`statusLine` のコマンドで指定する。

```json
{
  "statusLine": { "type": "command", "command": "SAVE_STATUSLINE_SHORTENED=1 sh \"$HOME/.claude/skills/save/scripts/statusline.sh\"" }
}
```

自分のステータスラインを使い続けたい場合は、そのスクリプトから `statusline.sh` に入力の JSON を渡して、表示を任せる。あるいは、自分のスクリプトで同じ形式の `ctx/<セッション ID>.json`（`tokens`、`size`、`model`、`cwd` のキーを含む JSON）を書き出してもよい。

## 設定の例

- [examples/AGENTS.example.md](examples/AGENTS.example.md): i-have-adhd と japanese-tech-writing を併用するときの、エージェントに共通の AGENTS.md と Claude Code 用の `~/.claude/CLAUDE.md`。返答の構成と文の書き方で、従うスキルを分ける。返答の言語、作業の進め方、調べものの規則も含む。エージェントごとの置き場所と import 記法の対応は [docs/agents-md.md](docs/agents-md.md) にまとめてある

## ライセンス

[MIT](LICENSE)。ただし `skills/research` は Matt Pocock の著作権表示を含む MIT で、[ディレクトリ内の LICENSE](skills/research/LICENSE) に従う。`skills/japanese-tech-writing` は Unlicense で、[ディレクトリ内の LICENSE](skills/japanese-tech-writing/LICENSE) に従う。
