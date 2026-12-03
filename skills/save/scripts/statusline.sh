#!/bin/sh
# Claude Code のステータスライン。設定の statusLine に指定する。
# モデル、ディレクトリとブランチ、コンテキスト量、記録の最終更新時刻を1行で表示する。
# あわせて、nudge.sh が読むコンテキスト量のファイル（~/.claude/statusline/ctx/<セッション ID>.json）を書き出す。
payload=$(cat)
dir=$(dirname "$0")

get() { printf '%s' "$payload" | jq -r "$1 // empty" 2>/dev/null; }

model=$(get '.model.display_name')
cwd=$(get '.workspace.current_dir')
[ -n "$cwd" ] || cwd=$(get '.cwd')
sid=$(get '.session_id')
pct=$(get '.context_window.used_percentage')
tokens=$(get '.context_window.current_usage | (.input_tokens + .cache_creation_input_tokens + .cache_read_input_tokens)')
# コンテキスト量、モデルのウィンドウ、モデル ID、作業ディレクトリ。nudge.sh が auto-compact のウィンドウに対する割合の判定に使う。
if [ -n "$sid" ] && [ -n "$tokens" ]; then
  ctx="$HOME/.claude/statusline/ctx"
  mkdir -p "$ctx" && printf '%s' "$payload" | jq -c --argjson t "$tokens" \
    '{tokens: $t, size: .context_window.context_window_size, model: .model.id, cwd: (.workspace.project_dir // .workspace.current_dir // .cwd)}' \
    >"$ctx/$sid.json" 2>/dev/null
fi

effort=$(get '.effort.level')

out="${model:-?}"
[ -n "$effort" ] && out="$out ($effort)"
if [ -n "$cwd" ]; then
  out="$out | $(basename "$cwd")"
  branch=$(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null)
  [ -n "$branch" ] && out="$out ($branch)"
fi
if [ -n "$tokens" ]; then
  # 割合は auto-compact のウィンドウに対する値。used_percentage はモデルのウィンドウ（1M）に対する値なので使わない。
  window=$(sh "$dir/window.sh" "$(get '.model.id')" "$(get '.context_window.context_window_size')" "$cwd" 2>/dev/null)
  case "$window" in
    ''|*[!0-9]*|0) out="$out | ctx $((tokens / 1000))K" ;;
    *) out="$out | ctx $((tokens / 1000))K/$((window / 1000))K ($((tokens * 100 / window))%)" ;;
  esac
elif [ -n "$pct" ]; then
  out="$out | ctx $(printf '%.0f' "$pct")%"
fi

# 記録ファイルの更新時刻。stat の書式は Linux（-c %Y）と macOS（-f %m）で異なる。
# GNU の stat では -f がファイルシステムの情報を出力するので、-c を先に試す。
transcript=$(get '.transcript_path')
save="$(dirname "${transcript:-.}")/save/$sid.md"
mtime=
if [ -n "$sid" ] && [ -n "$transcript" ] && [ -f "$save" ]; then
  mtime=$(stat -c %Y "$save" 2>/dev/null || stat -f %m "$save" 2>/dev/null)
fi
case "$mtime" in
  ''|*[!0-9]*) out="$out | last saved: never" ;;
  *)
    age=$(( $(date +%s) - mtime ))
    if [ "$age" -lt 60 ]; then ago="just now"
    elif [ "$age" -lt 3600 ]; then ago="$((age / 60))m ago"
    elif [ "$age" -lt 86400 ]; then ago="$((age / 3600))h$((age % 3600 / 60))m ago"
    else ago="$((age / 86400))d$((age % 86400 / 3600))h ago"
    fi
    out="$out | last saved: $ago"
    ;;
esac
# 自動保存モード（nudge.sh）の間は、/compact か /clear を促す。
[ -n "$sid" ] && [ -f "$HOME/.claude/save/.over-$sid" ] && out="$out | ⚠ /compact or /clear"

printf '%s\n' "$out"
