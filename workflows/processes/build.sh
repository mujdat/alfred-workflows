#!/bin/zsh
set -euo pipefail

script="${0:A}"
cd "${script:h}"

kit="${script:h}"
until [[ -d "$kit/alfredkit" || "$kit" == / ]]; do
    kit="${kit:h}"
done
kit="$kit/alfredkit"
binary="$PWD/processes.alfredui/bin/processes"

notify() {
    osascript -e 'on run argv' -e 'tell application id "com.runningwithcrayons.Alfred" to run trigger "build-notice" in workflow (item 2 of argv) with argument (item 1 of argv)' -e 'end run' "$1" "$(plutil -extract bundleid raw info.plist)" >/dev/null 2>&1 || true
}

is_current() {
    [[ -x "$binary" && -z "$(find Sources "$kit" -name '*.swift' -newer "$binary")" ]]
}

if [[ "${1:-}" == "ensure" ]]; then
    is_current || exec "$script"
    exit
fi

if [[ "${1:-}" == "ready" ]]; then
    is_current && exit
    lock="${binary%/bin/*}/bin/.build.lock"
    mkdir -p "${lock:h}"
    touch "$lock"
    zmodload zsh/system
    zsystem flock "$lock"
    is_current && exit

    if ! xcode-select -p >/dev/null 2>&1; then
        notify "Processes needs the Xcode Command Line Tools: run xcode-select --install in Terminal."
        exit 1
    fi

    notify "Building Processes, one moment…"
    if ! "$script" ensure >/dev/null 2>&1; then
        notify "Processes failed to build. Run ./build.sh in its folder to see why."
        exit 1
    fi
    exit
fi

if [[ "${1:-}" == "test" ]]; then
    output=$(mktemp -d)
    sources=(Sources/*.swift(N) "$kit"/*.swift)
    swiftc -o "$output/processes-tests" ${sources:#Sources/main.swift} tests/main.swift
    "$output/processes-tests"
    exit
fi

mkdir -p processes.alfredui/bin processes.alfredui/cache
swiftc -O -o "$binary" Sources/*.swift "$kit"/*.swift
"$binary" warm || echo "warning: processes warm failed; the first open renders" >&2
echo "Built $binary"
