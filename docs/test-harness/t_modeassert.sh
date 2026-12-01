#!/usr/bin/env bash
# Assertions for the simple/detail layout. Display dumps live in t_mode.sh.
REPO="$1"; export HOME="$2"
BIN="$HOME/.claude/nutshell/bin"; ST="$HOME/.claude/nutshell/state"
mkdir -p "$BIN" "$ST" "$HOME/.claude/nutshell/locks"
for f in nutshell-lib.sh statusline.sh statusline-toggle.sh; do cp "$REPO/skills/nutshell-setup/scripts/$f" "$BIN/$f"; done
printf '{"advisorModel":"opus"}\n' > "$HOME/.claude/settings.json"
# The model catalog Claude Code caches, which is where the advisor name
# comes from. Two account files, an old one written before Opus 5.5 existed
# and a current one, plus the marker a failed fetch leaves, which is the
# newest file of them and must never be the one read. The badges file is
# what Claude Code writes beside the current account's catalog: same mtime,
# no model names, and its name sorts first, so a pick made on mtime alone
# read it and lost every entry.
MC="$HOME/.claude/cache/model-catalog"; mkdir -p "$MC"
mcfile() { printf '{"version":2,"fetchedAt":1,"catalog":{"config":{"models":%s}}}\n' "$2" > "$MC/$1"; }
mcfile old-cc.json '[{"id":"claude-opus-5","name":"Opus 5","short_name":"Opus"}]'
mcfile new-cc.json '[{"id":"claude-opus-5","name":"Opus 5","short_name":"Opus"},{"id":"claude-opus-5-5","name":"Opus 5.5","short_name":"Opus"},{"id":"claude-fable-5","name":"Fable 5","short_name":"Fable"},{"id":"claude-fable-5-1","name":"Fable 5.1","short_name":"Fable"},{"id":"claude-fable-5-2","name":"Fable 5.2","short_name":"Fable"},{"id":"claude-haiku-4-5-20251001","name":"Haiku 4.5","short_name":"Haiku"}]'
mcfile new-cc.badges.json '[{"id":"claude-fable-5-2","section":"main"}]'
printf '{"failedAt":1,"failures":1}\n' > "$MC/new-cc.headless-failed.json"
touch -t 202601010000 "$MC/old-cc.json"; touch -t 202609010000 "$MC/new-cc.json"; touch -r "$MC/new-cc.json" "$MC/new-cc.badges.json"; touch -t 202609020000 "$MC/new-cc.headless-failed.json"
# Both stamps are set half a display unit past the value they assert, not
# on it. now+17760 is 4h56m to the second, so the row read "4h56m" for one
# second and "4h55m" ever after, and every exact-string assertion below
# raced the clock: they passed on a fast box and failed on a slow one,
# which on Windows is every run. +30s on the minute-granular window and
# +30m on the hour-granular one buys half a unit of slack either way.
now=$(date +%s); five=$((now+17760+30)); week=$((now+349200+1800))
printf '{"sessions":{"s1":{"subscription_type":"max","updated_at":%s,"sig":1}}}\n' "$now" > "$ST/auth_cache.json"
printf '{"five_hour":{"used_percentage":42,"resets_at":%s},"seven_day":{"used_percentage":67,"resets_at":%s},"seen":{"plan":"max","windows":["five_hour","seven_day"]},"sessions":{"s1":{"sig":1,"at":%s}},"measured_at":%s}\n' "$five" "$week" "$now" "$now" > "$ST/shared_rate_limit_cache.json"
D="$HOME/work/statusline-in-nutshell"; mkdir -p "$D/.git" "$D/skills/deep"; printf 'ref: refs/heads/main\n' > "$D/.git/HEAD"
P='{"session_id":"s1","model":{"display_name":"Opus 5"},"effort":{"level":"high"},"context_window":{"used_percentage":37,"total_input_tokens":51800,"context_window_size":200000},"workspace":{"current_dir":"'"$D"'","repo":{"owner":"Eakkapoom-Name","name":"statusline-in-nutshell"}},"cost":{"total_cost_usd":3.4567},"rate_limits":{"five_hour":{"used_percentage":42,"resets_at":'"$five"'},"seven_day":{"used_percentage":67,"resets_at":'"$week"'}}}'
cfg() { printf '{"model":true,"cost":%s,"session":%s,"workspace":%s,"emoji":%s,"mode":"%s","disabled":false}\n' "$1" "$2" "$3" "$4" "$5" > "$HOME/.claude/nutshell/config.json"; }
run() { printf '%s' "${1:-$P}" | bash "$BIN/statusline.sh" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
T() { bash "$BIN/statusline-toggle.sh" "$@" 2>&1; }
pass=0; fail=0
ok(){ pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad(){ fail=$((fail+1)); printf 'FAIL %s: %s\n' "$1" "$2"; }
eq(){ [ "$2" = "$3" ] && ok "$1" || bad "$1" "got [$2] want [$3]"; }

cfg true true true false simple
eq "simple emits exactly one line" "$(run | wc -l)" "1"
eq "simple, words, exact string" "$(run)" "Opus 5 (high) | adv: Opus 5.5 | ctx: 51.8k/200.0k | 5h: 42% (4h56m) | 7d: 67% (4d1h) | cost: 3.46$ | statusline-in-nutshell@main"
cfg true true true true simple
eq "simple, emoji, exact string" "$(run)" "💡 Opus 5 (high) | 🎓 Opus 5.5 | ⏳ 51.8k/200.0k | 🕐 42% (4h56m) | 🔄 67% (4d1h) | 🪙 3.46$ | 🌐 statusline-in-nutshell@main"
cfg true true true false detail
eq "detail emits three lines" "$(run | wc -l)" "3"
# The cost sits at the end of the session row, after the rate windows. The
# reset clock times are left out of the match, they depend on the timezone.
case "$(run | sed -n 2p)" in "5 hours session: 42% used ("*") | weekly session: 67% used ("*") | cost: 3.46\$") ok "detail puts the cost last on the session row" ;;
  *) bad "detail session row" "$(run | sed -n 2p)" ;; esac
case "$(run)" in *today*|*weekly:*|*monthly*|*all-time*) bad "retired windows" "a ccusage cost window rendered" ;;
  *) ok "no today, weekly, monthly or all-time window is drawn" ;; esac
cfg true false true false detail
eq "session off leaves the cost alone on line 2" "$(run | sed -n 2p)" "cost: 3.46\$"
cfg false true true false detail
case "$(run | sed -n 2p)" in *cost*) bad "cost off, detail" "cost still on the session row" ;; *'5 hours session'*) ok "cost off leaves the rate windows alone" ;; *) bad "cost off, detail" "$(run | sed -n 2p)" ;; esac
cfg false false true false detail
eq "session and cost both off drop line 2" "$(run | wc -l)" "2"
nocost=$(printf '%s' "$P" | sed 's/,"cost":{"total_cost_usd":3.4567}//')
cfg true true true false detail
case "$(run "$nocost")" in *cost:*) bad "no payload cost" "a cost segment rendered with nothing to show" ;; *) ok "a payload with no cost yet leaves the segment out" ;; esac

cfg true true true false simple
sub=$(printf '%s' "$P" | sed "s#\"current_dir\":\"$D\"#\"current_dir\":\"$D/skills/deep\"#")
case "$(run "$sub")" in *"statusline-in-nutshell/skills/deep@main") ok "subdirectory shows repo plus relative path" ;; *) bad "subdir" "$(run "$sub")" ;; esac
out=$(printf '%s' "$P" | sed "s#\"current_dir\":\"$D\"#\"current_dir\":\"$HOME/elsewhere\"#" | bash "$BIN/statusline.sh" | sed 's/\x1b\[[0-9;]*m//g')
case "$out" in *"~/elsewhere") ok "outside a repo shows the abbreviated path" ;; *) bad "outside repo" "$out" ;; esac

printf '{"sessions":{"s1":{"subscription_type":null,"updated_at":%s,"sig":1}}}\n' "$now" > "$ST/auth_cache.json"
nopay=$(printf '%s' "$P" | sed 's/,"rate_limits":{.*}}$/}/')
case "$(run "$nopay")" in *"5h "*|*"7d "*) bad "metered" "rate windows rendered" ;; *) ok "metered session drops both windows" ;; esac
printf '{"sessions":{"s1":{"subscription_type":"max","updated_at":%s,"sig":1}}}\n' "$now" > "$ST/auth_cache.json"

cfg true true true false simple
case "$(run)" in *'| 7d: 67% (4d1h) | cost: 3.46$ | '*) ok "simple puts the cost after the rate windows" ;; *) bad "cost in simple" "$(run)" ;; esac
cfg false true true false simple
case "$(run)" in *'3.46$'*) bad "cost off" "cost still shown" ;; *) ok "cost off drops the cost" ;; esac
cfg true false true false simple
case "$(run)" in *"5h "*) bad "session off" "window still shown" ;; *) ok "session off drops both windows" ;; esac
cfg true true false false simple
case "$(run)" in *"nutshell@main"*) bad "workspace off" "location still shown" ;; *) ok "workspace off drops the location" ;; esac
cfg false false false false simple
eq "everything off still renders one line" "$(run | wc -l)" "1"

cfg true true true false simple
printf '{"model":true,"cost":true,"session":true,"workspace":true,"emoji":false,"mode":"sideways","disabled":false}\n' > "$HOME/.claude/nutshell/config.json"
eq "a bad mode value renders detail" "$(run | wc -l)" "3"
printf '{"model":true,"cost":true,"session":true,"workspace":true,"emoji":false,"disabled":false}\n' > "$HOME/.claude/nutshell/config.json"
eq "a missing mode key renders detail" "$(run | wc -l)" "3"

T status >/dev/null
eq "ensure_config writes the default" "$(jq -r .mode "$HOME/.claude/nutshell/config.json")" "detail"
printf '{"model":true,"cost":true,"session":true,"workspace":true,"emoji":false,"mode":"sideways","disabled":false}\n' > "$HOME/.claude/nutshell/config.json"
T status >/dev/null
eq "ensure_config repairs a bad value" "$(jq -r .mode "$HOME/.claude/nutshell/config.json")" "detail"
eq "mode simple writes it"  "$(T mode simple)" "mode: simple"
eq "bare mode toggles back" "$(T mode)" "mode: detail"
eq "bare mode toggles again" "$(T mode)" "mode: simple"
T mode sideways >/dev/null 2>&1; eq "a bad argument exits 1" "$?" "1"
eq "status row order" "$(T status | sed -n '4p;6p;8p;10p' | tr -d '│' | tr -s ' ' | sed 's/^ //;s/ *$//' | tr '\n' ',')" "statusline active,mode simple,session on,cost on,"
case "$(T status)" in *color*) bad "status color row" "the accent color is in the table" ;; *) ok "status never reports the accent color" ;; esac
T off >/dev/null 2>&1
T mode detail >/dev/null 2>&1; eq "mode is refused while inactive" "$?" "1"
out=$(T mode detail 2>&1); case "$out" in *inactive*) ok "the refusal names the inactive statusline" ;; *) bad "inactive message" "$out" ;; esac
T on >/dev/null 2>&1

# first install vs upgrade: two different defaults
FRESH="$HOME/fresh"; mkdir -p "$FRESH/.claude/nutshell/bin" "$FRESH/.claude/nutshell/state" "$FRESH/.claude/nutshell/locks"
for f in nutshell-lib.sh statusline.sh statusline-toggle.sh; do cp "$BIN/$f" "$FRESH/.claude/nutshell/bin/$f"; done
printf '{}\n' > "$FRESH/.claude/settings.json"
FP='{"session_id":"s9","model":{"display_name":"Opus 5"},"context_window":{"used_percentage":1,"total_input_tokens":900,"context_window_size":200000},"workspace":{"current_dir":"'"$FRESH"'"},"cost":{"total_cost_usd":0.1}}'
n=$(printf '%s' "$FP" | HOME="$FRESH" bash "$FRESH/.claude/nutshell/bin/statusline.sh" | wc -l)
eq "first install renders one line before any config exists" "$n" "1"
HOME="$FRESH" bash "$FRESH/.claude/nutshell/bin/statusline-toggle.sh" status >/dev/null
eq "the config it then writes says simple" "$(jq -r .mode "$FRESH/.claude/nutshell/config.json")" "simple"
printf '{"model":true,"cost":true,"session":true,"workspace":true,"emoji":false,"disabled":false}\n' > "$FRESH/.claude/nutshell/config.json"
n=$(printf '%s' "$FP" | HOME="$FRESH" bash "$FRESH/.claude/nutshell/bin/statusline.sh" | wc -l)
eq "a pre-0.3.4 config still renders detail" "$n" "3"
HOME="$FRESH" bash "$FRESH/.claude/nutshell/bin/statusline-toggle.sh" status >/dev/null
eq "and ensure_config leaves that upgrade on detail" "$(jq -r .mode "$FRESH/.claude/nutshell/config.json")" "detail"

# cost is hidden on a first install, and only there. Its own HOME, because
# the assertions above have already written a config into $FRESH.
F2="$HOME/fresh2"; mkdir -p "$F2/.claude/nutshell/bin" "$F2/.claude/nutshell/state" "$F2/.claude/nutshell/locks"
for f in nutshell-lib.sh statusline.sh statusline-toggle.sh; do cp "$BIN/$f" "$F2/.claude/nutshell/bin/$f"; done
printf '{}\n' > "$F2/.claude/settings.json"
F2P='{"session_id":"s8","model":{"display_name":"Opus 5"},"context_window":{"used_percentage":1,"total_input_tokens":900,"context_window_size":200000},"workspace":{"current_dir":"'"$F2"'"},"cost":{"total_cost_usd":0.77}}'
f2run() { printf '%s' "$F2P" | HOME="$F2" bash "$F2/.claude/nutshell/bin/statusline.sh" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
case "$(f2run)" in *'0.77$'*) bad "first install cost" "cost rendered" ;; *) ok "a first install hides the cost" ;; esac
HOME="$F2" bash "$F2/.claude/nutshell/bin/statusline-toggle.sh" status >/dev/null
eq "the config it writes says cost false" "$(jq -r .cost "$F2/.claude/nutshell/config.json")" "false"
HOME="$F2" bash "$F2/.claude/nutshell/bin/statusline-toggle.sh" cost on >/dev/null
case "$(f2run)" in *'0.77$'*) ok "showing the cost draws it in simple" ;; *) bad "cost on in simple" "still hidden" ;; esac
HOME="$F2" bash "$F2/.claude/nutshell/bin/statusline-toggle.sh" mode detail >/dev/null
case "$(f2run)" in *'0.77$'*) ok "showing it once brings the cost back in detail" ;; *) bad "cost on" "still hidden" ;; esac
printf '{"model":true,"session":true,"workspace":true,"emoji":false,"disabled":false}\n' > "$F2/.claude/nutshell/config.json"
case "$(f2run)" in *'0.77$'*) ok "an upgrade with no cost key still shows it" ;; *) bad "upgrade cost" "hidden on an upgrade" ;; esac

# parts stay usable in simple mode through the show/hide verbs
cfg true true true false simple
bash "$BIN/statusline-toggle.sh" cost off >/dev/null 2>&1
case "$(run)" in *'3.46$'*) bad "cost off via verb" "cost still shown" ;; *) ok "cost off through the toggle verb drops it in simple" ;; esac
bash "$BIN/statusline-toggle.sh" cost on >/dev/null 2>&1
case "$(run)" in *'3.46$'*) ok "cost on through the toggle verb draws it in simple" ;; *) bad "cost on via verb" "still hidden" ;; esac
cfg true true true false detail
case "$(run)" in *'3.46$'*) ok "the same cost key draws the spend in detail" ;; *) bad "cost on in detail" "still hidden" ;; esac
cfg true true true false simple
bash "$BIN/statusline-toggle.sh" all off >/dev/null 2>&1
eq "all off still renders one line in simple" "$(run | wc -l)" "1"
bash "$BIN/statusline-toggle.sh" all on >/dev/null 2>&1

# the per-model weekly window (experimental). It comes from account_usage_cache.json,
# never from the payload, and it is omitted rather than zeroed.
cfg true true true false simple
case "$(run)" in *fable*) bad "fable without a cache" "the row rendered with no usage cache" ;; *) ok "no usage cache means no per-model row" ;; esac
printf '{"updated_at":%s,"models":{"Fable":{"percent":61,"resets_at":%s}}}\n' "$now" "$week" > "$ST/account_usage_cache.json"
case "$(run)" in *"fable: 61%"*) ok "a live per-model window renders" ;; *) bad "fable live" "$(run)" ;; esac
printf '{"updated_at":%s,"models":{"Fable":{"percent":61,"resets_at":%s}}}\n' "$now" "$((now - 60))" > "$ST/account_usage_cache.json"
case "$(run)" in *fable*) bad "fable expired" "an expired window still rendered" ;; *) ok "an expired per-model window is dropped" ;; esac
printf '{"updated_at":%s,"models":{}}\n' "$now" > "$ST/account_usage_cache.json"
case "$(run)" in *fable*) bad "fable absent" "an account with no such window rendered one" ;; *) ok "an account with no per-model window renders nothing, not 0%" ;; esac
cfg true false true false simple
printf '{"updated_at":%s,"models":{"Fable":{"percent":61,"resets_at":%s}}}\n' "$now" "$week" > "$ST/account_usage_cache.json"
case "$(run)" in *fable*) bad "fable with session off" "the row survived hiding the session part" ;; *) ok "hiding the session part hides the per-model row too" ;; esac
rm -f "$ST/account_usage_cache.json"

# the accent color (experimental). Read raw, since the whole assertion is
# about the escape sequences.
raw() { printf '%s' "$P" | bash "$BIN/statusline.sh" 2>&1; }
ORANGE_SEQ=$(printf '38;2;217;119;87')
BLUE_SEQ=$(printf '38;2;138;180;248')
printf '{"model":true,"cost":true,"session":true,"workspace":true,"emoji":false,"mode":"simple","color":"orange","disabled":false}\n' > "$HOME/.claude/nutshell/config.json"
case "$(raw)" in *"$ORANGE_SEQ"*) ok "orange draws the values in the brand color" ;; *) bad "orange" "no orange escape in the row" ;; esac
printf '{"model":true,"cost":true,"session":true,"workspace":true,"emoji":false,"mode":"simple","color":"blue","disabled":false}\n' > "$HOME/.claude/nutshell/config.json"
case "$(raw)" in *"$BLUE_SEQ"*) ok "blue draws the values in the blue accent" ;; *) bad "blue" "no blue escape in the row" ;; esac
printf '{"model":true,"cost":true,"session":true,"workspace":true,"emoji":false,"mode":"simple","color":"sideways","disabled":false}\n' > "$HOME/.claude/nutshell/config.json"
case "$(raw)" in *"$ORANGE_SEQ"*) ok "a bad color value renders orange" ;; *) bad "bad color" "neither accent rendered" ;; esac
# max effort keeps the brand orange under the blue accent, so the effort
# scale stays readable whatever the row is drawn in.
maxp=$(printf '%s' "$P" | sed 's/"level":"high"/"level":"max"/')
printf '{"model":true,"cost":true,"session":true,"workspace":true,"emoji":false,"mode":"simple","color":"blue","disabled":false}\n' > "$HOME/.claude/nutshell/config.json"
maxout=$(printf '%s' "$maxp" | bash "$BIN/statusline.sh" 2>&1)
case "$maxout" in *"${ORANGE_SEQ}mmax"*) ok "max effort keeps its orange under the blue accent" ;; *) bad "max effort color" "$(printf '%s' "$maxout" | cat -v | head -1)" ;; esac
T color orange >/dev/null 2>&1
eq "the color verb writes the key" "$(jq -r .color "$HOME/.claude/nutshell/config.json")" "orange"
eq "the color verb prints nothing" "$(T color blue)" ""
eq "bare color toggles" "$(jq -r .color "$HOME/.claude/nutshell/config.json")" "blue"
T color sideways >/dev/null 2>&1; eq "a bad color argument exits 1" "$?" "1"
eq "and leaves the saved color alone" "$(jq -r .color "$HOME/.claude/nutshell/config.json")" "blue"

# The advisor name, resolved from the catalog above with no hardcoded names.
adv() { printf '{"advisorModel":%s}\n' "$1" > "$HOME/.claude/settings.json"; run | sed -n 's/.*adv: \([^|]*\) |.*/\1/p'; }
cfg true true true false simple
eq "an alias picks the newest version of its family" "$(adv '"fable"')" "Fable 5.2"
eq "the newest catalog file wins over an older one" "$(adv '"opus"')" "Opus 5.5"
eq "the alias match ignores case" "$(adv '"Fable"')" "Fable 5.2"
# The tie that broke it: same mtime as the catalog, sorting before it, and
# carrying no names, so the newest-file pick read the badges file and the
# label fell back to the bare alias.
eq "a badges file tied with the catalog never becomes the catalog" "$(adv '"fable"')" "Fable 5.2"
eq "a full id matches exactly, not the newest" "$(adv '"claude-opus-5"')" "Opus 5"
eq "a full id matches past a date suffix" "$(adv '"claude-haiku-4-5"')" "Haiku 4.5"
eq "a full id matches past a [1m] suffix" "$(adv '"claude-fable-5[1m]"')" "Fable 5"
eq "a family the catalog lacks is capitalised" "$(adv '"nova"')" "Nova"
printf '{"advisorModel":"off"}\n' > "$HOME/.claude/settings.json"
case "$(run)" in *adv:*) bad "advisor off" "an advisor segment rendered" ;; *) ok "off draws no advisor" ;; esac
printf '{}\n' > "$HOME/.claude/settings.json"
case "$(run)" in *adv:*) bad "advisor unset" "an advisor segment rendered" ;; *) ok "no advisorModel draws no advisor" ;; esac
mv "$MC" "$MC.off"
eq "without a catalog the alias is capitalised" "$(adv '"fable"')" "Fable"
mkdir -p "$MC"; printf 'not json\n' > "$MC/broken-cc.json"
eq "an unreadable catalog falls back the same way" "$(adv '"opus"')" "Opus"
case "$(run)" in *ctx:*) ok "an unreadable catalog leaves the rest of the row alone" ;; *) bad "broken catalog" "$(run)" ;; esac
rm -rf "$MC"; mv "$MC.off" "$MC"
printf '{"advisorModel":"opus"}\n' > "$HOME/.claude/settings.json"

# A Windows current_dir. Claude Code hands the native path through on that
# platform, and its separator is the backslash, so the rendered row carries
# backslashes as DATA. Every one of them is an escape to printf's %b, and
# the path above holds three of the worst: "\n" (newline), "\D" and "\U"
# (which bash rejects outright). The row is built with %s for that reason;
# these assertions are what keeps it that way. They run on every platform,
# since the payload is the input and nothing here needs Windows to fail.
# The path is assembled by jq rather than written into a JSON string, which
# would need its backslashes doubled and would test the doubling instead.
WINDIR='C:\Users\name8\Documents\statusline-in-nutshell'
winp=$(jq -nc --arg d "$WINDIR" '{session_id:"s1",model:{display_name:"Opus 5"},
  context_window:{used_percentage:37,total_input_tokens:51800,context_window_size:200000},
  workspace:{current_dir:$d},cost:{total_cost_usd:3.4567}}')
winrun() { printf '%s' "$winp" | bash "$BIN/statusline.sh" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g'; }
winerr() { printf '%s' "$winp" | bash "$BIN/statusline.sh" 2>&1 >/dev/null; }
cfg true true true false detail
eq "a backslash path still renders three lines" "$(winrun | wc -l)" "3"
case "$(winrun)" in *"$WINDIR"*) ok "the backslash path renders whole and unescaped" ;;
  *) bad "backslash path" "$(winrun | tail -1)" ;; esac
eq "a backslash path writes nothing to stderr" "$(winerr)" ""
cfg true true true false simple
eq "a backslash path still renders one line in simple" "$(winrun | wc -l)" "1"
case "$(winrun)" in *"$WINDIR"*) ok "simple renders the backslash path whole" ;;
  *) bad "backslash path, simple" "$(winrun)" ;; esac
eq "a backslash path is silent in simple too" "$(winerr)" ""

printf '\n%s passed, %s failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
