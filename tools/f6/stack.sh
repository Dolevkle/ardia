set -uo pipefail; bad=0
for t in mac-mouse-move-cursor mac-text-replacement-without-waiting mac-page-menu-without-spelling-wait mac-correction-bubble-on-its-own-turn; do node --test packages/ardiacore/tests/$t.test.mjs > /tmp/$t.log 2>&1 || { bad=1; tail -30 /tmp/$t.log; }; echo "$t: $(grep -E '^ℹ (pass|fail|skipped)' /tmp/$t.log | tr '\n' ' ')"; done
node --test packages/ardiacore/tests/engine-key.test.mjs 2>&1 | grep -E '^ℹ (pass|fail)' || true
echo "bad $bad"; exit $bad
