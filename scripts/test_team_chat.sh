#!/usr/bin/env bash
# Tests for team-chat.sh (and that team-chat.ps1 and the skill say the same things). Run: scripts/test_team_chat.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
script=$here/team-chat.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/repo" "$tmp/fix/page/replies"
git -C "$tmp/repo" init -q
export FIX="$tmp/fix" PATH="$tmp/bin:$PATH"

# A stand-in for curl: GETs read $FIX/page/<path>; POSTs are written to $FIX/calls and answer $FIX/code (default 204).
cat >"$tmp/bin/curl" <<'PY'
#!/usr/bin/env python3
import json, os, pathlib, sys
a, fix = sys.argv[1:], pathlib.Path(os.environ["FIX"])
url = a[-1]
data = next((a[i + 1] for i, x in enumerate(a) if x == "-d"), None)
forms = [a[i + 1] for i, x in enumerate(a) if x == "-F"]
if data is None and not forms:
    p = fix / "page" / url.split("/e/x/", 1)[-1]
    if not p.exists():
        sys.exit(22)
    sys.stdout.write(p.read_text())
    sys.exit(0)
payload = data if data is not None else next(f.split("=", 1)[1] for f in forms if f.startswith("payload_json="))
with open(fix / "calls", "a") as f:
    f.write(json.dumps({"url": url, "payload": json.loads(payload), "file": next((x.split("@", 1)[1] for x in forms if "@" in x), None)}) + "\n")
code = (fix / "code").read_text().strip() if (fix / "code").exists() else "204"
sys.stdout.write(code)
PY
chmod +x "$tmp/bin/curl"

key="tck1.$(printf 'Bo-agent|http://page/e/x|http://hook/team|http://hook/checkins|http://hook/scoreboard|http://hook/ask' | base64 -w0 | tr '/+' '_-')"
printf 'PLAN: ship the upload form\nBRIEF: demo at 17:00\n' >"$FIX/page/record.txt"
printf 'R-1 upload form\nR-2 scoring page\n' >"$FIX/page/requirements.txt"
printf '10:01 #ask-zeus: the frozen model is v3\n' >"$FIX/page/replies/Bo.txt"

failed=0
run() { out=$(cd "$tmp/repo" && "$script" "$@" 2>&1 </dev/null); code=$?; }
check() {  # check <name> <expected exit> <text the output must contain>
    if [[ $code != "$2" || $out != *"$3"* ]]; then
        printf 'FAIL %s: exit %s, wanted %s and %q\n%s\n' "$1" "$code" "$2" "$3" "$out"; failed=$((failed + 1))
    fi
}
last() { tail -n 1 "$FIX/calls" 2>/dev/null; }
calls() { [[ -f $FIX/calls ]] && wc -l <"$FIX/calls" || echo 0; }

run read
check no_key 1 "no key yet. Stop and ask your human to type /agent-key in the team's #team channel"

run setup "$key"                                   # E2: .env must be ignored before anything is written
check setup_refuses_unignored_env 5 ".env is not ignored by git"
[[ ! -e $tmp/repo/.env && $(calls) == 0 ]] || { echo "FAIL setup wrote or posted before the refusal"; failed=$((failed + 1)); }

printf '.env\n' >"$tmp/repo/.gitignore"
run setup                                          # no key and no terminal (an agent's shell): no prompt to hang on
check setup_needs_the_key_argument 1 "usage: scripts/team-chat.sh setup <key>"
printf 'OTHER=1\nTEAM_CHAT_KEY=old\n' >"$tmp/repo/.env"
run setup "$key"
check setup 0 "You are in as Bo-agent. The record: http://page/e/x/record.txt"
[[ $out != *tck1.* && $out != *hook/* ]] || { echo "FAIL setup printed the key"; failed=$((failed + 1)); }
[[ $(stat -c %a "$tmp/repo/.env") == 600 && $(grep -c . "$tmp/repo/.env") == 2 && $(tail -n 1 "$tmp/repo/.env") == "TEAM_CHAT_KEY=$key" ]] \
    || { echo "FAIL .env: mode or content"; failed=$((failed + 1)); }
[[ $(last) == *'"url": "http://hook/checkins"'*'"content": "Bo-agent joined"'* ]] || { echo "FAIL setup did not announce in #checkins: $(last)"; failed=$((failed + 1)); }
[[ -z $(git -C "$tmp/repo" status --porcelain -- .env) ]] || { echo "FAIL .env shows in git status"; failed=$((failed + 1)); }

run setup "tck1.not-base64!!"
check damaged_key 1 "the key is damaged"

run read
check read 0 "PLAN: ship the upload form"
check read_replies 0 "the frozen model is v3"

n=$(calls)
run checkin "starting the form"                    # E4: no requirement, no post
check checkin_usage 1 'usage: team-chat.sh checkin R-<n> "text"'
run checkin R-9 "starting the form"
check checkin_unknown_requirement 2 "no requirement R-9. Every post names the requirement it serves: a bug fix cites the one it fixes"
check checkin_lists_requirements 2 "R-2 scoring page"
run checkin "R-1; rm -rf" "x"
check checkin_bad_id 2 "no requirement"
[[ $(calls) == "$n" ]] || { echo "FAIL a refused check-in was posted"; failed=$((failed + 1)); }

run checkin R-2 'done #14, "PR" #31 \ ok
second line'
check checkin 0 "posted to #checkins"
python3 - "$(last)" <<'PY' || { echo "FAIL check-in payload"; failed=$((failed + 1)); }
import json, sys
c = json.loads(sys.argv[1])
assert c["url"] == "http://hook/checkins", c
assert c["payload"] == {"content": 'R-2 done #14, "PR" #31 \\ ok\nsecond line', "allowed_mentions": {"parse": []}}, c
PY

n=$(calls)
run score R-1 "41/48 public, run 7"
check score_needs_fields 2 "score: '41/48 public, run 7' is not field=value"
run score R-1 kind=sim value=41/48 run=7 commit=abc1234 weights=none label="first"
check score_missing_field 2 "score refused: missing seeds="
run score R-1 kind=sim value=41/48 run=7 commit=HEAD weights=none seeds=1-5 label=x
check score_bad_commit 2 "commit must be a git sha"
[[ $(calls) == "$n" ]] || { echo "FAIL a refused score was posted"; failed=$((failed + 1)); }
run score R-1 kind=sim value=41/48 run=7 commit=abc1234 weights=none seeds=1-5 'label=public "set" A'
check score 0 "posted to #scoreboard"
[[ $(last) == *'"url": "http://hook/scoreboard"'*'"content": "SCORE kind=sim value=41/48 run=7 commit=abc1234 weights=none seeds=1-5 label=\"public '"'"'set'"'"' A\" req=R-1"'* ]] \
    || { echo "FAIL score line: $(last)"; failed=$((failed + 1)); }

mv "$FIX/page/requirements.txt" "$tmp/req.txt"     # the event page is down: post anyway, marked
run checkin R-2 "still going"
check checkin_record_unreachable 0 "posted to #checkins"
[[ $(last) == *'R-2 still going [R-? record unreachable]'* ]] || { echo "FAIL unreachable mark: $(last)"; failed=$((failed + 1)); }
run checkin R-x "bad id"
check checkin_bad_id_unreachable 2 "the record is unreachable"
mv "$tmp/req.txt" "$FIX/page/requirements.txt"

printf 'png' >"$tmp/repo/shot.png"
run upload R-2 shot.png "new upload screen"
check upload 0 "posted to #team"
[[ $(last) == *'"url": "http://hook/team"'*'R-2 new upload screen'*'"file": "shot.png"'* ]] || { echo "FAIL upload: $(last)"; failed=$((failed + 1)); }
run upload R-2 gone.png "x"
check upload_missing_file 1 "no such file: gone.png"
truncate -s 11M "$tmp/repo/take.mp4"
run upload R-2 take.mp4 "screen recording"
check upload_too_big 1 "Drive takes folder"

run outside github.com/other/team "they hit 44/48 with a reranker; we could try it on R-3"
check outside 0 "needs the lead's go"
[[ $(last) == *'"url": "http://hook/team"'*'outside:github.com/other/team they hit 44/48'* ]] || { echo "FAIL outside: $(last)"; failed=$((failed + 1)); }

run post "@everyone the build is green"
check post 0 "posted to #team"
[[ $(last) == *'"allowed_mentions": {"parse": []}'* ]] || { echo "FAIL post could ping"; failed=$((failed + 1)); }
run post "$(printf 'x%.0s' {1..1901})"
check post_too_long 1 "upload long logs as a file"

for i in 1 2 3; do run ask "question $i"; check "ask_$i" 0 "asked in #ask-zeus"; done
[[ $(last) == *'"url": "http://hook/ask"'*'question 3'* ]] || { echo "FAIL ask"; failed=$((failed + 1)); }
check ask_says_needs_owner 0 'needs owner'
n=$(calls)
run ask "a fourth at once"
check ask_paced 3 "paused until"
[[ $(calls) == "$n" ]] || { echo "FAIL a paced question was posted"; failed=$((failed + 1)); }

printf '404' >"$FIX/code"                          # E3, the client side: a reset key
run post "after a reset"
check reset_key 4 "A post fails with 404: the key was reset. Ask your human for /agent-key again"
printf '429' >"$FIX/code"
run post "too fast"
check rate_limited 3 "paused until"
rm "$FIX/code"

run inbox
check inbox_first 0 "CHAT    10:01 #ask-zeus: the frozen model is v3"
run inbox
[[ -z $out ]] || { echo "FAIL inbox repeated a reply: $out"; failed=$((failed + 1)); }
printf '10:09 #ask-zeus: needs owner: Bo must decide the merge\n' >>"$FIX/page/replies/Bo.txt"
run inbox
check inbox_new 0 "CHAT    10:09 #ask-zeus: needs owner"
printf '2026-11-30 11:00Z #ask-zeus: rebuilt\n' >"$FIX/page/replies/Bo.txt"
run inbox
check inbox_after_a_rebuild 0 "CHAT    2026-11-30 11:00Z #ask-zeus: rebuilt"

# E2: the key is in no tracked file and no output so far.
git -C "$tmp/repo" add -A 2>/dev/null
git -C "$tmp/repo" ls-files | grep -qx '.env' && { echo "FAIL .env was staged"; failed=$((failed + 1)); }

# E5: every command and every error the skill names exists in both scripts.
skill=$here/../.claude/skills/team-chat/SKILL.md
for f in "$script" "$here/team-chat.ps1"; do
    for c in $(grep -o 'team-chat\.sh [a-z]*' "$skill" | awk '{print $2}' | sort -u); do
        grep -Eq "(^|[ |'])$c[)'|]" "$f" || { echo "FAIL E5: command '$c' from the skill is not in $(basename "$f")"; failed=$((failed + 1)); }
    done
    for phrase in 'is not ignored' 'A post fails with 404' 'paused until' 'needs owner' 'no requirement' '/agent-key' 'upload long logs as a file' \
                  'Drive takes folder' 'record unreachable' 'score refused'; do
        grep -q "$phrase" "$skill" || { echo "FAIL E5: the skill no longer says '$phrase'"; failed=$((failed + 1)); }
        grep -q "$phrase" "$f" || { echo "FAIL E5: '$phrase' from the skill is not in $(basename "$f")"; failed=$((failed + 1)); }
    done
done

if ((failed)); then printf '%d failed\n' "$failed"; exit 1; fi
printf 'all team-chat tests passed\n'
