#!/bin/sh
# auto-compact のウィンドウ（compaction が起きるまでに使えるトークン数）を求めて出力する。
# 使い方: window.sh <モデル ID> <モデルのコンテキストウィンドウ> [プロジェクトのディレクトリ]
# 優先順位は Claude Code の文書（model-config の「Set the auto-compact window」）に合わせる。
#   1. 環境変数 CLAUDE_CODE_AUTO_COMPACT_WINDOW（接尾辞なしはトークン数、k と M の接尾辞も受け付ける）
#   2. 設定ファイルの modelSettings.<モデル>.autoCompactWindow、次に autoCompactWindow
#      （.claude/settings.local.json、.claude/settings.json、~/.claude/settings.json の順に探す）
#   3. どれもなければ "auto": 1M のモデルでは 400K（Claude Code 2.1.334 で変更）、それ以外はモデルのウィンドウ
# 値は 100K 以上、モデルのウィンドウ以下に収める。
model=${1:-} size=${2:-} proj=${3:-}
case "$size" in ''|*[!0-9]*) size=1000000 ;; esac

tokens() { # 200000、200k、1M、"auto" を解釈する。解釈できなければ空
  case "$1" in
    *[kK]) n=${1%?}; m=1000 ;;
    *M) n=${1%?}; m=1000000 ;;
    *) n=$1; m=1 ;;
  esac
  case "$n" in ''|*[!0-9]*) return ;; esac
  echo $((n * m))
}

w=
[ -n "${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}" ] && w=$(tokens "$CLAUDE_CODE_AUTO_COMPACT_WINDOW")
if [ -z "$w" ]; then
  for f in ${proj:+"$proj/.claude/settings.local.json" "$proj/.claude/settings.json"} "$HOME/.claude/settings.json"; do
    [ -f "$f" ] || continue
    v=$(jq -r --arg m "$model" '(.modelSettings[$m].autoCompactWindow // .autoCompactWindow) // empty | tostring' "$f" 2>/dev/null)
    [ -n "$v" ] || continue
    [ "$v" = auto ] && break
    w=$(tokens "$v")
    [ -n "$w" ] && break
  done
fi
if [ -z "$w" ]; then
  if [ "$size" -ge 1000000 ]; then w=400000; else w=$size; fi
fi
[ "$w" -lt 100000 ] && w=100000
[ "$w" -gt "$size" ] && w=$size
echo "$w"
