#!/bin/sh
# Antigravity CLI (agy) 用のステータスライン。
# /statusline <このスクリプトのパス> または ~/.gemini/antigravity-cli/settings.json の statusLine に指定する。
# ディレクトリとブランチ、モデル、コンテキスト量、クォータ（5時間枠・週次枠など）を1行で表示する。
payload=$(cat)
[ -n "$payload" ] || exit 0

esc=$(printf '\033')
# c <SGR番号> <文字列>: 文字列にANSIカラーを付ける。
c() { printf '%s[%sm%s%s[0m' "$esc" "$1" "$2" "$esc"; }
# level <割合> <黄のしきい値> <赤のしきい値>: 割合に応じた色番号（緑・黄・赤）を返す。
level() { if [ "$1" -ge "$3" ]; then echo 31; elif [ "$1" -ge "$2" ]; then echo 33; else echo 32; fi; }

eval "$(printf '%s' "$payload" | jq -r '
  def pct_round(x): ((x | tonumber) + 0.5 | floor);
  def clamp_pct(x): if x < 0 then 0 elif x > 100 then 100 else x end;
  def bucket_rank(k):
    if (k | test("5h")) then 0
    elif (k | test("weekly")) then 1
    else 2 end;
  def bucket_label(k):
    if k == "gemini-5h" then "5h"
    elif k == "gemini-weekly" then "wk"
    else (k | sub("-weekly$"; "-wk")) end;

  (.workspace.current_dir // .cwd // "") as $cwd |
  (.vcs.branch // "") as $vcs_branch |
  (.model.display_name // .model.id // "") as $model |
  (.model.effort // .effort.level // "") as $effort |
  (.context_window.context_window_size // 0) as $ctx_size |
  (.context_window.used_percentage) as $ctx_pct_raw |
  (if $ctx_pct_raw != null then clamp_pct(pct_round($ctx_pct_raw)) else "" end) as $ctx_pct |
  (if ($ctx_pct_raw != null and $ctx_size > 0) then (($ctx_pct_raw * $ctx_size / 100000) + 0.5 | floor) else "" end) as $ctx_used_k |
  (if $ctx_size > 0 then ($ctx_size / 1000 | floor) else "" end) as $ctx_size_k |
  ([
    (.quota // {} | to_entries[]
      | select((.key | startswith("3p-") | not) and (.value | type) == "object" and (.value.disabled // false) != true and .value.remaining_fraction != null)
      | . as $e
      | (clamp_pct(pct_round((1 - $e.value.remaining_fraction) * 100))) as $u
      | (
          if $e.value.reset_in_seconds != null then ($e.value.reset_in_seconds | floor)
          elif ($e.value.reset_time // "") != "" then ((($e.value.reset_time | fromdateiso8601) - now) | floor)
          else -1 end
        ) as $rem
      | {rank: bucket_rank($e.key), key: $e.key, label: bucket_label($e.key), used: $u, rem: $rem}
    )
  ] | sort_by(.rank, .key) | map("\(.label)|\(.used)|\(.rem)") | join("\n")) as $quota_rows |

  @sh "cwd=\($cwd) vcs_branch=\($vcs_branch) model=\($model) effort=\($effort) ctx_pct=\($ctx_pct) ctx_used_k=\($ctx_used_k) ctx_size_k=\($ctx_size_k) quota_rows=\($quota_rows)"
' 2>/dev/null)" || exit 0

out=
if [ -n "${cwd:-}" ]; then
  case "$cwd" in
    "$HOME"|"$HOME"/*) shown="~${cwd#"$HOME"}" ;;
    *) shown=$cwd ;;
  esac
  out="$(c 34 "$shown")"
  branch=$(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null)
  [ -n "$branch" ] || branch=${vcs_branch:-}
  [ -n "$branch" ] && out="$out $(c 33 "($branch)")"
  out="$out | "
fi

out="$out$(c 36 "${model:-?}")"
if [ -n "${effort:-}" ]; then
  model_lc=$(printf '%s' "$model" | tr '[:upper:]' '[:lower:]')
  effort_lc=$(printf '%s' "$effort" | tr '[:upper:]' '[:lower:]')
  case "$model_lc" in
    *"($effort_lc)"*) ;;
    *) out="$out $(c 2 "($effort)")" ;;
  esac
fi

red=${AGY_CTX_RED_PERCENT:-80}
if [ -n "${ctx_pct:-}" ]; then
  if [ -n "${ctx_used_k:-}" ] && [ -n "${ctx_size_k:-}" ]; then
    out="$out | $(c "$(level "$ctx_pct" 60 "$red")" "ctx ${ctx_used_k}K/${ctx_size_k}K ($ctx_pct%)")"
  else
    out="$out | $(c "$(level "$ctx_pct" 60 "$red")" "ctx $ctx_pct%")"
  fi
elif [ -n "${ctx_size_k:-}" ]; then
  out="$out | $(c 32 "ctx 0K/${ctx_size_k}K (0%)")"
fi

if [ -n "${quota_rows:-}" ]; then
  lim=
  while IFS='|' read -r label u rem; do
    [ -n "$label" ] || continue
    left=
    case "$rem" in
      ''|*[!0-9]*) ;;
      *)
        if [ "$rem" -gt 0 ]; then
          if [ "$rem" -lt 3600 ]; then
            left=" ($((rem / 60))m)"
          elif [ "$rem" -lt 86400 ]; then
            left=" ($((rem / 3600))h$(printf '%02d' $((rem % 3600 / 60)))m)"
          else
            left=" ($(( (rem + 86399) / 86400 ))d)"
          fi
        fi
        ;;
    esac
    lim="${lim:+$lim / }$(c "$(level "$u" 75 90)" "$label $u%$left")"
  done <<EOF
$quota_rows
EOF
  [ -n "$lim" ] && out="$out | $lim"
fi

printf '%s\n' "$out"
