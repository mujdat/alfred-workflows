#!/bin/zsh
set -euo pipefail

script="${0:A}"
cd "${script:h}"

kit="${script:h}"
until [[ -d "$kit/alfredkit" || "$kit" == / ]]; do
    kit="${kit:h}"
done
kit="$kit/alfredkit"

label=dev.mujdat.espresso
agent="$HOME/Library/LaunchAgents/$label.plist"
app="$PWD/bin/Espresso.app"
binary="$app/Contents/MacOS/Espresso"
sudoers=/etc/sudoers.d/espresso

notify() {
    osascript -e 'on run argv' -e 'tell application id "com.runningwithcrayons.Alfred" to run trigger "build-notice" in workflow (item 2 of argv) with argument (item 1 of argv)' -e 'end run' "$1" "$(plutil -extract bundleid raw info.plist)" >/dev/null 2>&1 || true
}

is_current() {
    [[ -x "$binary" && -f "$agent" && ! "$script" -nt "$agent" && -z "$(find Sources "$kit" icon.png -newer "$binary")" ]]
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
        notify "Espresso needs the Xcode Command Line Tools: run xcode-select --install in Terminal."
        exit 1
    fi

    notify "Building Espresso, one moment…"
    if ! "$script" ensure >/dev/null 2>&1; then
        notify "Espresso failed to build. Run ./build.sh in its folder to see why."
        exit 1
    fi
    exit
fi

if [[ "${1:-}" == "test" ]]; then
    output=$(mktemp -d)
    sources=(Sources/*.swift(N) "$kit"/*.swift)
    swiftc -o "$output/Espresso-tests" ${sources:#Sources/main.swift} tests/main.swift
    "$output/Espresso-tests"
    exit
fi

if [[ "${1:-}" == "sudoers" ]]; then
    rule="$USER ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
    draft=$(mktemp)
    print -r -- "$rule" > "$draft"
    /usr/sbin/visudo -c -q -f "$draft"
    sudo /usr/bin/install -m 0440 -o root -g wheel "$draft" "$sudoers"
    rm -f "$draft"
    echo "Installed $sudoers"
    launchctl kickstart -k "gui/$UID/$label" 2>/dev/null || true
    exit
fi

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Sources/Info.plist "$app/Contents/Info.plist"
iconset="$(mktemp -d)/AppIcon.iconset"
mkdir "$iconset"
for size in 16 32 128 256; do
    sips -z $size $size icon.png --out "$iconset/icon_${size}x${size}.png" > /dev/null
    sips -z $((size * 2)) $((size * 2)) icon.png --out "$iconset/icon_${size}x${size}@2x.png" > /dev/null
done
cp icon.png "$iconset/icon_512x512.png"
iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" "$iconset"
rm -rf "${iconset:h}"
swiftc -O -o "$binary" Sources/*.swift "$kit"/*.swift
codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" != "install" ]]; then
    exit
fi

mkdir -p "${agent:h}"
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
        <string>agent</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
    <key>ProcessType</key>
    <string>Interactive</string>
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
