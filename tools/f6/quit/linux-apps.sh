set -euo pipefail
scripts/agent/film-linux-app before --before "$1" --out target/before
scripts/agent/film-linux-app after --out target/after
mkdir -p target/apps
for side in before after; do cp "target/$side/libardia_app_host.so" "target/apps/$side.so"; done
ls -la target/apps
