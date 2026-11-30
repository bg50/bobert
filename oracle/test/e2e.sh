#!/bin/sh
# End-to-end test of the Oracle's loop against a scripted model.
#
# The stand-in model (test/fake_lm.mjs) proposes properties, then answers
# with an ill-typed function, then a well-typed but wrong one, then a
# correct one. The real compiler and the real properties judge each
# answer. The test checks that every hook fired, that each rejection
# reached the model, and that the accepted module is what it should be.
# Takes about a minute (two property builds); needs node.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd -P)"
work="$(mktemp -d)"
pid=""
trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$work"' EXIT

cat >"$work/total.stub" <<'EOF'
doc "The sum of the numbers in xs."
fn total(xs : List(Int)) : Int do
EOF

node - "$work/script.json" <<'EOF'
const fs = require("node:fs");
const props = [
  'test "the total of nothing is 0" do',
  '  assert (total([]) == 0)',
  'end',
  '',
  'test "no total of non-negative numbers is negative" do',
  '  Check.all(Gen.list(Gen.int(0, 9)), fn xs ->',
  '    let t = total(xs)',
  '    t >= 0',
  '  end)',
  'end',
  '',
  'test "totals add over appending" do',
  '  Check.all(Gen.tuple2(Gen.list(Gen.int(0, 9)), Gen.list(Gen.int(0, 9))), fn pair -> do',
  '    let (a, b) = pair',
  '    total(List.append(a, b)) == total(a) + total(b)',
  '  end)',
  'end',
].join("\n");
const fn_ = (body) => "```march\nfn total(xs : List(Int)) : Int do\n  " + body + "\nend\n```";
fs.writeFileSync(process.argv[2], JSON.stringify([
  { thinking: "Properties first: the empty case, and additivity.", answer: "```march\n" + props + "\n```" },
  { thinking: "Return the list itself?", answer: fn_("xs") },
  { thinking: "Fold, starting from one.", answer: fn_("List.fold_left(xs, 1, fn (acc, x) -> acc + x)") },
  { thinking: "The empty total must be 0, so start from 0.", answer: fn_("List.fold_left(xs, 0, fn (acc, x) -> acc + x)") },
]));
EOF

# Started in a subshell so it is not this shell's job: killing it at the end
# then prints nothing.
(node "$here/test/fake_lm.mjs" "$work/script.json" "$work/requests.jsonl" >"$work/fake.log" 2>&1 &)
port=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
  port="$(sed -n 's/^listening \([0-9]*\) .*/\1/p' "$work/fake.log")"
  pid="$(sed -n 's/^listening [0-9]* \([0-9]*\)/\1/p' "$work/fake.log")"
  [ -n "$port" ] && break
  sleep 0.2
done
[ -n "$port" ] || { echo "the stand-in model did not start"; cat "$work/fake.log"; exit 1; }

ORACLE_LM_PORT="$port" "$here/oracle" --yes "$work/total.stub" >"$work/raw.log" 2>&1 || true
sed 's/\x1b\[[0-9;]*[mK]//g' "$work/raw.log" >"$work/out.log"

failures=0
expect() { # expect <description> <file> <fixed string>
  if grep -qF -- "$3" "$2"; then echo "pass  $1"; else echo "FAIL  $1"; failures=$((failures + 1)); fi
}
nth_request() { sed -n "${1}p" "$work/requests.jsonl" >"$work/request$1.json"; }

expect "proposed properties compile against the signature" "$work/out.log" "✓ properties compile against the signature"
expect "properties were added to the stub"                  "$work/total.stub" 'test "totals add over appending" do'
expect "round 1 is shown as a diff against the placeholder" "$work/out.log" 'todo("the Oracle has not written this yet")'
expect "the compiler rejects the ill-typed function"        "$work/out.log" "✗ march --check"
expect "a property refutes the wrong function"              "$work/out.log" "✗ properties"
expect "the correct function is accepted"                   "$work/out.log" "accepted: $work/total.march"
nth_request 3
expect "the compiler's error reached the model"             "$work/request3.json" "type_mismatch"
nth_request 4
expect "the counterexample reached the model"               "$work/request4.json" "This property does not hold"
expect "the accepted module is the correct one"             "$work/total.march" "List.fold_left(xs, 0, fn (acc, x) -> acc + x)"
expect "the accepted module is cap verified"                "$work/total.march" "cap verified"
expect "the person's doc is kept"                           "$work/total.march" 'doc "The sum of the numbers in xs."'
expect "a multi-line lambda missing its do was repaired"     "$work/out.log" "repaired, line"
expect "the repaired properties are the ones kept"           "$work/total.stub" "fn xs -> do"

if [ "$failures" -ne 0 ]; then
  echo "--- Oracle output"
  cat "$work/out.log"
  exit 1
fi
