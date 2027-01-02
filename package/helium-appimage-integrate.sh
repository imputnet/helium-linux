#!/bin/sh
# Copyright 2025 The Helium Authors
# You can use, redistribute, and/or modify this source code under
# the terms of the GPL-3.0 license that can be found in the LICENSE file.

# Best-effort registration of the AppImage's desktop entry and icon in the
# user's XDG data directories so Wayland compositors can resolve its app_id.
HERE="$(dirname "$(readlink -f "$0")")"
if [ "${HELIUM_NO_DESKTOP_INTEGRATION:-0}" != 1 ]; then
    APPIMAGE_PATH="${APPIMAGE:-$HERE/AppRun}"
    DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
    case "$APPIMAGE_PATH" in
        *'"'*|*'`'*|*'$'*|*\\*|*'%'*)
            ;;
        *)
            mkdir -p "$DATA_HOME/applications" \
                     "$DATA_HOME/icons/hicolor/256x256/apps" 2>/dev/null || :
            if [ -r "$HERE/helium.desktop" ] && [ -r "$HERE/helium.png" ]; then
                ESC=$(printf '%s' "$APPIMAGE_PATH" | sed 's/[&|]/\\&/g')
                TMP="$DATA_HOME/applications/.helium.desktop.$$"
                if sed -e "s|^Exec=helium|Exec=\"$ESC\"|" \
                       -e '/^TryExec=/d' \
                       "$HERE/helium.desktop" > "$TMP" 2>/dev/null; then
                    cmp -s "$TMP" "$DATA_HOME/applications/helium.desktop" \
                        && rm -f "$TMP" \
                        || mv -f "$TMP" "$DATA_HOME/applications/helium.desktop" 2>/dev/null || :
                else
                    rm -f "$TMP"
                fi
                cmp -s "$HERE/helium.png" \
                    "$DATA_HOME/icons/hicolor/256x256/apps/helium.png" \
                    || cp -f "$HERE/helium.png" \
                        "$DATA_HOME/icons/hicolor/256x256/apps/helium.png" 2>/dev/null || :
            fi
            ;;
    esac
fi
exec "$HERE/AppRun.wrapper" "$@"
