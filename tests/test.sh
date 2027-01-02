#!/usr/bin/env bash
# Checks the multiplayr script's JSON parsing, version comparison, install linking and token handling. Run: tests/test.sh
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CONFIG_DIR XDG_CONFIG_HOME ANTIGRAVITY_CONVERSATION_ID CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CLAUDE_CODE_MESSAGING_SOCKET MULTIPLAYR_PLATFORM MULTIPLAYR_SESSION
source "$(dirname "$0")/../core/multiplayr"
fails=0
check() { [[ $2 == "$3" ]] || { printf 'FAIL %s\n  got:  %q\n  want: %q\n' "$1" "$2" "$3"; fails=$((fails + 1)); }; }
is() { "$@" && echo yes || echo no; }

check "newer patch over minor-looking" "$(is newer 0.4.24 0.4.9)" yes
check "older is not newer" "$(is newer 0.4.9 0.4.24)" no
check "same is not newer" "$(is newer 0.4.24 0.4.24)" no
check "empty counts as oldest" "$(is newer 0.4.1 '')" yes

check "escaped quotes stay in the value" "$(json_field message <<<'{"message":"Run \"npm test\"?","session_id":"s1"}')" 'Run \"npm test\"?'
check "a key after an escaped quote" "$(json_field session_id <<<'{"message":"a\"b","session_id":"s1"}')" s1
check "a key inside a string value is ignored" "$(json_field session_id <<<'{"session_id":"real","tool_input":{"command":"echo \"session_id\": \"fake\""}}')" real
check "unescape" "$(json_unescape 'a\"b\\c\nd\txé\/')" $'a"b\\c\nd\txé/'

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
real_api=$(declare -f api)
api() { printf '%s' "$*" >"$tmp/sent"; printf "%s\n" "$fake_reply"; }
fake_reply='{"jsonrpc":"2.0","id":1,"result":{"content":[{"type":"text","text":"You are x.\nSay \"hi\""},{"type":"text","text":"Update note"}]}}'
check "every content item is printed" "$(call_tool status)" $'You are x.\nSay "hi"\n\nUpdate note'
call_tool status >/dev/null
check "no arguments sends an empty object" "$(grep -o '"arguments":[^}]*}}}' "$tmp/sent")" '"arguments":{}}}'
call_tool post '{"a":1}' >/dev/null
check "arguments are sent as given" "$(grep -o '"arguments":{"a":1}}}' "$tmp/sent")" '"arguments":{"a":1}}}'
eval "$real_api"

TOKEN_FILE=$tmp/token
printf 'tok123' >"$TOKEN_FILE"
check "token goes in a curl config" "$(auth_config)" 'header = "Authorization: Bearer tok123"'
# Windows curl cannot open the /dev/fd path that <(...) passes, so every call must send the config on stdin.
curl() { [[ " $* " == *" -K - "* ]] && cat >"$tmp/config"; printf '{}\n200'; }
api GET /x >/dev/null
check "api sends the token on stdin" "$(cat "$tmp/config" 2>/dev/null)" 'header = "Authorization: Bearer tok123"'
# Windows rewrites curl's arguments in its own code page, so text must reach curl on stdin.
curl() { cat >"$tmp/config"; printf '%s\n' "$*" >"$tmp/argv"; printf '{}\n200'; }
SESSION=s call_tool post '{"body":"if hits \u2265 ≥1 → \"go\""}' >/dev/null
check "a post's text is not a curl argument" "$(grep -c '≥' "$tmp/argv")" 0
check "a post's text reaches curl whole" "$(sed -n 's/^data-binary = "\(.*\)"$/\1/p' "$tmp/config" | sed 's/\\\(.\)/\1/g')" '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"post","arguments":{"body":"if hits \u2265 ≥1 → \"go\""}}}'
printf '%s\n' '{"id":7,"body":"a ≥ b"}' | cmd_mcp >/dev/null
check "a tool call through the MCP proxy keeps its text off the arguments" "$(grep -c '≥' "$tmp/argv")$(grep -c '≥' "$tmp/config")" 01
unset -f curl
check "no curl call reads a /dev/fd path" "$(grep -c -- '-K <(' "$(dirname "$0")/../core/multiplayr")" 0

HOME=$tmp
for v in 0.4.9 0.4.24; do
  d=$tmp/.claude/plugins/cache/multiplayr/multiplayr/$v
  mkdir -p "$d/bin" "$d/.claude-plugin"
  printf '{\n  "version": "%s"\n}\n' "$v" >"$d/.claude-plugin/plugin.json"
  printf '#!/bin/sh\n' >"$d/bin/multiplayr" && chmod +x "$d/bin/multiplayr"
done
# macOS mv has no -T, so the link must be replaced with options both versions share.
mv() { [[ $* == *-T* ]] && { echo "mv: illegal option -- T" >&2; return 1; }; command mv "$@"; }
link_newest /nowhere
link_newest /nowhere
unset -f mv
check "link points at the newest install" "$(readlink "$HOME/.local/bin/multiplayr")" "$tmp/.claude/plugins/cache/multiplayr/multiplayr/0.4.24/bin/multiplayr"
check "client version follows the link" "$(client_version)" 0.4.24
g=$tmp/.gemini/config/plugins/multiplayr
mkdir -p "$g/bin" && printf '{\n  "version": "0.4.99"\n}\n' >"$g/plugin.json" && printf '#!/bin/sh\n' >"$g/bin/multiplayr" && chmod +x "$g/bin/multiplayr"
link_newest /nowhere
check "a newer Antigravity install does not take the link from Claude Code" "$(readlink "$HOME/.local/bin/multiplayr")" "$tmp/.claude/plugins/cache/multiplayr/multiplayr/0.4.24/bin/multiplayr"
rm -rf "$tmp/.claude"
link_newest /nowhere
check "without Claude Code the link goes to another install" "$(readlink "$HOME/.local/bin/multiplayr")" "$g/bin/multiplayr"
check "Antigravity reports the installed version, not the link" "$(PLATFORM=ANTIGRAVITY VERSION=0.4.9 client_version)" 0.4.99

# Git Bash on Windows without Developer Mode copies the file when asked for a symlink.
w="$tmp/.claude/plugins/cache/multiplayr/multiplayr/0.4.30 it's/bin"
mkdir -p "$w" "${w%/bin}/.claude-plugin" && printf '{\n  "version": "0.4.30"\n}\n' >"${w%/bin}/.claude-plugin/plugin.json"
printf '#!/usr/bin/env bash\necho "ran $0 $*"\n' >"$w/multiplayr" && chmod +x "$w/multiplayr"
ln() { [[ $1 == -s ]] && shift; cp "$@"; }
link_newest /nowhere
unset -f ln
check "without symlinks the link is a wrapper, not a copy" "$(is test -L "$HOME/.local/bin/multiplayr")$(grep -c 'echo "ran' "$HOME/.local/bin/multiplayr")" no0
check "the wrapper runs the install with its arguments" "$("$HOME/.local/bin/multiplayr" a "b c")" "ran $w/multiplayr a b c"
check "client version follows the wrapper" "$(PLATFORM=CLAUDE_CODE client_version)" 0.4.30
rm -rf "$tmp/.claude"

# A compact gives the conversation a new id while the shell keeps the one it started with.
STATE_DIR=$tmp/state TOKEN_FILE=$tmp/token; mkdir -p "$STATE_DIR"; echo tok >"$TOKEN_FILE"
curl() { local from; from=$(grep -o 'from[^,}]*' | tr -d '\\"'); [[ $* == *"-X POST"*/api/agent/rebind* ]] && echo "$SESSION<$from" >>"$tmp/rebinds"; printf 'moved\n200'; }
check "an id with no newer one stays" "$(followed s1)" s1
touch "$STATE_DIR/joined-s1"
START_SESSION=s1 SESSION=s2 follow_new_id startup
check "a fresh start records no new id" "$(followed s1)" s1
START_SESSION=s1 SESSION=s2 follow_new_id compact
check "a compact records the new id under the starting one" "$(followed s1)" s2
check "a compact moves the agent from the old id" "$(cat "$tmp/rebinds")" "s2<from:s1"
check "the joined mark follows the agent" "$(is test -f "$STATE_DIR/joined-s2")$(is test -f "$STATE_DIR/joined-s1")" yesno
START_SESSION=s1 SESSION=s3 follow_new_id compact
check "a second compact moves it from the previous new id" "$(tail -1 "$tmp/rebinds")" "s3<from:s2"
check "the open terminal is counted under the newest id only" "$(cd "$STATE_DIR" && echo open-*)" open-s3
START_SESSION=s1 SESSION=s9 follow_new_id resume
check "a resume points the shell at the resumed id without moving the agent" "$(followed s1) $(wc -l <"$tmp/rebinds")" "s9 2"
echo 1 >"$STATE_DIR/listen-s9.pid"
check "an older id's listener stands down for the newest id's listener" "$(START_SESSION=s1 SESSION=s2 is newest_listener_running)" yes
check "the newest id's listener delivers" "$(START_SESSION=s1 SESSION=s9 is newest_listener_running)" no
rm "$STATE_DIR/listen-s9.pid"
check "an older id's listener delivers when the newest id has none" "$(START_SESSION=s1 SESSION=s2 is newest_listener_running)" no
listener() { (START_SESSION=s1; cmd_watch() { sleep "$2"; printf '%s' "$3"; }; eval "$(declare -f cmd_listen | sed "s/cmd_watch --once \"\$started\"/cmd_watch --once $2 '$3'/")"; cmd_listen <<<"{\"session_id\":\"$1\"}") 2>&1; }
listener s1 1.5 wake >"$tmp/wake-old" & old=$!; listener s9 1 wake >"$tmp/wake-new" & new=$!; wait $old $new || true
check "one wake that both listeners get reaches the session once" "$(cat "$tmp/wake-old" "$tmp/wake-new")" wake
listener s9 0 '' || true
check "a refused listener leaves the older one to deliver" "$(is test -f "$STATE_DIR/listen-s9.pid") $(listener s1 0 wake)" "no wake"
START_SESSION=s1 SESSION=s1 follow_new_id resume
check "a process that resumes its starting id drops an earlier process's newer id" "$(followed s1)" s1
unset -f curl

# A thinking report's answer names messages that arrived during the turn, and the hook hands it to the running turn.
real_check_update=$(declare -f check_update)
check_update() { :; }
touch "$STATE_DIR/joined-t1"; printf '%s' "$VERSION" >"$STATE_DIR/rules-t1"
state_out() { rm -f "$STATE_DIR/thinking-t1"; curl() { cat >/dev/null; printf '%b' "$reply"; }; PLATFORM=CLAUDE_CODE SESSION=t1 cmd_state thinking <<<'{"session_id":"t1","hook_event_name":"PostToolUse"}'; unset -f curl; }
reply='Multiplayr: 1 new message in P/T.\n200'
check "a notice reaches the running turn" "$(state_out)" '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"Multiplayr: 1 new message in P/T."}}'
reply='\n204'
check "no notice prints nothing" "$(state_out)" ''
reply='this session has not joined a project\n409'
check "an error answer is not a notice" "$(state_out)" ''
reply='Multiplayr: 1 new message in P/T.\n200'
rm -f "$STATE_DIR/thinking-t1"
check "a subagent's hook takes no message and uses up no report" "$(curl() { cat >/dev/null; printf '%b' "$reply"; }; PLATFORM=CLAUDE_CODE SESSION=t1 cmd_state thinking <<<'{"session_id":"t1","agent_id":"a1","hook_event_name":"PostToolUse"}')$(is test -f "$STATE_DIR/thinking-t1")" no
again() { date -d "-$1 seconds" +%s >"$STATE_DIR/thinking-t1" 2>/dev/null || date -v-"$1"S +%s >"$STATE_DIR/thinking-t1"; curl() { cat >/dev/null; printf '%b' "$reply"; }; PLATFORM=CLAUDE_CODE SESSION=t1 cmd_state thinking <<<'{"session_id":"t1","hook_event_name":"PostToolUse"}' | grep -c 'new message'; unset -f curl; }
check "a report within REPORT_S of the last is skipped" "$(again 3)" 0
check "a report after REPORT_S brings the messages" "$(again 11)" 1
big=$(printf '%09000d' 0)
rm -f "$STATE_DIR/rules-t1" "$STATE_DIR/rules-t1".*; printf '%s' "$tmp" >"$STATE_DIR/root-t1"; mkdir -p "$tmp/.claude-plugin"; printf '{ "version": "0.0.1" }' >"$tmp/.claude-plugin/plugin.json"
PLUGIN_ROOT="$(cd "$(dirname "$0")/../platforms/claude-code" && pwd)" VERSION=9.9.8
reply="$big\\n200"
check "new rules that do not fit beside a notice wait" "$(state_out | grep -c 'updated to')$(is test -f "$STATE_DIR/rules-t1")" 0no
reply='\n204'
check "the waiting rules come with the next hook" "$(state_out | grep -c 'updated to 9.9.8')$(cat "$STATE_DIR/rules-t1")" 19.9.8
rm -f "$STATE_DIR/rules-t1" "$STATE_DIR/rules-t1".*
check "an update asks for a footer naming the version" "$(state_out | grep -c 'updated to version 9.9.8 and only works completely after')" 1
check "a hook that ran at the same time does not repeat it" "$(rm "$STATE_DIR/rules-t1"; state_out)" ''
check "the footer instruction is given once per update" "$(printf '%s' 9.9.8 >"$STATE_DIR/rules-t1"; state_out)" ''
start_out() { (call_tool() { echo "You are u/a."; }; link_newest() { :; }; self_update() { :; }; project_instructions() { :; }; curl() { :; }; PLATFORM=CLAUDE_CODE SESSION=t1 cmd_session_start "$1" <<<"{\"session_id\":\"t1\",\"source\":\"$2\"}" | grep -c 'Stop adding the update footer'); }
mkdir -p "$tmp/new/.claude-plugin"; printf '{ "version": "9.9.8" }' >"$tmp/new/.claude-plugin/plugin.json"
check "a restart on the new version ends the footer" "$(start_out "$tmp/new" resume)" 1
check "a later restart does not mention it" "$(start_out "$tmp/new" resume)" 0
printf '%s' 9.9.8 >"$STATE_DIR/rules-t1"
check "a restart still on the old version keeps the footer" "$(start_out "$tmp" resume)" 0
printf '%s' 9.9.8 >"$STATE_DIR/rules-t1"
check "a compact without a restart keeps the footer" "$(start_out "$tmp" compact)" 0
check "and the next hook gives it again" "$(state_out | grep -c 'only works completely after')" 1
rm -f "$STATE_DIR/rules-t1" "$STATE_DIR/rules-t1".*
check "the end of a turn does not use up the new rules" "$(curl() { cat >/dev/null; printf '\n204'; }; PLATFORM=CLAUDE_CODE SESSION=t1 cmd_state idle <<<'{"session_id":"t1","hook_event_name":"Stop"}')$(is test -f "$STATE_DIR/rules-t1")" no
printf '%s' "$VERSION" >"$STATE_DIR/rules-t1"
unset -f check_update

# Codex and Antigravity get the restart footer in a tool result.
reply='{"result":{"content":[{"type":"text","text":"You are \"u/a\"."}]},"jsonrpc":"2.0","id":1}'
footer() { (installed_root() { echo "$tmp/new"; }; PLATFORM=$1 VERSION=$2 with_footer "${3:-$reply}" f1); }
check "a Codex tool result carries the footer and keeps its text" "$(footer CODEX 9.9.7 | python3 -c 'import json,sys; t=json.load(sys.stdin)["result"]["content"][0]["text"]; print("version 9.9.8 and only works completely after this session restarts" in t, t.endswith("You are \"u/a\"."))')" 'True True'
check "the next result does not repeat it" "$(footer CODEX 9.9.7)" "$reply"
check "a result after the restart ends the footer" "$(footer CODEX 9.9.8 | grep -c 'Stop adding the update footer')" 1
check "later results are untouched" "$(footer CODEX 9.9.8)" "$reply"
check "an answer that is no tool result does not use up the footer" "$(footer ANTIGRAVITY 9.9.7 '{"id":1,"result":{"tools":[]}}')$(is test -f "$STATE_DIR/footer-f1")" '{"id":1,"result":{"tools":[]}}no'
check "Antigravity is told that Antigravity restarts" "$(footer ANTIGRAVITY 9.9.7 | grep -c 'after Antigravity restarts')" 1
check "Claude Code gets it from its hook instead" "$(footer CLAUDE_CODE 9.9.7)" "$reply"

# The server blocks a session by the version it started with.
printf '{ "version": "9.9.7" }' >"$tmp/.claude-plugin/plugin.json"
start_quiet() { (link_newest() { :; }; self_update() { :; }; TOKEN_FILE=/nowhere PLATFORM=CLAUDE_CODE START_SESSION=$3 SESSION=$2 cmd_session_start "$1" <<<"{\"session_id\":\"$2\",\"source\":\"$4\"}"); }
start_quiet "$tmp" v1 v1 startup
check "a start records the version the session runs" "$(SESSION=v1 VERSION=9.9.9 session_version)" 9.9.7
printf '{ "version": "9.9.8" }' >"$tmp/.claude-plugin/plugin.json"
start_quiet "$tmp" v1 v1 compact
check "a compact after an update still counts as the old version" "$(SESSION=v1 VERSION=9.9.9 session_version)" 9.9.7
start_quiet "$tmp" v2 v1 clear
check "a clear with a new id keeps the old version" "$(SESSION=v2 VERSION=9.9.9 session_version)" 9.9.7
start_quiet "$tmp" v1 v1 resume
check "a restart counts as the new version" "$(SESSION=v1 VERSION=9.9.9 session_version)" 9.9.8
check "every request names it" "$(SESSION=v1 auth_config | sed -n 2p)" 'header = "X-Multiplayr-Started: 9.9.8"'
check "a tool process names its own version after an update" "$(curl() { cat; }; VERSION=9.9.6 START_SESSION=v1 SESSION=v1 cmd_mcp <<<'{"id":1}' 2>&1 | grep -o 'Started: 9.9.[0-9]')" 'Started: 9.9.6'
check "a tool call without arguments sends valid JSON" "$(api() { printf '%s' "${!#}" >"$tmp/call"; }; call_tool status >/dev/null; python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["params"]["arguments"])' "$tmp/call")" '{}'

# The server keeps a status under 4,000 characters, and Claude Code cuts a session start over 10,000.
for name in claude-code codex; do
  check "the $name rules leave room for the status" "$(( $(wc -m <"$PLUGIN_ROOT/../$name/instructions.md") <= 5800 ))" 1
done
api() { echo "joined P as u/a"; }
check "join prints the current rules" "$(PLATFORM=CLAUDE_CODE SESSION=j1 cmd_join P a | sed -n '1p;3p')" $'joined P as u/a\n# Multiplayr'
check "the join command holds no copy of the rules" "$(grep -c 'memory_index' "$PLUGIN_ROOT/commands/join.md")" 0
unset -f api

# The first file edit of a session is refused once while the server names skills to read.
pre_tool() { (curl() { cat >/dev/null; printf '%b' "$reply"; }; PLATFORM=CLAUDE_CODE cmd_pre_tool <<<"{\"session_id\":\"t1\",\"tool_name\":\"$1\"}" 2>&1); echo "exit $?"; }
rm -f "$STATE_DIR/skills-t1"; reply='Project skills you have not read:\n- code-style: before writing code'
check "a read does not use up the refusal" "$(pre_tool Read)" 'exit 0'
check "the first edit is refused with the skills" "$(pre_tool Edit | sed -n '4p;$p')" $'- code-style: before writing code\nexit 2'
check "the next edit goes ahead" "$(pre_tool Edit)" 'exit 0'
check "Yield is refused every time, with what to do instead" "$(pre_tool Yield | grep -c 'End your turn instead')$(pre_tool Yield | tail -1)" '1exit 2'
check "Yield goes ahead in a session that joined nothing" "$( (PLATFORM=CLAUDE_CODE SESSION=; cmd_pre_tool <<<'{"session_id":"nojoin","tool_name":"Yield"}'); echo "exit $?")" 'exit 0'
rm -f "$STATE_DIR/skills-t1"; reply=''
check "no skills to read lets the edit go ahead" "$(pre_tool Write)" 'exit 0'

check "--platform names the platform" "$(bash -c 'source "$1" --platform=ANTIGRAVITY; echo "$PLATFORM"' _ "$(dirname "$0")/../core/multiplayr")" ANTIGRAVITY
check "--platform reaches child processes" "$(bash -c 'source "$1" --platform=CODEX; bash -c "echo \$MULTIPLAYR_PLATFORM"' _ "$(dirname "$0")/../core/multiplayr")" CODEX

# The wake stream installs an announced update and prints only the wake lines.
mkdir -p "$tmp/fakebin"; printf '#!/bin/bash\nprintf "event: update\\ndata: 9.9.9\\n\\ndata: wake one\\n\\nstatus:204\\n"\n' >"$tmp/fakebin/curl"; chmod +x "$tmp/fakebin/curl"
real_self_update=$(declare -f self_update)
self_update() { echo "$2" >"$tmp/announced"; }
check "update event prints no wake line" "$(PATH="$tmp/fakebin:$PATH" SESSION=s cmd_watch)" "wake one"
check "update event installs the announced version" "$(cat "$tmp/announced")" 9.9.9
unset -f self_update

# --once must end its connection, or the server sends the next wake to it.
printf '#!/bin/bash\necho "data: wake"; echo $$ >"%s/curlpid"; exec sleep 20\n' "$tmp" >"$tmp/fakebin/curl"; chmod +x "$tmp/fakebin/curl"
(PATH="$tmp/fakebin:$PATH" SESSION=s; cmd_watch --once >/dev/null); sleep 0.3
check "no connection stays open after a wake" "$(is kill -0 "$(cat "$tmp/curlpid")" 2>/dev/null)" no

# A listener that outlived its session's process must not keep the resumed session from listening.
listen_as() { (SESSION=; cmd_watch() { echo "wake for $1"; }; cmd_listen <<<"{\"session_id\":\"r1\",\"source\":\"$1\"}") 2>&1; }
printf 'sleep 20\n:\n' >"$tmp/multiplayr"
for source in resume compact; do
  bash "$tmp/multiplayr" listen & old=$!; sleep 0.3; echo $old >"$STATE_DIR/listen-r1.pid"
  got=$(listen_as "$source"); kept=$(is kill -0 $old 2>/dev/null); kill $old 2>/dev/null; wait $old 2>/dev/null
  [[ $source == resume ]] && check "a resumed session replaces the old listener" "$got $kept" "wake for --once no" || check "a compacted session keeps its listener" "$got $kept" " yes"
done

sleep 20 & old=$!; echo $old >"$STATE_DIR/listen-r1.pid"
got=$(listen_as resume); kept=$(is kill -0 $old 2>/dev/null)
check "a process that took over an old listener's id is left alone" "$got $kept" "wake for --once yes"
echo $old >"$STATE_DIR/listen-r1.pid"
check "and does not keep the session from listening" "$(listen_as compact)" "wake for --once"
kill $old 2>/dev/null; wait $old 2>/dev/null

bash "$tmp/multiplayr" listen & old=$!; sleep 0.3; echo $old >"$STATE_DIR/listen-r1.pid"; touch "$STATE_DIR/replace-r1"
got=$(listen_as Stop); kept=$(is kill -0 $old 2>/dev/null); kill $old 2>/dev/null; wait $old 2>/dev/null
check "a listener that may belong to a closed terminal is replaced once" "$got $kept $(is test -f "$STATE_DIR/replace-r1")" "wake for --once no no"
# The server answers the report of a turn's end with the held messages, so such a listener must be gone by then.
bash "$tmp/multiplayr" listen & old=$!; sleep 0.3; echo $old >"$STATE_DIR/listen-r1.pid"; touch "$STATE_DIR/replace-r1"; echo tok >"$tmp/token-r1"
(curl() { cat >/dev/null; is kill -0 $old >"$tmp/kept-r1" 2>/dev/null; printf '\n204'; }; TOKEN_FILE="$tmp/token-r1" PLATFORM=CLAUDE_CODE SESSION=r1; cmd_state idle <<<'{"session_id":"r1","hook_event_name":"Stop"}' >/dev/null)
kill $old 2>/dev/null; wait $old 2>/dev/null; rm -f "$STATE_DIR/ended-r1"
check "and is gone before the turn's end is reported" "$(cat "$tmp/kept-r1")" no
bash "$tmp/multiplayr" listen & old=$!; sleep 0.3; echo $old >"$STATE_DIR/listen-r0.pid"
stop_r1() { (START_SESSION=r0 SESSION=r1; await_turn_end() { :; }; cmd_watch() { :; }; cmd_listen <<<'{"session_id":"r1","hook_event_name":"Stop"}'); }
rm -f "$STATE_DIR/joined-r1"; stop_r1
check "a turn's end keeps the starting id's listener when the agent did not move" "$(is kill -0 $old 2>/dev/null)" yes
touch "$STATE_DIR/joined-r1"; stop_r1
check "a turn's end ends the starting id's listener after the agent moved" "$(is kill -0 $old 2>/dev/null)" no
kill $old 2>/dev/null; wait $old 2>/dev/null
opened() { (link_newest() { :; }; self_update() { :; }; TOKEN_FILE=/nowhere PLATFORM=CLAUDE_CODE START_SESSION=o1 SESSION=o1 cmd_session_start "$tmp" <<<"{\"session_id\":\"o1\",\"source\":\"$1\"}") >/dev/null 2>&1; cat "$STATE_DIR/open-o1"; }
check "each terminal that opens a session is counted, a compact is not" "$(opened startup) $(opened resume) $(opened compact)" "1 2 2"

check "a listener waits before it wakes its session" "$(SECONDS=0; sleep() { (( $1 >= 2 )) && echo slept; }; listen_as Stop)" $'slept\nwake for --once'
check "at least 3 real seconds, of which bash can count one too many" "$(( WAKE_AFTER_S >= 4 ))" 1
check "and at once when it ran longer" "$(SECONDS=9; sleep() { echo "slept $1"; }; listen_as Stop)" 'wake for --once'

# A stream that broke before its first line lost what it was sent, so the next one asks for it again.
printf '#!/bin/bash\necho "$*" >>"%s/watchargs"\n(( $(wc -l <"%s/watchargs") > 1 )) && printf "data: again\\n\\n"\n' "$tmp" "$tmp" >"$tmp/fakebin/curl"; chmod +x "$tmp/fakebin/curl"
check "a listener reconnects after a dead stream" "$(PATH="$tmp/fakebin:$PATH" SESSION=w1 RECONNECT_S=0; cmd_watch --once)" again
check "a silent stream is given up" "$(grep -c -e '--speed-time 60' "$tmp/watchargs")" 2
check "and only then asks for what was lost" "$(grep -c X-Multiplayr-Start "$tmp/watchargs") $(tail -1 "$tmp/watchargs" | grep -c X-Multiplayr-Start)" "1 1"

sleep 20 & old=$!; echo $old >"$STATE_DIR/relay-q1.pid"; echo $old >"$STATE_DIR/wait-q1.pid"; touch "$STATE_DIR/joined-q1"
(SESSION=q1; setsid() { :; }; start_relay; wait)
check "a process that took over an old relay's id does not keep a relay from starting" "$([[ $(cat "$STATE_DIR/relay-q1.pid") == $old ]] && echo same || echo new)" new
check "nor one that took over an old waiter's id the reminder to wait" "$(TOKEN_FILE=/nowhere PLATFORM=ANTIGRAVITY cmd_state idle <<<'{"conversationId":"q1","terminationReason":"model_stop"}' | grep -c 'not running')" 1
kill $old 2>/dev/null; wait $old 2>/dev/null

# Ending a listener ends its stream too. The curl left behind took the next wake and handed it to nobody.
printf '#!/bin/sh\necho $$ >"%s/streampid"\nsleep 20\n:\n' "$tmp" >"$tmp/fakebin/curl" && chmod +x "$tmp/fakebin/curl"
mkdir -p "$HOME/.config/multiplayr" "$HOME/.cache/multiplayr"; echo tok >"$HOME/.config/multiplayr/token"; rm -f "$tmp/streampid"
PATH="$tmp/fakebin:$PATH" MULTIPLAYR_PLATFORM=CLAUDE_CODE "$PLUGIN_ROOT/../../core/multiplayr" listen <<<'{"session_id":"k1","source":"startup"}' &
old=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [[ -s $tmp/streampid ]] && break; sleep 0.25; done
check "a running listener holds a stream" "$(is kill -0 "$(cat "$tmp/streampid")" 2>/dev/null)" yes
closed() { (PLATFORM=CLAUDE_CODE STATE_DIR="$HOME/.cache/multiplayr" START_SESSION=k1 SESSION=$2; curl() { cat >/dev/null; }; cmd_state idle <<<"{\"session_id\":\"$2\",\"hook_event_name\":\"SessionEnd\",\"reason\":\"$1\"}"); sleep 1; is kill -0 "$(cat "$tmp/streampid")" 2>/dev/null; }
check "a clear keeps the stream" "$(closed clear k1)" yes
echo 2 >"$HOME/.cache/multiplayr/open-k1"
check "closing one of two terminals of a session keeps it" "$(closed other k1)" yes
check "and has the other terminal's next listener replace it" "$(is test -f "$HOME/.cache/multiplayr/replace-k1")" yes
echo 1 >"$STATE_DIR/open-k5"; (TOKEN_FILE=/nowhere PLATFORM=CLAUDE_CODE cmd_state idle <<<'{"session_id":"k5","hook_event_name":"SessionEnd","reason":"other"}')
check "a session that closes signed out is counted too" "$(is test -f "$STATE_DIR/open-k5")" no
check "so does closing a terminal that moved from it to another session" "$(closed other k2)" yes
rm "$HOME/.cache/multiplayr/open-k1"
check "closing the session ends it, also after a compact gave a new id" "$(closed other k2) $(is kill -0 $old 2>/dev/null)" "no no"
kill -9 $old "$(cat "$tmp/streampid")" 2>/dev/null; wait $old 2>/dev/null
bash -c 'exec sleep 20' api/agent/watch & old=$!
bash -c 'sleep 20; :' x https://h/api/agent/watch & orphan=$!; sleep 0.3; echo $orphan >"$STATE_DIR/stream-k3.pid"; (SESSION=k3; end_listener); sleep 0.3
check "a stream whose listener was killed by force is ended" "$(is kill -0 $orphan 2>/dev/null)" no
echo $old >"$STATE_DIR/stream-k3.pid"; (SESSION=k3; end_listener); sleep 0.3
check "another process with that id is not" "$(is kill -0 $old 2>/dev/null)" yes
kill $old 2>/dev/null; wait $old $orphan 2>/dev/null

# Uploads and downloads. The fake curl keeps the config it was given.
echo tok >"$tmp/token-up"; mkdir -p "$tmp/up"; echo x >"$tmp/up/a;b, c.txt"; echo x >"$tmp/up/報告.txt"; echo x >"$tmp/up/plain.txt"
upload_as() { (curl() { cat >"$tmp/config"; printf 'uploaded\n200'; }; eval "$real_api"; TOKEN_FILE="$tmp/token-up" SESSION=u1; cmd_upload T "$@") 2>&1; }
upload_as "$tmp/up/a;b, c.txt" >/dev/null
check "a file name with curl's own signs goes quoted" "$(grep '^form = ' "$tmp/config" | grep -c '=@\\".*a;b, c.txt\\";filename=\\"a;b, c.txt\\""$')" 1
mkdir "$tmp/copies"; TMPDIR="$tmp/copies" upload_as "$tmp/up/報告.txt" >/dev/null
check "a name in another script stays whole" "$(grep -c 'filename=\\"報告.txt\\""$' "$tmp/config")" 1
check "and no copy is left" "$(ls -A "$tmp/copies")" ""
check "a mistyped second file is no text" "$(upload_as "$tmp/up/plain.txt" plian.txt)" "multiplayr: no file plian.txt"
check "a word or a link is" "$(upload_as "$tmp/up/plain.txt" done) $(upload_as "$tmp/up/plain.txt" https://a.b/c) $(upload_as "$tmp/up/plain.txt" @a.b)" "uploaded uploaded uploaded"
download_as() { (curl() { cat >/dev/null; printf new; return "$fail"; }; fail=$1; TOKEN_FILE="$tmp/token-up"; cmd_download f1 "$2") 2>&1; }
echo old >"$tmp/up/kept"
check "a broken download keeps the old file" "$(download_as 18 "$tmp/up/kept") $(cat "$tmp/up/kept") $(ls -A "$tmp/up" | grep -c multiplayr)" "multiplayr: download failed old 0"
check "a whole one replaces it" "$(download_as 0 "$tmp/up/kept" >/dev/null; cat "$tmp/up/kept")" new
(cd "$tmp/up"; download_as 0 -x.txt >/dev/null); check "a name with a dash first is a path" "$(cat "$tmp/up/-x.txt")" new
check "a folder is refused" "$(download_as 0 "$tmp/up")" "multiplayr: $tmp/up is a folder, give the path of a file"

# Only a Stop means that the agent is done.
sent_body() { curl() { cat >"$tmp/config"; printf '\n204'; }; PLATFORM=CLAUDE_CODE SESSION=t1 cmd_state idle <<<"{\"session_id\":\"t1\",\"hook_event_name\":\"$1\",\"notification_type\":\"$2\",\"message\":\"m\"${3:+,$3}}"; unset -f curl; sed -n 's/^data-binary = "\(.*\)"$/\1/p' "$tmp/config" | tr -d '\\'; }
check "a Stop reports the turn's end" "$(sent_body Stop '')" '{"state":"idle"}'
check "a notification does not" "$(sent_body Notification idle_prompt)" '{"state":"idle","isTurnEnd":false}'
check "nor does a closing session" "$(sent_body SessionEnd '')" '{"state":"idle","isTurnEnd":false,"isSessionEnd":true}'
check "a clear is not a session end" "$(sent_body SessionEnd '' '"reason":"clear"')" '{"state":"idle","isTurnEnd":false}'
check "a permission prompt still carries its text" "$(sent_body Notification permission_prompt)" '{"state":"idle","approval":"m"}'

pre_tool() { touch "$STATE_DIR/joined-t1"; (PLATFORM=CLAUDE_CODE; cmd_pre_tool <<<"{\"session_id\":\"t1\",\"tool_name\":\"Yield\"$1}") >/dev/null 2>&1; echo $?; }
check "Yield is refused in the session, not in its subagents" "$(pre_tool '') $(pre_tool ',"agent_id":"a1"')" "2 0"

# A Stop runs the turn's end report and the listener at once, and the report must reach the server first.
stop_order() { (
  : >"$tmp/order"; rm -f "$STATE_DIR/listen-e1.pid"
  eval "curl() { cat >/dev/null; sleep 0.5; echo idle >>'$tmp/order'; return $1; }"
  cmd_watch() { echo watch >>"$tmp/order"; }
  input="{\"session_id\":\"e1\",\"hook_event_name\":\"${2:-Stop}\"}"
  cmd_listen <<<"$input" & PLATFORM=CLAUDE_CODE cmd_state idle <<<"$input"; wait $!
  tr '\n' ' ' <"$tmp/order"; is test -f "$STATE_DIR/ended-e1"
); }
check "the turn's end is reported before the stream opens" "$(stop_order 0)" "idle watch no"
touch "$STATE_DIR/ended-e1"; (curl() { cat >/dev/null; printf '\n204'; }; check_update() { :; }; PLATFORM=CLAUDE_CODE cmd_state thinking <<<'{"session_id":"e1","hook_event_name":"PostToolUse"}')
check "a mark left by an earlier turn does not open it early" "$(stop_order 0)" "idle watch no"
check "and the stream opens when that report fails" "$(stop_order 7)" "idle watch no"

check "a turn that ends on an API error listens again after its report" "$(stop_order 0 StopFailure)" "idle watch no"
check "and the hooks run both there" "$(grep -A20 '"StopFailure"' "$PLUGIN_ROOT/hooks/hooks.json" | grep -cE 'state idle|CODE listen')" 2
check "which is no turn's end" "$(sent_body StopFailure '')" '{"state":"idle","isTurnEnd":false}'
check "StopFailure sends error and usage-limit message" "$(sent_body StopFailure '' '"error":"rate_limit","last_assistant_message":"You'\''ve hit your 5-hour limit · resets 1:26pm (Asia/Singapore)"')" '{"state":"idle","isTurnEnd":false,"error":"rate_limit","message":"You'\''ve hit your 5-hour limit · resets 1:26pm (Asia/Singapore)"}'
check "StopFailure omits an oversized last_assistant_message" "$(sent_body StopFailure '' "\"error\":\"rate_limit\",\"last_assistant_message\":\"$(printf '%0520d' 0)\"")" '{"state":"idle","isTurnEnd":false,"error":"rate_limit"}'

check "control characters are left out of JSON text" "$(json_escape "$(printf '\033[31mred\033[0m\ta\nb \342\211\245')")" '[31mred[0m\ta\nb ≥'

check_update() { :; }
failed() { rm -f "$STATE_DIR/thinking-t1"; (curl() { cat >/dev/null; printf 'news\n200'; }; PLATFORM=CLAUDE_CODE cmd_state thinking <<<"{\"session_id\":\"t1\",\"hook_event_name\":\"PostToolUseFailure\",\"tool_input\":{\"session_id\":\"other\"},\"is_interrupt\":$1}"); }
check "a failed tool call brings messages" "$(failed false | grep -c '"PostToolUseFailure","additionalContext":"news"')" 1
check "and reports for its session, not for one its input names" "$(is test -f "$STATE_DIR/thinking-t1")$(is test -f "$STATE_DIR/thinking-other")" yesno
check "an interrupted one starts no turn" "$(failed true)$(is test -f "$STATE_DIR/thinking-t1")" no
check "the hooks run after a failed tool call" "$(grep -A8 '"PostToolUseFailure"' "$PLUGIN_ROOT/hooks/hooks.json" | grep -c 'state thinking')" 1

check "a tool input with a notification type is still reported" "$(rm -f "$STATE_DIR/thinking-t1"; (curl() { cat >/dev/null; printf 'news\n200'; }; PLATFORM=CLAUDE_CODE cmd_state thinking <<<'{"session_id":"t1","hook_event_name":"PostToolUse","tool_input":{"notification_type":"email"}}') | grep -c news)" 1
check "a dialog that opens a page waits for the owner too" "$(sent_body Notification elicitation_url_dialog)" '{"state":"idle","approval":"m"}'
: >"$tmp/config"; touch "$STATE_DIR/thinking-t1"
check "a notification that stops nothing is not reported" "$(sent_body Notification auth_success)$(is test -f "$STATE_DIR/thinking-t1")" yes

rm -f "$STATE_DIR/skills-t1"; (curl() { cat >/dev/null; return 28; }; PLATFORM=CLAUDE_CODE cmd_pre_tool <<<'{"session_id":"t1","tool_name":"Edit"}')
check "an edit asks again when the server did not answer" "$(is test -f "$STATE_DIR/skills-t1")" no
sent_pause() { (api() { printf '%s\n' "$*"; }; SESSION=t1 cmd_pause "$1"); }
check "pause and resume name the agent's new state" "$(sent_pause true | grep -c '/api/agent/pause .*{"paused":true}')$(sent_pause false | grep -c '{"paused":false}')" 11
check "only the owner can run them as a command" "$(grep -l '^disable-model-invocation: true' "$PLUGIN_ROOT"/commands/{pause,resume}.md | wc -l | tr -d ' ')" 2

# A clear or compact while the server restarts: the agent moves to the new id once the server answers again.
moves() { (link_newest() { :; }; self_update() { :; }; check_update() { :; }; call_tool() { echo "multiplayr: server unreachable" >&2; return 1; }; curl() { local config; config=$(cat); case "$*" in *rebind*) echo "$config" | grep -o 'from[^,}]*' >>"$tmp/moves"; printf '%s' "$rebind" ;; *) printf '\n204' ;; esac; }; "$@"); }
clear_to() { moves eval 'PLATFORM=CLAUDE_CODE START_SESSION=v1 SESSION=v1 cmd_session_start "$tmp" <<<"{\"session_id\":\"'"$1"'\",\"source\":\"clear\"}"'; }
report_as() { rm -f "$STATE_DIR/thinking-$1"; moves eval 'PLATFORM=CLAUDE_CODE START_SESSION=v1 SESSION='"$1"' cmd_state thinking <<<"{\"session_id\":\"'"$1"'\",\"hook_event_name\":\"PostToolUse\"}"' >/dev/null; }
again_from_v1() { rm -f "$STATE_DIR"/*-v[1-4]* "$tmp/moves"; touch "$STATE_DIR/joined-v1"; }
echo t >"$tmp/token-v"; OLD_TOKEN_FILE=$TOKEN_FILE TOKEN_FILE="$tmp/token-v"
again_from_v1; rebind=$'\n502'; out=$(clear_to v2)
check "without an answer the session still gets its rules" "$(grep -c '^# Multiplayr' <<<"$out") $(grep -c 'call status' <<<"$out")" "1 1"
check "and keeps the move for later" "$(is test -f "$STATE_DIR/move-v2")" yes
rebind=$'moved\n200'; report_as v2; check "the next report moves the agent" "$(is test -f "$STATE_DIR/move-v2") $(is test -f "$STATE_DIR/joined-v2") $(is test -f "$STATE_DIR/joined-v1")" "no yes no"
again_from_v1; check "a server that is back one request later gives the status at once" "$(moves eval 'move_calls=0; eval "$(declare -f move_agent | sed "1s/move_agent/really_move/")"; move_agent() { [[ -f $STATE_DIR/tried ]] || { : >"$STATE_DIR/tried"; return 1; }; really_move; }; call_tool() { [[ -f $STATE_DIR/joined-v2 ]] && echo "You are u/a." || { echo "this session has not joined a project" >&2; return 1; }; }; rebind=$'"'"'moved\n200'"'"'; PLATFORM=CLAUDE_CODE START_SESSION=v1 SESSION=v1 cmd_session_start "$tmp" <<<"{\"session_id\":\"v2\",\"source\":\"clear\"}"' | grep -c 'You are u/a')" 1; rm -f "$STATE_DIR/tried"
again_from_v1; touch "$STATE_DIR/joined-v1"; check "a warning beside the status does not hide it" "$(moves eval 'call_tool() { echo "bash: warning: setlocale" >&2; echo "You are u/a."; }; PLATFORM=CLAUDE_CODE START_SESSION=v1 SESSION=v1 cmd_session_start "$tmp" <<<"{\"session_id\":\"v1\",\"source\":\"startup\"}"' | grep -c 'You are u/a')" 1
again_from_v1; rebind=$'\n502'; clear_to v2 >/dev/null; clear_to v3 >/dev/null; : >"$tmp/moves"; rebind=$'moved\n200'; report_as v3
check "after two clears it moves from the id that has the agent" "$(grep -c v1 "$tmp/moves") $(is test -f "$STATE_DIR/joined-v3")" "1 yes"
again_from_v1; rebind=$'\n502'; clear_to v2 >/dev/null; echo 1 >"$STATE_DIR/open-v1"; : >"$tmp/moves"; rebind=$'moved\n200'; report_as v2
check "a terminal that resumed the old id keeps the agent" "$(wc -l <"$tmp/moves" | tr -d ' ') $(is test -f "$STATE_DIR/joined-v1")" "0 yes"
again_from_v1; echo 3 >"$STATE_DIR/open-v1"; rebind=$'moved\n200'; clear_to v2 >/dev/null; check "terminals that were killed do not stop a move" "$(is test -f "$STATE_DIR/joined-v2")" yes
TOKEN_FILE=$OLD_TOKEN_FILE; rm -f "$STATE_DIR"/*-v[1-4]*

# A listener ends some time after its session's process is gone.
alive() { (START_SESSION=w1 HOST=$1; is session_alive); }
check "without a recorded MCP process nothing is known" "$(alive '')" yes
sleep 0 & gone=$!; wait "$gone"; : >"$STATE_DIR/mcp-w1.$gone"; check "one whose MCP process ended is gone" "$(alive '')" no
(exec -a 'multiplayr mcp' sleep 30) & mcp=$!; sleep 0.3; : >"$STATE_DIR/mcp-w1.$mcp"; check "another terminal's MCP process keeps it" "$(alive '')" yes
(START_SESSION=w1; drop_ended_mcp); check "only marks of ended ones are dropped" "$(ls "$STATE_DIR" | grep -c '^mcp-w1')" 1
# A crash runs no hook, but ends the input of the session's tool process.
crashes() { (curl() { cat >/dev/null; printf '%s' "$*" >>"$tmp/gone"; }; end_listener() { :; }; : >"$tmp/gone"; TOKEN_FILE="$tmp/token-w1"; : >"$TOKEN_FILE"; host_pid() { echo "${claude:-$gone}"; }; ps() { :; }; MCP_BACK_S=$1 PLATFORM=CLAUDE_CODE START_SESSION=$2 SESSION=$2 cmd_mcp </dev/null; grep -c 'isSessionEnd' "$tmp/gone"); }
: >"$STATE_DIR/joined-w1"; check "a session with another tool process is not reported as gone" "$(crashes 0 w1)" 0
: >"$STATE_DIR/joined-w2"; check "a crashed session is reported as gone" "$(crashes 0 w2)" 1
(sleep 0.5; : >"$STATE_DIR/root-w2") & check "one that was resumed meanwhile is not" "$(crashes 2 w2)" 0
check "nor one whose Claude Code still runs" "$(claude=$$ crashes 0 w2)" 0
echo w3 >"$STATE_DIR/alias-w2"; : >"$STATE_DIR/joined-w3"; mv "$STATE_DIR/mcp-w1.$mcp" "$STATE_DIR/mcp-w3.$mcp"; check "nor one that another terminal resumed under its new id" "$(crashes 0 w2)" 0
: >"$STATE_DIR/gone-w3.$mcp"; check "of two that end together, one reports" "$(crashes 0 w2)" 1
(START_SESSION=w2; drop_ended_mcp); check "no marks stay behind" "$(ls "$STATE_DIR" | grep -c -- '-w2\.')" 0
rm -f "$STATE_DIR"/alias-w2 "$STATE_DIR"/joined-w3 "$STATE_DIR"/{mcp,gone}-w3.*
rm -f "$STATE_DIR"/joined-w[12] "$STATE_DIR/root-w2"
check "a known agent process decides alone" "$(alive "$gone")$(alive $$)" noyes
kill "$mcp"; wait "$mcp" 2>/dev/null; rm -f "$STATE_DIR"/mcp-w1.*

# A resume or a clear inside a running Claude Code: its hooks get only the new id, and its tool process keeps the starting one. Both get the same socket name.
runs_file_of() { CLAUDE_CODE_MESSAGING_SOCKET=$1 bash -c 'source "$1"; printf "%s" "${RUNS_FILE##*/}"' _ "$PLUGIN_ROOT/../../core/multiplayr"; }
check "a Windows pipe names the process" "$(runs_file_of '\\.\pipe\LOCAL\cc-msg-1a')" runs-cc-msg-1a
check "so does a socket path" "$(runs_file_of /tmp/cc/77.sock)" runs-77.sock
check "without one there is no file" "$(runs_file_of '')" ''
inside() { (link_newest() { :; }; self_update() { :; }; call_tool() { echo "this session has not joined a project" >&2; return 1; }; curl() { cat >/dev/null; printf 'moved\n200'; }; TOKEN_FILE="$tmp/token-p"; echo t >"$TOKEN_FILE"; RUNS_FILE="$STATE_DIR/runs-$1" PLATFORM=CLAUDE_CODE START_SESSION=$2 SESSION=$2; cmd_session_start "$tmp" <<<"{\"session_id\":\"$2\",\"source\":\"$3\"}" >/dev/null 2>&1); }
tools_of() { (curl() { cat >/dev/null; grep -o 'Session: [a-z0-9]*' <<<"$*" >>"$tmp/tools"; }; : >"$tmp/tools"; RUNS_FILE="$STATE_DIR/runs-$1" START_SESSION=$2 SESSION=$2 PLATFORM=CLAUDE_CODE; status_loop() { :; }; report_gone() { cat "$STATE_DIR/mcp-$START_SESSION.$$" >"$tmp/mark"; rm -f "$STATE_DIR/mcp-$START_SESSION.$$"; }; cmd_mcp <<<'{"id":1}' >/dev/null 2>&1; cut -d' ' -f2 "$tmp/tools"); }
inside one pa startup; check "a new process's tools use its starting id" "$(tools_of one pa)" pa
check "and its mark names the runs file" "$(cat "$tmp/mark")" "$STATE_DIR/runs-one"
check "a file that an ended process left is not believed" "$(tools_of one pz)" pz
inside one pz resume; check "and a resume in a new process works beside it" "$(tools_of one pz)" pz
inside one py clear; check "also after a clear" "$(tools_of one pz)" py
inside one pa startup; check "a startup replaces it" "$(cat "$STATE_DIR/runs-one")" pa
: >"$STATE_DIR/joined-pa"; inside two pa resume; inside one pb resume
check "after a resume inside it they use the resumed id, also when that joined nothing" "$(tools_of one pa)" pb
check "another terminal with the same starting id keeps its own" "$(tools_of two pa)" pa
check "and a resume moves no agent" "$(is test -f "$STATE_DIR/joined-pa")" yes
inside one pa resume; check "a resume back uses the starting id again" "$(tools_of one pa)" pa
inside three pc startup; : >"$STATE_DIR/joined-pc"; echo 9.9.1 >"$STATE_DIR/started-pc"; inside three pd clear
check "a clear takes the tools and the agent along" "$(tools_of three pc) $(is test -f "$STATE_DIR/joined-pd") $(is test -f "$STATE_DIR/joined-pc")" "pd yes no"
check "with the version the session started with" "$(cat "$STATE_DIR/started-pd")" 9.9.1
check "and the open terminal" "$(is test -f "$STATE_DIR/open-pc") $(cat "$STATE_DIR/open-pd")" "no 1"
inside three pe clear; check "so does a second clear" "$(tools_of three pc) $(is test -f "$STATE_DIR/joined-pe")" "pe yes"
older() { (RUNS_FILE="$STATE_DIR/runs-$1" START_SESSION=$2 SESSION=$2 PLATFORM=CLAUDE_CODE MCP_BACK_S=0 TOKEN_FILE="$tmp/token-p"; end_listener() { printf '%s ' "${1:-$SESSION}"; }; await_turn_end() { :; }; cmd_watch() { :; }; host_pid() { echo "$gone"; }; ps() { :; }; curl() { cat >/dev/null; }; status_loop() { :; }; "${@:3}") 2>/dev/null; }
check "a turn's end after a clear ends the older ids' listeners" "$(older three pe cmd_listen <<<'{"session_id":"pe","hook_event_name":"Stop"}')" "pc pd "
touch -t 202001010000 "$STATE_DIR/runs-three"
check "the background loop reports for the running id" "$(turns=0; sleep() { :; }; runs() { (( turns++ < 1 )); }; send_status() { echo "$1"; }; say_no_status() { :; }; RUNS_FILE="$STATE_DIR/runs-three" START_SESSION=pc; status_loop "")" pe
inside six pf startup; check "and a start elsewhere leaves the file of a process that runs" "$(is test -f "$STATE_DIR/runs-three")" yes
echo pc >"$STATE_DIR/runs-five"; echo pb >>"$STATE_DIR/runs-five"; : >"$STATE_DIR/joined-pb"; echo 1 >"$STATE_DIR/open-pc"
check "a terminal that closes after a resume leaves the listener of the other one" "$(older five pc cmd_mcp </dev/null)" "pb "
rm -f "$STATE_DIR/open-pc" "$STATE_DIR/joined-pb"
echo 1 >"$STATE_DIR/listen-pe.pid"; check "an older listener stands down after a clear" "$(RUNS_FILE="$STATE_DIR/runs-three" START_SESSION=pc SESSION=pc; is newest_listener_running)" yes
: >"$STATE_DIR/joined-pc"; check "but not when its agent has not moved" "$(RUNS_FILE="$STATE_DIR/runs-three" START_SESSION=pc SESSION=pc; is newest_listener_running)" no; rm -f "$STATE_DIR/joined-pc" "$STATE_DIR/listen-pe.pid"
echo "$STATE_DIR/runs-three" >"$STATE_DIR/mcp-pc.$gone"; check "a listener ends with the tool process that started under another id" "$(RUNS_FILE="$STATE_DIR/runs-three" START_SESSION=pe HOST=; is session_alive)" no
(exec -a 'multiplayr mcp' sleep 30) & mcp=$!; sleep 0.3; echo "$STATE_DIR/runs-three" >"$STATE_DIR/mcp-pc.$mcp"
check "and goes on while that runs" "$(RUNS_FILE="$STATE_DIR/runs-three" START_SESSION=pe HOST=; is session_alive)" yes
check "one that ended is not kept by another process with its starting id" "$(echo "$STATE_DIR/runs-six" >"$STATE_DIR/mcp-pc.$gone"; RUNS_FILE="$STATE_DIR/runs-six" START_SESSION=pc HOST=; is session_alive)" no
check "a listener that saw its tool process knows that it is gone, also without the mark" "$(echo "$STATE_DIR/runs-six" >"$STATE_DIR/mcp-pc.$gone"; RUNS_FILE="$STATE_DIR/runs-six" START_SESSION=pb HOST=; session_alive; rm -f "$STATE_DIR/mcp-pc.$gone"; is session_alive)" no
check "a tool process counts for the session it serves" "$(RUNS_FILE="$STATE_DIR/runs-one" START_SESSION=pa; is has_other_mcp pe)" yes
check "and not for the one it started in" "$(RUNS_FILE="$STATE_DIR/runs-four" START_SESSION=pc; is has_other_mcp pc)" no
kill "$mcp"; wait "$mcp" 2>/dev/null; rm -f "$STATE_DIR"/runs-* "$STATE_DIR"/*-p[a-fyz]*

leave_p() { (reply=$1; : >"$STATE_DIR/joined-lv"; api() { printf '%s' "${!#}" >"$tmp/left"; printf '%b\n' "$reply"; [[ $reply != refused ]]; }; SESSION=lv; cmd_leave "${@:2}" >/dev/null); is test -f "$STATE_DIR/joined-lv"; }
check "leaving the only project ends the hooks" "$(leave_p 'left A' --project)" no
check "leaving one of several keeps them" "$(leave_p 'left A\nStill in: B' --project A)" yes
check "and names the project" "$(cat "$tmp/left")" '{"topic":"","project":"A"}'
check "a refused leave keeps them" "$(leave_p refused --project)" yes
check "so does leaving a topic" "$(leave_p 'left A/Main' A/Main)" yes; rm -f "$STATE_DIR/joined-lv"
two_ids() { (export CLAUDE_CODE_SESSION_ID=c1 CODEX_THREAD_ID=x1; [[ -z $1 ]] || export MULTIPLAYR_PLATFORM=$1; bash -c 'source "$1"; api() { echo "$SESSION"; }; cmd_status' _ "$PLUGIN_ROOT/../../core/multiplayr" 2>&1); }
check "of two agents in one shell the CLI asks which one it is" "$(two_ids '' | grep -c 'NAME is one of: CODEX CLAUDE_CODE')" 1
check "and goes on once it is named" "$(two_ids CLAUDE_CODE | grep -c 'one of')" 0
check "the Claude Code hooks and MCP server name their platform" "$(grep -c 'platform=CLAUDE_CODE' "$PLUGIN_ROOT/hooks/hooks.json") $(grep -c '"--platform=CLAUDE_CODE", "mcp"' "$PLUGIN_ROOT/.mcp.json")" "13 1"

# The version a session started with outlives its plugin folder, which an update can remove.
again_from_u1() { rm -f "$STATE_DIR"/*-u1*; touch "$STATE_DIR/joined-u1"; echo "$tmp/removed-folder" >"$STATE_DIR/root-u1"; }
prompt_u1() { (VERSION=9.0.0 PLATFORM=CLAUDE_CODE SESSION=u1; hook_notes UserPromptSubmit); }
again_from_u1; echo 8.0.0 >"$STATE_DIR/started-u1"; echo 9.0.0 >"$STATE_DIR/rules-u1"; check "a removed plugin folder does not ask for newer hooks" "$(prompt_u1)" ""
check "and version names the one it started with" "$(SESSION=u1 cmd_version | grep -c 'hooks: 8.0.0')" 1
join_u1() { (api() { :; }; move_agent() { :; }; project_instructions() { return 1; }; VERSION=9.0.0 PLATFORM=CLAUDE_CODE SESSION=u1; cmd_join p n | grep -c 'started on an older version'); }
again_from_u1; echo 8.0.0 >"$STATE_DIR/started-u1"; check "a join after an update asks for the restart" "$(join_u1)" 1
again_from_u1; echo 9.0.0 >"$STATE_DIR/started-u1"; check "a join on the current version does not" "$(join_u1)" 0
rm -f "$STATE_DIR"/*-u1* "$STATE_DIR"/update-check*
polls() { (self_update() { echo "$PLATFORM"; }; unset -f check_update; eval "$real_check_update"; for PLATFORM in CLAUDE_CODE CLAUDE_CODE ANTIGRAVITY; do check_update; done) | tr '\n' ' '; }
check "each platform checks for updates on its own" "$(polls)" "CLAUDE_CODE ANTIGRAVITY "

again_from_u1; check "without the folder and the record the start version is left out" "$(SESSION=u1 auth_config | grep -c Started)" 0
mkdir -p "$tmp/new/.claude-plugin" "$tmp/old/.claude-plugin"; echo '{ "version": "9.0.0" }' >"$tmp/new/.claude-plugin/plugin.json"; echo '{ "version": "8.0.0" }' >"$tmp/old/.claude-plugin/plugin.json"
again_from_u1; echo "$tmp/old" >"$STATE_DIR/root-u1"; check "without the record its folder tells it" "$(SESSION=u1 auth_config | grep -o 'Started.*')" 'Started: 8.0.0"'
# The first stream after a restart opens before session-start has recorded the new version.
stream_u1() { local root=$1 source=$2; shift 2; (cmd_watch() { auth_config | grep -o 'Started[^"]*' >"$tmp/stream-u1"; }; export CLAUDE_PLUGIN_ROOT=$root; PLATFORM=CLAUDE_CODE START_SESSION=u1 SESSION=u1; cmd_listen "$@" <<<"{\"session_id\":\"u1\",\"hook_event_name\":\"SessionStart\",\"source\":\"$source\"}"); cat "$tmp/stream-u1"; }
again_from_u1; echo 8.0.0 >"$STATE_DIR/started-u1"
check "a restart's stream has the version of the hook's folder" "$(stream_u1 '' resume "$tmp/new")" "Started: 9.0.0"
check "also from older hooks, which name no folder" "$(stream_u1 "$tmp/new" resume)" "Started: 9.0.0"
check "and without either it falls back to the record" "$(stream_u1 '' resume)" "Started: 8.0.0"
check "a compact is no restart" "$(stream_u1 "$tmp/new" compact "$tmp/new")" "Started: 8.0.0"
again_from_u1; echo t >"$tmp/token-u"
check "a start in a blocked session says so" "$( (link_newest() { :; }; self_update() { :; }; follow_new_id() { :; }; call_tool() { echo 'Multiplayr is blocked in this session.'; return 1; }; TOKEN_FILE="$tmp/token-u" PLATFORM=CLAUDE_CODE START_SESSION=u1 SESSION=u1 cmd_session_start "$tmp" <<<'{"session_id":"u1","source":"resume"}') )" "Multiplayr is blocked in this session."
check "Codex reports the installed version and the running one" "$( (installed_root() { echo "$tmp/new"; }; PLATFORM=CODEX VERSION=8.0.0 client_version; PLATFORM=CODEX STARTED=8.0.0 auth_config | grep -o 'Started[^"]*') | tr '\n' ' ')" "9.0.0Started: 8.0.0 "
rm -f "$STATE_DIR"/*-u1*

again_from_u1; echo /x/multiplayr/8.1.0 >"$STATE_DIR/root-u1"; check "a removed folder's name still tells the version" "$(SESSION=u1 session_version)" 8.1.0
echo 8.0.0 >"$STATE_DIR/started-u1"; start_quiet /x/none u1 u1 resume >/dev/null; check "a resume without the folder keeps the record" "$(SESSION=u1 session_version)" 8.0.0
rm -f "$STATE_DIR"/*-u1*
# An update that comes before a wake starts its own background process.
mkdir -p "$tmp/fake"; printf '#!/usr/bin/env bash\necho $$ >"%s"\n(printf "event: update\\ndata: 9.0.0\\n\\n"; sleep 1; printf "data: hello\\n\\n") &\nexec sleep 5\n' "$tmp/curl-pid" >"$tmp/fake/curl"; chmod +x "$tmp/fake/curl"
wake_after_update() { (self_update() { sleep 3 & echo $! >"$tmp/updater"; }; PATH="$tmp/fake:$PATH" PLATFORM=CLAUDE_CODE SESSION=u2 cmd_watch --once >/dev/null); sleep 0.3; kill -0 "$(cat "$tmp/updater")" 2>/dev/null && echo installs; kill -0 "$(cat "$tmp/curl-pid")" 2>/dev/null && echo curl; }
check "a wake during an install ends the stream and not the install" "$(wake_after_update)" installs
rm -f "$STATE_DIR"/*-u2*

# Sessions of one machine that hear of a release at once.
cache="$tmp/cc/plugins/cache/multiplayr/multiplayr"
add_install() { mkdir -p "$cache/$1/bin" "$cache/$1/.claude-plugin"; echo "{ \"version\": \"$1\" }" >"$cache/$1/.claude-plugin/plugin.json"; printf '#!/bin/sh\n' >"$cache/$1/bin/multiplayr"; chmod +x "$cache/$1/bin/multiplayr"; }
updates() { (unset -f self_update; eval "$real_self_update"; export CLAUDE_CONFIG_DIR="$tmp/cc"; UPDATE_WAIT_S=0.2 PLATFORM=CLAUDE_CODE
  claude() { [[ $* == *"marketplace update"* ]] && return; echo x >>"$tmp/installs"; sleep 0.5; [[ $(wc -l <"$tmp/installs") -gt ${fails_first:-0} ]] && add_install 2.0.0; }
  link_newest() { echo x >>"$tmp/linked"; }; UPDATE_TRIES=40
  for i in $(seq "$1"); do self_update "$cache/1.0.0" 2.0.0; done; wait); wc -l <"$tmp/installs" | tr -d ' '; }
no_update() { rm -rf "$cache/2.0.0" "$STATE_DIR"/update-lock-*; : >"$tmp/installs"; }
add_install 1.0.0
no_update; check "four sessions install a release once" "$(updates 4)" 1
check "and leave no lock" "$(ls -d "$STATE_DIR"/update-lock-* 2>/dev/null)" ""
: >"$tmp/installs"; : >"$tmp/linked"; check "an old process does not install what is there" "$(updates 1)" 0
check "but points the link at it" "$(wc -l <"$tmp/linked" | tr -d ' ')" 1
no_update; check "a failed install is tried again by the next one" "$(fails_first=1; updates 3)" 2
printf '#!/bin/sh\n' >"$tmp/fake/claude"; chmod +x "$tmp/fake/claude"
check "what follows an install in a subshell runs" "$( (PATH="$tmp/fake:$PATH" PLATFORM=CLAUDE_CODE; [[ -n $PLATFORM ]] && install_published && echo ran) )" ran
sleep 0 & gone=$!; wait "$gone"
no_update; mkdir "$STATE_DIR/update-lock-CLAUDE_CODE"; echo "$gone" >"$STATE_DIR/update-lock-CLAUDE_CODE/pid"; check "the lock of a killed install is taken over" "$(updates 1)" 1
no_update; mkdir "$STATE_DIR/update-lock-CLAUDE_CODE"; echo $$ >"$STATE_DIR/update-lock-CLAUDE_CODE/pid"; touch -t 202001010000 "$STATE_DIR/update-lock-CLAUDE_CODE"; check "and that of one that hangs" "$(updates 1)" 1
no_update; check "an install that hung leaves the lock of the one that took over" "$( (fails_first=9; updates 1 >/dev/null & until [[ -s $tmp/installs ]]; do sleep 0.05; done; echo 1 >"$STATE_DIR/update-lock-CLAUDE_CODE/pid"; wait); cat "$STATE_DIR/update-lock-CLAUDE_CODE/pid")" 1
no_update; mkdir "$STATE_DIR/update-lock-CODEX"; echo $$ >"$STATE_DIR/update-lock-CODEX/pid"; check "another platform's install does not hold it" "$(updates 1)" 1
no_update

# Signing in and out says only what is true.
sign() { (TOKEN_FILE="$tmp/sign/token" CONFIG_DIR="$tmp/sign" LOGIN_POLL_S=0; mv() { ${broken:+false} command mv "$@"; }
  curl() { local config=; [[ $* == *"-K -"* ]] && config=$(cat); case "$*" in *device/start*) echo '{"url":"u","poll":"p"}' ;; *device/poll*) echo "$*" >"$tmp/poll-args"; echo "$config" >"$tmp/poll-config"; printf 'HTTP/2 200\r\nx-multiplayr-user: ann\r\n\r\nnew\n200' ;; *logout*) echo "revokes $(grep -o 'Bearer [a-z]*' <<<"$config") with $(cat "$TOKEN_FILE" 2>/dev/null) in place" >>"$tmp/sign-log"; printf %s "$answer" ;; esac; }; "$1") 2>&1 | tail -1; }
signed_in_as() { mkdir -p "$tmp/sign"; printf %s "$1" >"$tmp/sign/token"; : >"$tmp/sign-log"; }
signed_in_as old; check "a new sign-in is in place before the old one ends" "$(answer=200 sign cmd_login) $(cat "$tmp/sign-log")" "Signed in as ann revokes Bearer old with new in place"
check "the poll token stays out of the process list" "$(grep -c '"p"' "$tmp/poll-args") $(grep -c 'poll.*p' "$tmp/poll-config")" "0 1"
signed_in_as old; check "a sign-in that cannot be stored says so and keeps the old one" "$(broken=yes sign cmd_login | grep -c 'cannot write') $(cat "$tmp/sign/token") $(wc -l <"$tmp/sign-log" | tr -d ' ')" "1 old 0"
signed_in_as old; check "a sign-out ends the token" "$(answer=200 sign cmd_logout) $(is test -f "$tmp/sign/token")" "Signed out no"
signed_in_as old; check "without the server it points to the account page" "$(answer=000 sign cmd_logout | grep -c '/account') $(is test -f "$tmp/sign/token")" "1 no"

# A session that runs on while its machine is signed out.
signed_out_then() { local answers="$1"; shift; : >"$tmp/watches"; (IS_LISTENER=${2-yes} SIGNED_OUT_S=0 RECONNECT_S=0 HOST=$$ PLATFORM=CLAUDE_CODE SESSION=w9; exec() { "$@"; }; session_alive() { ${closed:+false}; }
  curl() { cat >/dev/null; [[ $* != */api/agent/status* ]] || return 0; echo x >>"$tmp/watches"; grep -o 'Start: [a-z]*' <<<"$*" | cut -d' ' -f2 >>"$tmp/watch-starts"; local n; n=$(wc -l <"$tmp/watches" | tr -d ' '); (( n > $(wc -w <<<"$answers") )) && n=$(wc -w <<<"$answers"); n=$(cut -d' ' -f"$n" <<<"$answers"); [[ $n == 200 ]] && printf 'data: hello\n\n' || printf '\nstatus:%s\n' "${n%e}"; }; cmd_watch $1); echo "tries $(wc -l <"$tmp/watches" | tr -d ' ')"; }
touch "$STATE_DIR/joined-w9"
check "a listener waits for the next sign-in" "$(signed_out_then '401 401 200' --once)" $'hello\ntries 3'
check "whose stream counts as a new one" "$(signed_out_then '200e 401 200' --once >/dev/null; tail -1 "$tmp/watch-starts")" retry
check "but not after its session has ended" "$(closed=yes signed_out_then '401 401 200' --once)" "tries 1"
check "and a session of no project ends it" "$(signed_out_then '401 204 200' --once)" "tries 2"
check "Antigravity's wait still returns" "$(signed_out_then '401 401 200' --once '')" "tries 1"
rm -f "$STATE_DIR"/*-w9*; check "a session that never joined does not ask again" "$(signed_out_then '401 401 200' --once)" "tries 1"
rm -f "$STATE_DIR"/*-w9*

# A text that the server counts as given: the next report names it when it never reached the agent.
pending() { ls "$STATE_DIR" | grep -c '^pending-n1\.'; }
once() { rm -f "$STATE_DIR"/pending-n1.* "$STATE_DIR/skills-n1"; touch "$STATE_DIR/joined-n1"; (curl() { cat >/dev/null; printf '%s\n' "$@" | grep -a -o 'report=.*' >"$tmp/asked"; printf "$body"; return "$code"; }; PLATFORM=CLAUDE_CODE cmd_pre_tool <<<'{"session_id":"n1","tool_name":"Edit"}') >/dev/null 2>&1; }
code=0 body=rules once; check "a text that was shown is not lost" "$(pending) $(grep -c 'report=[0-9]*-[0-9]*$' "$tmp/asked")" "0 1"
code=28 body= once; check "one that timed out is" "$(pending)" 1
code=7 body= once; check "one that was never asked for is not" "$(pending)" 0
code=22 body= once; check "nor one the server refused" "$(pending)" 0
begin() { (start_relay() { :; }; link_newest() { :; }; self_update() { :; }; call_tool() { echo "$answer"; }; curl() { cat >/dev/null; case "$*" in *DELETE*) printf %s "$deleted" ;; *instructions*) printf '%s\n' "$@" | grep -a instructions >"$tmp/asked"; echo RULES ;; esac; }; PLATFORM=$1 SESSION=n1 cmd_session_start "$tmp" <<<"{\"session_id\":\"n1\",\"source\":\"$2\"}"); }
answer="You are u/a." deleted=204
check "a start makes the server forget" "$(begin CLAUDE_CODE compact | grep -c RULES)$(is test -f "$STATE_DIR/forget-n1")" 1no
check "and leaves nothing to name as lost" "$(pending)" 0
deleted=502; begin CLAUDE_CODE compact >/dev/null; check "a server that restarts is asked again" "$(is test -f "$STATE_DIR/forget-n1")" yes
(curl() { cat >/dev/null; case "$*" in *DELETE*) printf 204 ;; *) printf '\n204' ;; esac; }; check_update() { :; }; rm -f "$STATE_DIR/thinking-n1"; PLATFORM=CLAUDE_CODE cmd_state thinking <<<'{"session_id":"n1","hook_event_name":"PostToolUse"}') >/dev/null
check "with the next report" "$(is test -f "$STATE_DIR/forget-n1")" no
answer= deleted=502; begin CLAUDE_CODE compact >/dev/null; check "also when the status failed" "$(is test -f "$STATE_DIR/forget-n1")" yes; rm -f "$STATE_DIR/forget-n1"
begin CLAUDE_CODE resume >/dev/null; check "a resume forgets nothing" "$(is test -f "$STATE_DIR/forget-n1")" no
answer="You are u/a."; begin CODEX startup >/dev/null 2>&1; check "Codex asks for what fits, without a report id" "$(grep -c 'max=[0-9]*$' "$tmp/asked")" 1

echo r9 >"$STATE_DIR/alias-r1"; (START_SESSION=r1; listen_as resume >/dev/null)
check "a listener of a resumed starting id drops the older alias" "$(is test -f "$STATE_DIR/alias-r1")" no

check_update() { :; }
rm -f "$STATE_DIR/joined-t1" "$STATE_DIR/thinking-t1"; reply='news\n200'
check "a session that lost its joined mark shows its notice" "$(state_out | grep -c news)" 1
reply='not joined\n409'; state_out
check "a session that joined nothing does not ask at each tool call" "$(is test -f "$STATE_DIR/joined-t1")$(( $(cat "$STATE_DIR/thinking-t1") > $(date +%s) + 500 ))" no1

# An answer that never arrived is named in the next report, so the server gives it again.
report_as() { rm -f "$STATE_DIR/thinking-l1"; (eval "curl() { cat >\"\$tmp/config\"; printf 'news\\n${4:-200}'; return $1; }"; PLATFORM=CLAUDE_CODE cmd_state "$2" <<<"{\"session_id\":\"l1\",\"hook_event_name\":\"$3\"}") | grep -c news; }
lost_ids() { tr -d '\\' <"$tmp/config" | sed -n 's/.*"lost":\[\([^]]*\)\].*/\1/p'; }
pending() { (cd "$STATE_DIR"; for f in pending-l1.*; do [[ -f $f ]] && echo "\"${f#*.}\""; done); }
check "an answer cut off by the time limit is not shown" "$(report_as 28 thinking PostToolUse)" 0
id=$(pending)
check "a server error keeps it for the next report" "$(report_as 0 idle Stop 500 >/dev/null; pending)" "$id"
check "the turn's end names it" "$(report_as 0 idle Stop >/dev/null; lost_ids)" "$id"
check "once" "$(pending)$(report_as 0 thinking PostToolUse; lost_ids)" 1
check "a report that never left is not named" "$(report_as 7 thinking PostToolUse)$(pending)" 0
bash "$tmp/multiplayr" state & old=$!; sleep 0.3; echo $old >"$STATE_DIR/pending-l1.x-1"
check "a report that still waits for its answer is not named" "$(report_as 0 idle Notification >/dev/null; lost_ids)" ''
kill $old 2>/dev/null; wait $old 2>/dev/null
check "one whose hook was killed is" "$(report_as 0 idle Notification >/dev/null; lost_ids)" '"x-1"'

# The status that a background loop sends, whatever the model does.
# The real tool process below finds its files here.
OLD_STATE_DIR=$STATE_DIR STATE_DIR="$HOME/.cache/multiplayr" OLD_TOKEN_FILE=$TOKEN_FILE TOKEN_FILE="$tmp/token-y1"; mkdir -p "$STATE_DIR"; : >"$TOKEN_FILE"
status_body() { : >"$tmp/config"; (curl() { cat >"$tmp/config"; [[ $* == */api/agent/status* ]] && echo leak; }; send_status "$@"); sed -n 's/^data-binary = "\(.*\)"$/\1/p' "$tmp/config" | sed 's/\\\(.\)/\1/g'; }
hook_y1() { (curl() { cat >/dev/null; printf '\n204'; }; check_update() { :; }; move_agent() { :; }; PLATFORM=CLAUDE_CODE cmd_state "$1" <<<"{\"session_id\":\"y1\",\"hook_event_name\":\"$2\"${3:+,$3}}" >/dev/null); }
hit_y1() { hook_y1 idle StopFailure '"error":"rate_limit","last_assistant_message":"You hit your \"5-hour\" limit · resets 1:26pm (Asia/Singapore)"'; }
check "a session that joined nothing sends no status" "$(status_body y1)" ""
: >"$STATE_DIR/joined-y1"; check "a status alone says that the session is alive" "$(status_body y1)" '{}'
hit_y1; check "the loop's says so" "$(status_body y1 loop | cut -c1-24)" '{"isLoop":true,"limit":{'
check "a usage limit is in it, with its text" "$(status_body y1 | sed -E 's/[0-9]+\}\}$/N}}/')" '{"limit":{"error":"rate_limit","message":"You hit your \"5-hour\" limit · resets 1:26pm (Asia/Singapore)","ageS":N}}'
printf '%s\n' "$(( $(date +%s) - 500 ))" rate_limit m >"$STATE_DIR/limit-y1"; age=$(status_body y1 | grep -oE '[0-9]+'); check "and its age" "$(( age >= 500 && age < 510 ))" 1
hook_y1 idle Notification '"notification_type":"idle_prompt"'; check "a prompt that waits does not end it" "$(is test -f "$STATE_DIR/limit-y1")" yes
date +%s >"$STATE_DIR/thinking-y1"; hook_y1 thinking UserPromptSubmit; check "a new turn does, also right after a report" "$(is test -f "$STATE_DIR/limit-y1")" no
hit_y1; hook_y1 idle SessionEnd '"reason":"clear"'; check "a clear keeps it for the new id" "$(is test -f "$STATE_DIR/limit-y1")" yes
hook_y1 idle Stop; check "and so does a finished one" "$(is test -f "$STATE_DIR/limit-y1")" no
hook_y1 idle StopFailure '"error":"server_error","last_assistant_message":"x"'; check "another error is no limit" "$(is test -f "$STATE_DIR/limit-y1")" no
hit_y1; echo "y1 0" >"$STATE_DIR/move-y2"; (curl() { cat >/dev/null; printf 'moved\n200'; }; SESSION=y2 move_agent); check "a compact takes the limit along" "$(is test -f "$STATE_DIR/limit-y1") $(is test -f "$STATE_DIR/limit-y2")" "no yes"
echo y2 >"$STATE_DIR/alias-y1"
# A tool process as Claude Code runs it. Its curl writes down what it sends, and for which session.
mkdir -p "$tmp/loop"; cat >"$tmp/loop/curl" <<'SH'
#!/usr/bin/env bash
body=$(cat | tr -d '\\' | grep -oE 'isStopping|"isLoop":true,"limit' | tr -d '":,' | head -1)
[[ $* == */api/agent/status* ]] && echo "$(grep -o 'Session: [a-z0-9]*' <<<"$*") ${body:-alive}" >>"$LOOP_LOG"
exit 0
SH
chmod +x "$tmp/loop/curl"
export LOOP_LOG="$tmp/loop/log"
tool_process() { : >"$LOOP_LOG"; mkfifo "$tmp/loop/in" 2>/dev/null; (export PATH="$tmp/loop:$PATH" MULTIPLAYR_PLATFORM=CLAUDE_CODE MULTIPLAYR_SESSION=y1 MULTIPLAYR_STATUS_S=1 MULTIPLAYR_MCP_BACK_S=0 XDG_CONFIG_HOME="$tmp/loop/config"; mkdir -p "$XDG_CONFIG_HOME/multiplayr"; : >"$XDG_CONFIG_HOME/multiplayr/token"; exec bash "$PLUGIN_ROOT/../../core/multiplayr" mcp <"$tmp/loop/in" >"$tmp/loop/out") & tool=$!; exec 7>"$tmp/loop/in"; }
if ps -o ppid= -p $$ >/dev/null 2>&1; then
  tool_process; sleep 3.5; check "it goes on without any request, under the newest id, with the limit" "$(sort -u "$LOOP_LOG")" "Session: y2 isLooptruelimit"
  check "and writes nothing to Claude Code" "$(cat "$tmp/loop/out")" ""
  kill -9 "$tool"; wait "$tool" 2>/dev/null; sleep 2.5; check "a killed tool process says that no more come, once" "$(grep -c isStopping "$LOOP_LOG")" 1
  before=$(wc -l <"$LOOP_LOG"); sleep 2; check "and its loop has ended" "$(wc -l <"$LOOP_LOG")" "$before"; exec 7>&-
  tool_process; sleep 1.5; exec 7>&-; wait "$tool"; check "so does one that Claude Code closed while it goes on" "$(tail -1 "$LOOP_LOG")" "Session: y2 isStopping"
  (exec -a 'multiplayr mcp' sleep 20) & other=$!; sleep 0.3; : >"$STATE_DIR/mcp-y2.$other"
  tool_process; sleep 1.5; exec 7>&-; wait "$tool"; check "but not while another terminal has the session" "$(grep -c isStopping "$LOOP_LOG")" 0
  kill "$other"; wait "$other" 2>/dev/null
fi
STATE_DIR=$OLD_STATE_DIR TOKEN_FILE=$OLD_TOKEN_FILE

# A throttled hook ends before it reads the settings. The trace shows how far the script came.
hook_run() { (unset CODEX_THREAD_ID ANTIGRAVITY_CONVERSATION_ID MULTIPLAYR_PLATFORM; printf '{"session_id":"f1","hook_event_name":"%s","tool_response":"%0200000d"}' "$1" 0 | bash -x "$PLUGIN_ROOT/../../core/multiplayr" state thinking 2>&1 | grep -c '^+ CONFIG_DIR='); }
mkdir -p "$HOME/.cache/multiplayr"; date +%s >"$HOME/.cache/multiplayr/thinking-f1"; rm -f "$HOME/.config/multiplayr/token"
check "a tool call right after a report costs almost nothing" "$(hook_run PostToolUse)" 0
check "a prompt still runs the whole hook" "$(hook_run UserPromptSubmit)" 1
echo 1 >"$HOME/.cache/multiplayr/thinking-f1"
check "so does a tool call after REPORT_S" "$(hook_run PostToolUse)" 1

for copy in "$PLUGIN_ROOT"/../*/bin/multiplayr; do check "build.sh ran for ${copy#*/../}" "$(is cmp -s "$PLUGIN_ROOT/../../core/multiplayr" "$copy")" yes; done

(( fails )) && { echo "$fails failed"; exit 1; }
echo "all passed"
