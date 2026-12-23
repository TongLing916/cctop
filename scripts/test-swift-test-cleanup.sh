#!/bin/bash
set -euo pipefail

# Exercise the cleanup trap in an isolated copy, with no app or real disk image.
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
export TMPDIR="$root" PATH="$root:$PATH"
cp "$(dirname "$0")/run-swift-tests-isolated.sh" "$root/run.sh"
cat > "$root/xcodebuild" <<'STUB'
#!/bin/bash
mkdir -p "$HOME/Library/Developer/DVTDownloads/MetalToolchain/mounts/test"
exit "${BUILD_STATUS:-0}"
STUB
cat > "$root/stat" <<'STUB'
#!/bin/bash
if [[ $3 == */mounts/test && ${MOUNTED:-} == yes ]]; then
    echo 999999
else
    /usr/bin/stat "$@"
fi
STUB
cat > "$root/hdiutil" <<'STUB'
#!/bin/bash
[[ $1 == detach && $2 == "$TMPDIR"/cctop-tests-*/Library/Developer/DVTDownloads/MetalToolchain/mounts/test ]] || exit 2
touch "$TMPDIR/detached"
exit "${DETACH_STATUS:-0}"
STUB
chmod +x "$root"/{xcodebuild,stat,hdiutil}

run_test() {
    "$root/run.sh" test -project menubar/CctopMenubar.xcodeproj -scheme CctopMenubar \
        -configuration Debug -derivedDataPath menubar/build
}

export RUNNER_ENVIRONMENT=self-hosted
run_test
[[ ! -e "$root/detached" ]]
export MOUNTED=yes
run_test
[[ -f "$root/detached" ]]
rm "$root/detached"
if DETACH_STATUS=1 run_test; then exit 1; fi
[[ -f "$root/detached" ]]
rm "$root/detached"
RUNNER_ENVIRONMENT=github-hosted run_test
[[ ! -e "$root/detached" ]]
if RUNNER_ENVIRONMENT=github-hosted BUILD_STATUS=7 run_test; then exit 1; else test "$?" = 7; fi
