#!/bin/bash
set -euo pipefail
job_hook="${SP16_JOB_HOOK:-${HOME:-}/Library/Application Support/hdslave-development/test-job.sh}"
if [ -r "$job_hook" ]; then
    . "$job_hook"
    sp16_test_job "$(cd "$(dirname "$0")/.." && pwd -P)" \
        --colima exclusive --resource driftnet-live --resource mac-audio \
        -- "$(cd "$(dirname "$0")" && pwd -P)/${0##*/}" "$@"
    if [[ ${CI:-} != true ]]; then
        export DRIFTNET_SMOKE_CLOCKED_RESTART=1
    fi
fi
cd "$(dirname "$0")/.."
# UserDefaults suites leave empty plist files even after removePersistentDomain.
cleanup() {
  local f
  sleep 2 # let cfprefsd finish writing its empty files, then delete the domains
  for f in "$HOME"/Library/Preferences/DriftNetTest-*.plist; do
    [[ -e $f ]] || continue
    defaults delete "$(basename "$f" .plist)" >/dev/null 2>&1 || true
    rm -f "$f"
  done
}
trap cleanup EXIT
make -C protocol/tx
swiftc -g -swift-version 5 -target "$(uname -m)-apple-macos14.0" -D SMOKE -parse-as-library \
  mac/Discovery.swift mac/Lease.swift mac/Bridge.swift mac/WebDisplay.swift mac/Driver.swift mac/DriftNet.swift mac/Smoke.swift -o out/DriftNet-smoke
# Exit code 2 means every check passed but the sound was interrupted. A shared
# virtual machine can stall its sound card for longer than any reserve, so CI
# repeats that one result. Any other failure ends the test at once.
attempts=${DRIFTNET_SMOKE_ATTEMPTS:-1}
for ((n = 1; ; n++)); do
  status=0
  out/DriftNet-smoke "$@" | tee out/DriftNet-smoke.log || status=$?
  if ((status != 2 || n >= attempts)); then break; fi
  echo "RETRY — interrupted sound in attempt $n of $attempts"
done
((status == 0)) || exit "$status"
# An early application quit can exit successfully before checking playout.
if ! grep -Fxq 'PASS — smoke test complete' out/DriftNet-smoke.log; then
  echo "FAIL — smoke test ended before the final audio checks" >&2
  exit 1
fi
