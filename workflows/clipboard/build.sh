#!/bin/zsh
set -euo pipefail

script="${0:A}"
cd "${script:h}"

kit="${script:h}"
until [[ -d "$kit/alfredkit" || "$kit" == / ]]; do
    kit="${kit:h}"
done
kit="$kit/alfredkit"

label=dev.mujdat.clipboard.warm
agent="$HOME/Library/LaunchAgents/$label.plist"
binary="$PWD/clipboard.alfredui/bin/clipboard"

notify() {
    osascript -e 'on run argv' -e 'tell application id "com.runningwithcrayons.Alfred" to run trigger "build-notice" in workflow (item 2 of argv) with argument (item 1 of argv)' -e 'end run' "$1" "$(plutil -extract bundleid raw info.plist)" >/dev/null 2>&1 || true
}

is_current() {
    [[ -x "$binary" && -f "$agent" && ! "$script" -nt "$agent" && -z "$(find Sources "$kit" -name '*.swift' -newer "$binary")" ]]
}

if [[ "${1:-}" == "ensure" ]]; then
    is_current || exec "$script" install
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
        notify "Clipboard needs the Xcode Command Line Tools: run xcode-select --install in Terminal."
        exit 1
    fi

    notify "Building Clipboard, one moment…"
    if ! "$script" ensure >/dev/null 2>&1; then
        notify "Clipboard failed to build. Run ./build.sh in its folder to see why."
        exit 1
    fi
    exit
fi

if [[ "${1:-}" == "test" ]]; then
    output=$(mktemp -d)
    sources=(Sources/*.swift(N) "$kit"/*.swift)
    swiftc -o "$output/clipboard-tests" ${sources:#Sources/main.swift} tests/main.swift
    "$output/clipboard-tests"
    exit
fi

mkdir -p clipboard.alfredui/bin clipboard.alfredui/cache
swiftc -O -o "$binary" Sources/*.swift "$kit"/*.swift
"$binary" warm || echo "warning: clipboard warm failed; the first screen renders on open" >&2
echo "Built $binary"

if [[ "${1:-}" != "install" ]]; then
    exit
fi

cat > "$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$label</string>
    <key>ProgramArguments</key>
    <array>
        <string>$binary</string>
        <string>warm</string>
    </array>
    <key>WatchPaths</key>
    <array>
        <string>$HOME/Library/Application Support/Alfred/Databases</string>
    </array>
    <key>ThrottleInterval</key>
    <integer>1</integer>
    <key>ProcessType</key>
    <string>Background</string>
</dict>
</plist>
PLIST

launchctl bootout "gui/$UID/$label" 2>/dev/null || true
for attempt in {1..40}; do
    launchctl print "gui/$UID/$label" >/dev/null 2>&1 || break
    sleep 0.25
done
launchctl bootstrap "gui/$UID" "$agent"
echo "Installed $agent"
