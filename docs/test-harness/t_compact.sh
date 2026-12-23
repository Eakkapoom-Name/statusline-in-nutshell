#!/usr/bin/env bash
# The auto-compact window on the context segment: which limit wins (the
# CLAUDE_CODE_AUTO_COMPACT_WINDOW env var, then the user, project and local
# settings scopes), which value forms count, and the recomputed total,
# percent and bar. With no explicit window the row must stay byte for byte
# what it was.
REPO="$1"; export HOME="$2"
BIN="$HOME/.claude/nutshell/bin"; PROJ="$HOME/proj"
mkdir -p "$BIN" "$HOME/.claude/nutshell/state" "$HOME/.claude/nutshell/locks" "$PROJ/.claude"
for f in nutshell-lib.sh statusline.sh; do cp "$REPO/skills/nutshell-setup/scripts/$f" "$BIN/$f"; done
cfg() {
  printf '{"model":true,"cost":false,"session":false,"workspace":false,"emoji":false,"mode":"%s","disabled":false}\n' \
    "$1" > "$HOME/.claude/nutshell/config.json"
}
cfg detail
unset CLAUDE_CODE_AUTO_COMPACT_WINDOW

pass=0; fail=0
ok(){ pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad(){ fail=$((fail+1)); printf 'FAIL %s: %s\n' "$1" "$2"; }
eq(){ [ "$2" = "$3" ] && ok "$1" || bad "$1" "got [$2] want [$3]"; }

# scopes <user> <project> <local>: settings.json bodies, "" for no file.
scopes() {
  rm -f "$HOME/.claude/settings.json" "$PROJ/.claude/settings.json" "$PROJ/.claude/settings.local.json"
  [ -n "$1" ] && printf '%s\n' "$1" > "$HOME/.claude/settings.json"
  [ -n "$2" ] && printf '%s\n' "$2" > "$PROJ/.claude/settings.json"
  [ -n "$3" ] && printf '%s\n' "$3" > "$PROJ/.claude/settings.local.json"
  return 0
}
per() { printf '{"modelSettings":{"%s":{"autoCompactWindow":%s}}}' "$1" "$2"; }
# pay <model id> <total_input_tokens>, on a 1M window at 25% used.
pay() {
  printf '{"session_id":"s1","model":{"id":"%s","display_name":"Opus 5.5"},"workspace":{"current_dir":"%s","project_dir":"%s"},"context_window":{"total_input_tokens":%s,"context_window_size":1000000,"used_percentage":25}}' \
    "$1" "$PROJ" "$PROJ" "$2"
}
run() { printf '%s' "$1" | bash "$BIN/statusline.sh" 2>&1 | head -1 | sed 's/\x1b\[[0-9;]*m//g'; }
ctx() { run "$1" | sed -n 's/.*context: //p'; }
P=$(pay 'claude-opus-5-5[1m]' 250000)
FULL='250.0k/1.0m tokens [███░░░░░░░] 25% used'
SIXH='250.0k/600.0k tokens [████░░░░░░] 42% used'

scopes "" "" ""
eq "no setting leaves the payload window"       "$(ctx "$P")" "$FULL"
scopes "$(per claude-opus-5-5 600000)" "" ""
eq "a per-model window replaces the total"      "$(ctx "$P")" "$SIXH"
scopes "$(per claude-opus-5-5 '"auto"')" "" ""
eq "auto is no explicit window"                 "$(ctx "$P")" "$FULL"
scopes "$(per claude-opus-5-5 99999)" "" ""
eq "a window below 100000 is ignored"           "$(ctx "$P")" "$FULL"
scopes "$(per claude-opus-5-5 '"600k"')" "" ""
eq "a shorthand string in settings is ignored"  "$(ctx "$P")" "$FULL"
scopes "$(per claude-sonnet-5 600000)" "" ""
eq "another model's window does not apply"      "$(ctx "$P")" "$FULL"
scopes "$(per claude-opus-5-5 2000000)" "" ""
eq "the window is capped at the model window"   "$(ctx "$P")" "$FULL"
scopes "$(per claude-opus-5-5 600000)" "" ""
eq "a dated model id matches"   "$(ctx "$(pay claude-opus-5-5-20261001 250000)")" "$SIXH"
eq "a Bedrock model id matches" "$(ctx "$(pay 'us.anthropic.claude-opus-5-5-v1:0' 250000)")" "$SIXH"
eq "used past the window caps at 100%" "$(ctx "$(pay claude-opus-5-5 700000)")" \
  '700.0k/600.0k tokens [██████████] 100% used'
eq "a fresh session shows 0%" "$(ctx "$(pay claude-opus-5-5 0)")" \
  '0/600.0k tokens [░░░░░░░░░░] 0% used'
# jq splits "" into [], so an id-less payload once broke the whole row.
scopes '{"autoCompactWindow":400000}' "" ""
eq "a payload with no model id takes the default window" \
  "$(ctx "$(pay claude-opus-5-5 250000 | sed 's/"id":"claude-opus-5-5",//')")" \
  '250.0k/400.0k tokens [██████░░░░] 63% used'

# The scope fold, in the order Claude Code reads them.
scopes "$(per claude-opus-5-5 600000)" "$(per claude-opus-5-5 300000)" ""
eq "project beats user" "$(ctx "$P")" '250.0k/300.0k tokens [████████░░] 83% used'
scopes "$(per claude-opus-5-5 600000)" "$(per claude-opus-5-5 300000)" "$(per claude-opus-5-5 '"auto"')"
eq "a local auto beats a project window" "$(ctx "$P")" "$FULL"
scopes "$(per claude-opus-5-5 600000)" '{"autoCompactWindow":400000}' ""
eq "a top-level window drops per-model entries below it" "$(ctx "$P")" \
  '250.0k/400.0k tokens [██████░░░░] 63% used'
scopes "" '{"autoCompactWindow":400000}' "$(per 'claude-opus-5-5[1m]' 500000)"
eq "a per-model entry above beats a top-level default" "$(ctx "$P")" \
  '250.0k/500.0k tokens [█████░░░░░] 50% used'
scopes "" "" '{"modelSettings":{"claude-opus-5-5[1m]":{"autoCompactWindow":500000},"claude-opus-5-5":{"autoCompactWindow":700000}}}'
eq "within a scope the exact key wins" "$(ctx "$P")" \
  '250.0k/700.0k tokens [████░░░░░░] 36% used'

# The env var wins over every scope, and only when it parses.
scopes "$(per claude-opus-5-5 600000)" "" ""
eq "env beats settings" "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=300k ctx "$P")" \
  '250.0k/300.0k tokens [████████░░] 83% used'
eq "an unusable env falls through" "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=xyz ctx "$P")" "$SIXH"
scopes "" "" ""
for v in 600k 0.6M 6e5 600,000 600_000 ' 600000 '; do
  eq "env form [$v]" "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW="$v" ctx "$P")" "$SIXH"
done
# Below the 100000 minimum, Claude Code raises an env value to it but
# drops a settings value, so the two sources part ways here.
MIN='250.0k/100.0k tokens [██████████] 100% used'
eq "env 600 is tokens raised to the minimum, not 600k" "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=600 ctx "$P")" "$MIN"
eq "env 99999 is raised to the minimum" "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=99999 ctx "$P")" "$MIN"
eq "env 50k is raised to the minimum"   "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=50k ctx "$P")" "$MIN"
eq "env under 1 is unusable"            "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=0.5 ctx "$P")" "$FULL"
scopes '{"autoCompactWindow":99999}' "" ""
eq "a top-level window below 100000 is ignored" "$(ctx "$P")" "$FULL"
scopes '{"autoCompactWindow":400000}' "" "$(per claude-opus-5-5 99999)"
eq "a low per-model entry is skipped, not a mask" "$(ctx "$P")" \
  '250.0k/400.0k tokens [██████░░░░] 63% used'

# The simple layout shows the counts only.
cfg simple
scopes "$(per claude-opus-5-5 600000)" "" ""
eq "the simple row counts against the window" "$(run "$P" | sed -n 's/.*ctx: \([^ ]*\).*/\1/p')" '250.0k/600.0k'
cfg detail

# Auto 400K default on current native 1M models, percentage check, and raised windows.
pay_pct() {
  printf '{"session_id":"s1","model":{"id":"%s","display_name":"Model"},"workspace":{"current_dir":"%s","project_dir":"%s"},"context_window":{"total_input_tokens":%s,"context_window_size":%s,"used_percentage":%s}}' \
    "$1" "$PROJ" "$PROJ" "$2" "$3" "$4"
}
FOURH='250.0k/400.0k tokens [██████░░░░] 63% used'
FRESH_400K='0/400.0k tokens [░░░░░░░░░░] 0% used'
FRESH_1M='0/1.0m tokens [░░░░░░░░░░] 0% used'

scopes "" "" ""
eq "auto 400k: no setting on opus 5.5 early session" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 0 1000000 null)")" "$FRESH_400K"
scopes "$(per claude-opus-5-5 '"auto"')" "" ""
eq "auto 400k: explicit auto on opus 5.5 early session" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 0 1000000 null)")" "$FRESH_400K"
scopes "" "" ""
for mid in claude-opus-4-7 claude-sonnet-5 claude-sonnet-5-1 claude-haiku-5-5 claude-fable-5 \
           claude-opus-4-7-20261001 'us.anthropic.claude-sonnet-5-v1:0'; do
  eq "auto 400k: eligible model [$mid]" \
    "$(ctx "$(pay_pct "$mid" 0 1000000 null)")" "$FRESH_400K"
done
eq "auto 400k: percentage matching 400k (round)" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 250000 1000000 63)")" "$FOURH"
eq "auto 400k: percentage matching 400k (floor)" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 250000 1000000 62)")" "$FOURH"
cfg simple
eq "auto 400k: simple row shows 400k" \
  "$(run "$(pay_pct 'claude-opus-5-5[1m]' 250000 1000000 63)" | sed -n 's/.*ctx: \([^ ]*\).*/\1/p')" '250.0k/400.0k'
cfg detail
scopes "$(per claude-opus-5-5 600000)" "$(per claude-opus-5-5 300000)" "$(per claude-opus-5-5 '"auto"')"
eq "auto 400k: local auto beats project window and uses 400k" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 250000 1000000 63)")" "$FOURH"

# Ineligible models and 200K windows keep their real window.
scopes "" "" ""
eq "auto 400k: opus 4.6 extended context keeps 1m" \
  "$(ctx "$(pay_pct 'claude-opus-4-6[1m]' 0 1000000 null)")" "$FRESH_1M"
eq "auto 400k: sonnet 4.6 extended context keeps 1m" \
  "$(ctx "$(pay_pct 'claude-sonnet-4-6[1m]' 0 1000000 null)")" "$FRESH_1M"
eq "auto 400k: haiku 4.5 keeps 200k" \
  "$(ctx "$(pay_pct 'claude-haiku-4-5-20251001' 50000 200000 25)")" \
  '50.0k/200.0k tokens [███░░░░░░░] 25% used'
eq "auto 400k: eligible model on 200k window keeps 200k" \
  "$(ctx "$(pay_pct 'claude-sonnet-5' 0 200000 null)")" \
  '0/200.0k tokens [░░░░░░░░░░] 0% used'
eq "auto 400k: unlisted id defaults to 1m when pct cannot decide" \
  "$(ctx "$(pay_pct 'claude-mythos-5' 0 1000000 null)")" "$FRESH_1M"
eq "auto 400k: unlisted id switches to 400k when pct shows 400k" \
  "$(ctx "$(pay_pct 'claude-mythos-5' 250000 1000000 63)")" "$FOURH"
eq "auto 400k: unlisted id keeps 1m when pct shows 1m" \
  "$(ctx "$(pay_pct 'claude-mythos-5' 250000 1000000 25)")" "$FULL"

# Low-token rounding ambiguity and resumed sessions.
eq "auto 400k: early rounded 0% defaults to 400k" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 2000 1000000 0)")" \
  '2.0k/400.0k tokens [░░░░░░░░░░] 1% used'
eq "auto 400k: ambiguous 1% at 4k tokens defaults to 400k" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 4000 1000000 1)")" \
  '4.0k/400.0k tokens [░░░░░░░░░░] 1% used'
eq "auto 400k: ambiguous 1% at 6k tokens defaults to 400k" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 6000 1000000 1)")" \
  '6.0k/400.0k tokens [░░░░░░░░░░] 2% used'
eq "auto 400k: decisive 1% at 10k tokens shows 1m" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 10000 1000000 1)")" \
  '10.0k/1.0m tokens [░░░░░░░░░░] 1% used'
eq "auto 400k: resumed past 400k on 1m shows 1m" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 450000 1000000 45)")" \
  '450.0k/1.0m tokens [█████░░░░░] 45% used'
eq "auto 400k: past 400k at 100% stays on 400k" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 450000 1000000 100)")" \
  '450.0k/400.0k tokens [██████████] 100% used'
eq "auto 400k: 99% near a full 1m window shows 1m" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 990000 1000000 99)")" \
  '990.0k/1.0m tokens [██████████] 99% used'
eq "auto 400k: 99% past 400k is not a 400k window" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 450000 1000000 99)")" \
  '450.0k tokens [██████████] 99% used'

# Raised window (neither 400K nor full window): omit total, keep Claude Code pct.
eq "auto 400k: raised window omits contradicting total in detail" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 250000 1000000 42)")" \
  '250.0k tokens [████░░░░░░] 42% used'
cfg simple
eq "auto 400k: raised window shows used and pct in simple" \
  "$(run "$(pay_pct 'claude-opus-5-5[1m]' 250000 1000000 42)" | sed -n 's/.*ctx: \(.*\)/\1/p')" \
  '250.0k (42%)'
cfg detail
eq "auto 400k: opus 4.6 keeps 1m when pct matches neither window" \
  "$(ctx "$(pay_pct 'claude-opus-4-6[1m]' 250000 1000000 42)")" \
  '250.0k/1.0m tokens [████░░░░░░] 42% used'

# No context_window_size: percent only in detail, no context segment in simple.
NOSIZE=$(pay_pct 'claude-opus-5-5[1m]' 250000 1000000 42 | sed 's/"context_window_size":1000000,//')
eq "no window size shows the percent alone in detail" "$(ctx "$NOSIZE")" '[████░░░░░░] 42% used'
cfg simple
eq "no window size shows no context in simple" "$(run "$NOSIZE")" 'Model'
cfg detail

# Explicit settings and env var still win over auto and used_percentage.
scopes "$(per claude-opus-5-5 1000000)" "" ""
eq "auto 400k: explicit 1m setting beats 400k pct" \
  "$(ctx "$(pay_pct 'claude-opus-5-5[1m]' 250000 1000000 63)")" "$FULL"
scopes "" "" ""
eq "auto 400k: explicit 1m env beats auto 400k default" \
  "$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=1M ctx "$(pay_pct 'claude-opus-5-5[1m]' 0 1000000 null)")" "$FRESH_1M"

printf '\n%s passed, %s failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
