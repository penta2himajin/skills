#!/bin/sh
# UserPromptSubmit フック。コンテキスト量がしきい値を超えたら、
# そのセッションを自動保存モードにし、compaction か /clear まで毎ターン、記録の更新と /compact・/clear の推奨を指示する。
# コンテキスト量、モデルのウィンドウ、モデル ID は、ステータスラインが ~/.claude/statusline/ctx/<セッション ID>.json に書く。
# ウィンドウは window.sh が設定から求める。statusline の used_percentage はモデルのウィンドウ（1M）に対する割合なので使わない。
# モードはフラグファイル .over-<セッション ID> で表す。compaction では restore.sh が消し、/clear ではセッション ID が変わる。
# ターンの開始時刻を .turn-<セッション ID> に残し、guard.sh（Stop）が記録の更新漏れの判定に使う。
# しきい値は SAVE_NUDGE_TOKENS（トークン数。300000、300k のように書く）があればそれ、なければ
# auto-compact のウィンドウの SAVE_NUDGE_PERCENT %（既定 80%。400K のウィンドウなら 320K）とする。
# SAVE_SUGGEST_COMPACT=0 なら、/compact・/clear を勧めさせず、記録の更新だけを指示する（compaction は auto-compact に任せる）。
percent=${SAVE_NUDGE_PERCENT:-80}
sid=$(jq -r '.session_id // empty' 2>/dev/null)
[ -n "$sid" ] || exit 0
dir="$HOME/.claude/save"
over="$dir/.over-$sid"
ctx="$HOME/.claude/statusline/ctx/$sid.json"
tokens= window=
if [ -f "$ctx" ]; then
  eval "$(jq -r '@sh "tokens=\(.tokens // "") size=\(.size // "") model=\(.model // "") cwd=\(.cwd // "")"' "$ctx" 2>/dev/null)"
  case "$tokens" in ''|*[!0-9]*) tokens= ;; esac
  [ -n "$tokens" ] && window=$(sh "$(dirname "$0")/window.sh" "$model" "$size" "$cwd")
fi
limit=
if [ -n "$window" ]; then
  case "${SAVE_NUDGE_TOKENS:-}" in
    *[kK]) limit=${SAVE_NUDGE_TOKENS%?}000 ;;
    *) limit=${SAVE_NUDGE_TOKENS:-} ;;
  esac
  case "$limit" in ''|*[!0-9]*) limit=$((window * percent / 100)) ;; esac
fi
if [ ! -f "$over" ]; then
  [ -n "$tokens" ] && [ -n "$limit" ] && [ "$tokens" -ge "$limit" ] || exit 0
  mkdir -p "$dir" && : >"$over"
  first=1
fi
: >"$dir/.turn-$sid"
if [ -n "$tokens" ] && [ -n "$window" ]; then
  state="コンテキストは約$((tokens / 1000))Kトークンで、auto-compact のウィンドウ（$((window / 1000))K）の$((tokens * 100 / window))%"
else
  state="コンテキスト量は不明"
fi
printf '%s\n' "$state" >"$over"
if [ -n "${first:-}" ]; then
  msg="${state}に達し、しきい値（$((limit / 1000))K）を超えた。このセッションは compaction か /clear まで自動保存モードになる。このターンでは、ユーザーの依頼に答えたうえで、save スキルを起動して記録を書き、手順 5 のコミットまで行う。"
else
  msg="自動保存モード（${state}）。このターンの作業を終えたら、save スキルの「書き出しの手順」の 1、3〜5 に従い、記録を Edit で更新してコミットする。記録に直すことがなくても、手順 5 のコミットは実行する。"
fi
if [ "${SAVE_SUGGEST_COMPACT:-1}" = 0 ]; then
  msg="${msg}手順 6 の2行の返答は使わず、/compact や /clear も勧めない。compaction は auto-compact に任せる。"
else
  msg="${msg}応答の最後に、/compact か /clear の実行を勧める一行を書く。手順 6 の2行の返答は使わない。"
fi
jq -n --arg msg "$msg" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$msg}}'
