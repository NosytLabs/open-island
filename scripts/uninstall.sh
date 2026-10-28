#!/bin/bash
# Remove the selected app. Set OPENISLAND_REMOVE_PLUGIN=1 to also remove the
# shared OpenCode plugin and its registration.
set -euo pipefail

INSTALL_DIR="${OPENISLAND_INSTALL_DIR:-$HOME/Applications}"
TARGET="$INSTALL_DIR/OpenIsland.app"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
PLUGIN_DIR="$CONFIG_HOME/opencode/plugins/open-island"
PLUGIN_PATH="$PLUGIN_DIR/index.js"
OPENCODE_JSON="$CONFIG_HOME/opencode/opencode.json"

if [ -x "$TARGET/Contents/MacOS/OpenIsland" ] && \
    lsof -t "$TARGET/Contents/MacOS/OpenIsland" >/dev/null 2>&1; then
    echo "OpenIsland is in use at $INSTALL_DIR. Quit it and retry." >&2
    exit 1
fi
if [ -d "$TARGET" ]; then
    rm -rf "$TARGET"
    echo "Removed $TARGET"
fi

if [ "${OPENISLAND_REMOVE_PLUGIN:-0}" = 1 ]; then
    if [ -f "$OPENCODE_JSON" ]; then
        if command -v jq >/dev/null 2>&1; then
            tmp="$(mktemp "${OPENCODE_JSON}.XXXXXX")"
            if jq --arg p "$PLUGIN_PATH" --arg dir "$PLUGIN_DIR" \
                '(if (.plugin | type) == "array" then .plugin |= map(select(. != $p)) else . end) | (if (.plugins | type) == "array" then .plugins |= map(select(. != $dir)) else . end)' \
                "$OPENCODE_JSON" > "$tmp"; then
                mv "$tmp" "$OPENCODE_JSON"
            else
                rm -f "$tmp"
                echo "Could not update $OPENCODE_JSON; plugin was not removed." >&2
                exit 1
            fi
        else
            echo "Install jq or remove $PLUGIN_PATH from $OPENCODE_JSON manually before removing the plugin." >&2
            exit 1
        fi
    fi
    if [ -d "$PLUGIN_DIR" ]; then rm -rf "$PLUGIN_DIR"; fi
    echo "Removed the shared OpenIsland plugin."
fi

echo "State and configuration in ~/.config/openisland were preserved."
