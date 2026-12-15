#!/usr/bin/env bash
# Checks the multiplayr script's JSON parsing, version comparison, install linking and token handling. Run: tests/test.sh
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CONFIG_DIR XDG_CONFIG_HOME ANTIGRAVITY_CONVERSATION_ID CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID MULTIPLAYR_PLATFORM MULTIPLAYR_SESSION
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
check "Antigravity reports its own folder, not the link" "$(PLATFORM=ANTIGRAVITY VERSION=0.4.9 client_version)" 0.4.9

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

check "--platform names the platform" "$(bash -c 'source "$1" --platform=ANTIGRAVITY; echo "$PLATFORM"' _ "$(dirname "$0")/../core/multiplayr")" ANTIGRAVITY
check "--platform reaches child processes" "$(bash -c 'source "$1" --platform=CODEX; bash -c "echo \$MULTIPLAYR_PLATFORM"' _ "$(dirname "$0")/../core/multiplayr")" CODEX

# The wake stream installs an announced update and prints only the wake lines.
curl() { printf 'event: update\ndata: 9.9.9\n\ndata: wake one\n\nstatus:204\n'; }
self_update() { echo "$2" >"$tmp/announced"; }
check "update event prints no wake line" "$(SESSION=s cmd_watch)" "wake one"
check "update event installs the announced version" "$(cat "$tmp/announced")" 9.9.9
unset -f curl self_update

(( fails )) && { echo "$fails failed"; exit 1; }
echo "all passed"
