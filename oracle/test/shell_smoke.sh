#!/bin/sh
# Smoke test of the shell in a pseudo-terminal, against the scripted model:
# type a stub at the prompt, submit it, accept the proposed properties,
# read, and quit with :q. Checks the session's files and what was drawn.
# Timing-based (keys are sent with pauses), so it takes about two minutes.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd -P)"
work="$(mktemp -d)"
pid=""
trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$work"' EXIT

node - "$work/script.json" <<'EOF'
const fs = require("node:fs");
const props = [
  'test "the total of nothing is 0" do',
  '  assert (total([]) == 0)',
  'end',
].join("\n");
const fn_ = (body) => "```march\nfn total(xs : List(Int)) : Int do\n  " + body + "\nend\n```";
fs.writeFileSync(process.argv[2], JSON.stringify([
  { thinking: "The empty case.\n  It must be zero.", answer: "```march\n" + props + "\n```" },
  { thinking: "Fold from zero.", answer: fn_("List.fold_left(xs, 0, fn (acc, x) -> acc + x)") },
]));
EOF

(node "$here/test/fake_lm.mjs" "$work/script.json" "$work/requests.jsonl" >"$work/fake.log" 2>&1 &)
port=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
  port="$(sed -n 's/^listening \([0-9]*\) .*/\1/p' "$work/fake.log")"
  pid="$(sed -n 's/^listening [0-9]* \([0-9]*\)/\1/p' "$work/fake.log")"
  [ -n "$port" ] && break
  sleep 0.2
done
[ -n "$port" ] || { echo "the stand-in model did not start"; exit 1; }

MARCH="${MARCH:-$(command -v march || echo "$HOME/.march/bin/march")}"
export MARCH HOME="$work/home" ORACLE_LM_PORT="$port"
mkdir -p "$HOME"
{
  sleep 20                                   # the shell starting up
  printf 'doc "The sum of the numbers in xs."\r'
  printf 'fn total(xs : List(Int)) : Int do'
  sleep 1; printf '\033'; sleep 1            # Esc, alone
  printf '\r'                                # Enter in normal mode: submit
  sleep 40; printf 'y'                       # accept the proposed properties
  sleep 60; printf 'L'; sleep 2              # fold something while reading
  printf 'i'; sleep 2                        # back to the prompt
  printf '\033'; sleep 1; printf ':q\r'      # quit
  sleep 5
} | script -q /dev/null "$here/oracle" >"$work/screen.raw" 2>&1 || true

sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g' "$work/screen.raw" >"$work/screen.txt"
session="$(ls -d "$HOME"/.bobert/sessions/* 2>/dev/null | head -1)"

failures=0
expect() { # expect <description> <file> <fixed string>
  if [ -f "$2" ] && grep -qF -- "$3" "$2"; then echo "pass  $1"; else echo "FAIL  $1"; failures=$((failures + 1)); fi
}
expect "a session directory and log were made"   "$session/session.log" "bobert · the Oracle's shell"
expect "the entry became a stub"                 "$session/total.stub" 'fn total(xs : List(Int)) : Int do'
expect "the accepted properties joined the stub" "$session/total.stub" 'test "the total of nothing is 0" do'
expect "the function was accepted"               "$session/session.log" "accepted: $session/total.march"
expect "the module holds the right code"         "$session/total.march" "List.fold_left(xs, 0, fn (acc, x) -> acc + x)"
expect "the unread jump happened"                "$work/screen.txt" "unread lines"
expect "the status line showed the model writing" "$work/screen.txt" "writing"

if [ "$failures" -ne 0 ]; then
  echo "--- session log"; cat "$session/session.log" 2>/dev/null | tail -40
  echo "--- end of screen"; tail -c 3000 "$work/screen.txt"
  exit 1
fi
