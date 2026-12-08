#!/bin/zsh
set -euo pipefail

case "${1:-}" in
    light) target=false ;;
    dark) target=true ;;
    toggle) target="not dark mode" ;;
    *)
        echo "usage: ${0:t} light|dark|toggle" >&2
        exit 64
        ;;
esac

osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $target"
