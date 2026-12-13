#!/usr/bin/env bash
# From linux/: bash tests/daemon.sh [target/debug]
set -euo pipefail

bin=$(realpath "${1:-target/release}")
tmp=$(mktemp -d)
cd "$tmp"
# Isolate files, IPC, credentials and process detection from the real account.
unset WORKOUT_BASE_URL WORKOUT_API_TOKEN STEAMTIMER_TARGET_USER
export STEAMTIMER_TARGET_UID=4294967294 STEAMTIMER_SOCKET_GROUP='' STEAMTIMER_SOCKET=timer.sock
export STEAMTIMER_STATE_FILE=state.json STEAMTIMER_WORKOUT_ARCHIVE=archive.json STEAMTIMER_WORKOUT_CONFIG=config.json
trap 'if [[ -n ${primary:-} ]]; then kill "$primary" || true; fi; rm -rf "$tmp"' EXIT

start() {
    "$bin/steamtimerd" &
    primary=$!
    for _ in {1..100}; do
        kill -0 "$primary"
        if [[ -S timer.sock ]] && "$bin/steamtimer" status --json > status; then
            grep -q '"ok": true' status
            return
        fi
        sleep .05
    done
    echo "Timed out waiting for steamtimerd" >&2
    exit 1
}
stop() {
    kill "$primary"
    wait "$primary"
    unset primary
    [[ ! -e timer.sock ]]
}
reject() {
    local expected=$1
    shift
    if timeout 5 "$bin/steamtimerd" "$@" > duplicate.log 2>&1 || ! grep -q "$expected" duplicate.log; then
        cat duplicate.log >&2
        exit 1
    fi
}

start
reject 'Cannot lock' --socket second.sock
reject 'already listening' --state-file second.json
echo keep > regular
reject 'non-socket' --socket regular --state-file second.json
[[ $(cat regular) == keep ]]
"$bin/steamtimer" status --waybar | grep -q '"class"'
stop
start
stop
echo "Daemon exclusivity and restart checks passed."
