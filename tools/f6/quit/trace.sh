set -uo pipefail
scripts/agent/film-linux-app after --out target/after || exit 1
sed -e 's/for side in before after; do/for side in after; do/g' -e 's/for one in letter warned; do/for one in letter; do/' tools/f6/quit/linux-film.sh > "$HOME/t.sh"
python3 - "$HOME/t.sh" <<'P'
import sys
p=sys.argv[1]; s=open(p).read()
s=s[:s.index("mac=$(find")]
s="\n".join(l for l in s.split("\n") if "before.so" not in l and "stitch.py" not in l)
s=s.replace('$(find "$work/apps" -name $side.so | head -1)','target/after/libardia_app_host.so').replace('{before,after}','after')
open(p,"w").write(s)
P
bash "$HOME/t.sh"; echo "--- trace"; grep "F6 " target/film/letter/after-app.log
grep -q "F6 " target/film/letter/after-app.log
