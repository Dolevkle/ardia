set -euo pipefail
scripts/agent/film-macos-app before --before "$1" --out target/before
scripts/agent/film-macos-app after --out target/after
mkdir -p target/apps
for side in before after; do ditto -c -k --keepParent "target/$side/Ardia.app" "target/apps/$side.zip"; done
ls -la target/apps
