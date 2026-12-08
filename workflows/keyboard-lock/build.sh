#!/bin/zsh
set -euo pipefail

script="${0:A}"
cd "${script:h}"

binary="$PWD/bin/keyboard-lock"

notify() {
    osascript -e 'on run argv' -e 'tell application id "com.runningwithcrayons.Alfred" to run trigger "build-notice" in workflow (item 2 of argv) with argument (item 1 of argv)' -e 'end run' "$1" "$(plutil -extract bundleid raw info.plist)" >/dev/null 2>&1 || true
}

is_current() {
    [[ -x "$binary" && -z "$(find Sources -name '*.swift' -newer "$binary")" ]]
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
        notify "Keyboard Lock needs the Xcode Command Line Tools: run xcode-select --install in Terminal."
        exit 1
    fi

    notify "Building Keyboard Lock, one moment…"
    if ! "$script" ensure >/dev/null 2>&1; then
        notify "Keyboard Lock failed to build. Run ./build.sh in its folder to see why."
        exit 1
    fi
    exit
fi

if [[ "${1:-}" == "test" ]]; then
    output=$(mktemp -d)
    sources=(Sources/*.swift(N))
    swiftc -o "$output/keyboard-lock-tests" ${sources:#Sources/main.swift} tests/main.swift
    "$output/keyboard-lock-tests"
    exit
fi

mkdir -p bin
swiftc -O -o "$binary" Sources/*.swift
echo "Built $binary"
