#!/bin/sh
# Stop フック。自動保存モード（nudge.sh が置く .over-<セッション ID>）のセッションで、
# このターンに finish.sh commit が実行されていなければ、応答の終了を一度だけ止めて記録の更新を指示する。
# 終了させるときは、/compact か /clear の実行を促す文をユーザーに表示する。
# SAVE_SUGGEST_COMPACT=0 なら、/compact・/clear を促さない。記録の更新に失敗したときだけメッセージを表示する。
suggest=${SAVE_SUGGEST_COMPACT:-1}
input=$(cat)
sid=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
[ -n "$sid" ] || exit 0
dir="$HOME/.claude/save"
[ -f "$dir/.over-$sid" ] || exit 0
active=$(printf '%s' "$input" | jq -r '.stop_hook_active // false' 2>/dev/null)
stamp="$dir/.stamp-$sid" turn="$dir/.turn-$sid"
if [ "$active" != true ] && { [ ! -f "$stamp" ] || [ "$turn" -nt "$stamp" ]; }; then
  if [ "$suggest" = 0 ]; then
    tail="終えたら、記録を更新したことを一行で書いて終える。/compact や /clear は勧めない。"
  else
    tail="終えたら、/compact か /clear の実行を勧める一行だけを書いて終える。"
  fi
  jq -n --arg r "自動保存モードで、このターンの記録がまだコミットされていない。save スキルの「書き出しの手順」の 1、3〜5 に従い、記録を更新してコミットする（記録がなければ 1〜5）。$tail" '{decision:"block", reason:$r}'
  exit 0
fi
state=$(head -1 "$dir/.over-$sid" 2>/dev/null)
if [ -f "$stamp" ] && [ ! "$turn" -nt "$stamp" ]; then
  [ "$suggest" = 0 ] && exit 0
  saved="記録は保存済みなので、"
elif [ "$suggest" = 0 ]; then
  jq -n --arg m "${state:-コンテキスト量は不明}。記録の更新に失敗している。/save を実行してください。" '{systemMessage:$m}'
  exit 0
else
  saved="記録の更新に失敗している。/save を実行してから、"
fi
jq -n --arg m "${state:-コンテキスト量は不明}。${saved}/compact か /clear を実行してください。" '{systemMessage:$m}'
