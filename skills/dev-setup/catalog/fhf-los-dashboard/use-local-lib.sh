#!/usr/bin/env bash
# Install @fhf/fhf-react-components from a local clone instead of AWS CodeArtifact.
#
#   use-local-lib.sh <dashboard-dir>          # build local lib, point the dashboard at it, yarn install
#   use-local-lib.sh <dashboard-dir> --undo   # go back to the CodeArtifact version
#
# The lib clone is expected next to the dashboard (<workspace>/fhf-react-components)
# and is cloned there if missing. LIB_DIR overrides that location.
# Changes package.json and yarn.lock locally: never commit them.
set -euo pipefail

[[ $# -ge 1 && -f "$1/package.json" ]] || { echo "usage: $0 <dashboard-dir> [--undo]" >&2; exit 64; }
PKG="@fhf/fhf-react-components"
REPO_URL="https://github.com/treacyandcoventures/fhf-react-components.git"
ROOT="$(cd "$1" && pwd)"; shift
LIB_DIR="${LIB_DIR:-$(dirname "$ROOT")/fhf-react-components}"
TARBALL_REL="./.local-libs/fhf-react-components.tgz"

# Yarn reads these from .yarnrc.yml even when the registry is never contacted.
export FHF_COMPONENTS_CODEARTIFACT_URL="${FHF_COMPONENTS_CODEARTIFACT_URL:-https://unused.invalid/}"
export FHF_COMPONENTS_CODEARTIFACT_TOKEN="${FHF_COMPONENTS_CODEARTIFACT_TOKEN:-unused}"
# A CI=true shell makes yarn refuse to update the lockfile.
export YARN_ENABLE_IMMUTABLE_INSTALLS=false

# ── Helpers ──
say() { printf '[local-lib] %s\n' "$*"; }
cd "$ROOT"

# ── --undo: restore package.json / yarn.lock ──
if [[ "${1:-}" == "--undo" ]]; then
  git checkout -- package.json yarn.lock
  rm -rf .local-libs
  say "package.json and yarn.lock restored. Run 'yarn install' with CodeArtifact credentials to reinstall the published lib."
  exit 0
fi

# ── 1. Which lib version does the dashboard expect? ──
# (if package.json already points at the local tarball, read it from HEAD)
locked=$(node -p "require('./package.json').dependencies['$PKG']")
if [[ "$locked" == file:* ]]; then
  locked=$(git show HEAD:package.json | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>console.log(JSON.parse(s).dependencies['$PKG']))")
fi
say "dashboard expects $PKG $locked"

# ── 2. Make sure the lib is cloned, at that same version ──
if [[ ! -d "$LIB_DIR/.git" ]]; then
  say "no clone at $LIB_DIR — cloning $REPO_URL"
  git clone --quiet "$REPO_URL" "$LIB_DIR"
fi

local_ver=$(node -p "require('$LIB_DIR/package.json').version")
if [[ "$local_ver" != "$locked" ]]; then
  say "VERSION MISMATCH: local clone is $local_ver, dashboard needs $locked."
  say "Update the clone (e.g. 'git -C $LIB_DIR pull --ff-only' on master) or check out the commit that has version $locked, then re-run."
  exit 2
fi
say "local clone is $local_ver — OK"

# ── 3. Build the lib and pack it into .local-libs/ (git-ignored locally) ──
mkdir -p .local-libs
LOG="$ROOT/.local-libs/setup.log"; : > "$LOG"
run() { if ! "$@" >>"$LOG" 2>&1; then say "FAILED: $* — last lines of $LOG:"; tail -25 "$LOG"; exit 1; fi; }

say "building lib (yarn install + build)…"
( cd "$LIB_DIR" && run yarn install && run yarn build )
grep -qxF ".local-libs/" .git/info/exclude 2>/dev/null || echo ".local-libs/" >> .git/info/exclude
( cd "$LIB_DIR" && run yarn pack --out "$ROOT/${TARBALL_REL#./}" )
say "packed to $TARBALL_REL"

# ── 4. Point the dashboard at the tarball (dependency + resolution) ──
node -e "
const fs=require('fs');const p=JSON.parse(fs.readFileSync('package.json','utf8'));
p.dependencies['$PKG']='file:$TARBALL_REL';
p.resolutions=Object.assign({},p.resolutions,{'$PKG':'file:$TARBALL_REL'});
fs.writeFileSync('package.json',JSON.stringify(p,null,2)+'\n');"

# ── 5. Install and confirm ──
say "yarn install…"
run yarn install
installed=$(node -p "require('./node_modules/$PKG/package.json').version")
say "installed $PKG $installed from local build"
say "REMINDER: package.json and yarn.lock are modified for local use — do not commit them. Undo: $0 $ROOT --undo"
