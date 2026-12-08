#!/bin/sh
# Claude Code のステータスライン。設定の statusLine に指定する。
# ディレクトリとブランチ、モデル、コンテキスト量、レート制限、記録の最終更新時刻を1行で表示する。
# あわせて、nudge.sh が読むコンテキスト量のファイル（~/.claude/statusline/ctx/<セッション ID>.json）を書き出す。
payload=$(cat)
dir=$(dirname "$0")

get() { printf '%s' "$payload" | jq -r "$1 // empty" 2>/dev/null; }
esc=$(printf '\033')
# c <SGR の番号> <文字列>: 文字列に色をつける。
c() { printf '%s[%sm%s%s[0m' "$esc" "$1" "$2" "$esc"; }
# level <割合> <黄のしきい値> <赤のしきい値>: 割合に応じた色（緑、黄、赤）の番号を出力する。
level() { if [ "$1" -ge "$3" ]; then echo 31; elif [ "$1" -ge "$2" ]; then echo 33; else echo 32; fi; }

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

out=
if [ -n "$cwd" ]; then
  # 既定ではホームディレクトリの部分を ~ に置き換えたパスを表示し、SAVE_STATUSLINE_SHORTENED=1 ならディレクトリ名だけを表示する。
  case "${SAVE_STATUSLINE_SHORTENED:-}:$cwd" in
    1:*) shown=$(basename "$cwd") ;;
    *:"$HOME"|*:"$HOME"/*) shown="~${cwd#"$HOME"}" ;;
    *) shown=$cwd ;;
  esac
  out="$(c 34 "$shown")"
  branch=$(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null)
  [ -n "$branch" ] && out="$out $(c 33 "($branch)")"
  out="$out | "
fi
out="$out$(c 36 "${model:-?}")"
[ -n "$effort" ] && out="$out $(c 2 "($effort)")"
# ctx は、nudge.sh が自動保存モードに入る割合で赤にする。
red=${SAVE_NUDGE_PERCENT:-80}
if [ -n "$tokens" ]; then
  # 割合は auto-compact のウィンドウに対する値。used_percentage はモデルのウィンドウ（1M）に対する値なので使わない。
  window=$(sh "$dir/window.sh" "$(get '.model.id')" "$(get '.context_window.context_window_size')" "$cwd" 2>/dev/null)
  case "$window" in
    ''|*[!0-9]*|0) out="$out | ctx $((tokens / 1000))K" ;;
    *)
      p=$((tokens * 100 / window))
      out="$out | $(c "$(level "$p" 60 "$red")" "ctx $((tokens / 1000))K/$((window / 1000))K ($p%)")"
      ;;
  esac
elif [ -n "$pct" ]; then
  p=$(printf '%.0f' "$pct")
  out="$out | $(c "$(level "$p" 60 "$red")" "ctx $p%")"
fi

# レート制限の使用率とリセットまでの時間。入力に rate_limits があるときだけ表示する。
now=$(date +%s)
lim=
for k in five_hour:5h seven_day:wk; do
  key=${k%%:*} label=${k#*:}
  p=$(get ".rate_limits.$key.used_percentage")
  [ -n "$p" ] || continue
  p=$(printf '%.0f' "$p")
  r=$(get ".rate_limits.$key.resets_at")
  left=
  case "$r" in
    ''|*[!0-9]*) ;;
    *)
      r=$((r - now)); [ "$r" -lt 0 ] && r=0
      if [ "$key" = five_hour ]; then
        if [ "$r" -lt 3600 ]; then left=" ($((r / 60))m)"
        else left=" ($((r / 3600))h$(printf '%02d' $((r % 3600 / 60)))m)"
        fi
      else
        if [ "$r" -lt 86400 ]; then left=" ($(( (r + 3599) / 3600 ))h)"
        else left=" ($(( (r + 86399) / 86400 ))d)"
        fi
      fi
      ;;
  esac
  lim="${lim:+$lim / }$(c "$(level "$p" 75 90)" "$label $p%$left")"
done
[ -n "$lim" ] && out="$out | $lim"

# 記録ファイルの更新時刻。stat の書式は Linux（-c %Y）と macOS（-f %m）で異なる。
# GNU の stat では -f がファイルシステムの情報を出力するので、-c を先に試す。
transcript=$(get '.transcript_path')
save="$(dirname "${transcript:-.}")/save/$sid.md"
mtime=
if [ -n "$sid" ] && [ -n "$transcript" ] && [ -f "$save" ]; then
  mtime=$(stat -c %Y "$save" 2>/dev/null || stat -f %m "$save" 2>/dev/null)
fi
case "$mtime" in
  ''|*[!0-9]*) out="$out | $(c 2 "last saved: never")" ;;
  *)
    age=$(( $(date +%s) - mtime ))
    if [ "$age" -lt 60 ]; then ago="just now"
    elif [ "$age" -lt 3600 ]; then ago="$((age / 60))m ago"
    elif [ "$age" -lt 86400 ]; then ago="$((age / 3600))h$((age % 3600 / 60))m ago"
    else ago="$((age / 86400))d$((age % 86400 / 3600))h ago"
    fi
    out="$out | $(c 2 "last saved: $ago")"
    ;;
esac
# 自動保存モード（nudge.sh）の間は、/compact か /clear を促す。SAVE_SUGGEST_COMPACT=0 なら、モードに入っていることだけを示す。
if [ -n "$sid" ] && [ -f "$HOME/.claude/save/.over-$sid" ]; then
  if [ "${SAVE_SUGGEST_COMPACT:-1}" = 0 ]; then out="$out | $(c 33 "autosave")"
  else out="$out | $(c 31 "⚠ /compact or /clear")"
  fi
fi

printf '%s\n' "$out"
