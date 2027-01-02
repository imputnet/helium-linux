#!/bin/bash
# Copyright 2025 The Helium Authors
# You can use, redistribute, and/or modify this source code under
# the terms of the GPL-3.0 license that can be found in the LICENSE file.

# Replace when packaging, so that we can easily determine which
# distro the user is using if they open a bug report.
export CHROME_VERSION_EXTRA="custom"

# Let the wrapped binary know that it has been run through the wrapper.
CHROME_WRAPPER="$(readlink -f "$0")"
HERE="$(dirname "$CHROME_WRAPPER")"

# Gather user config dir and .conf
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-"$HOME/.config"}"

USR_CONF="${XDG_CONFIG_HOME}/helium-flags.conf"

FLAGS=()

append_flags_file() {
  local file="$1"
  [[ -r "$file" ]] || return 0
  local line
  # Filter comments & blank lines; process a final line without a newline too.
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    local -a tokens=()
    local token="" in_token=0 quote="" invalid=0
    local i char next len=${#line}
    for ((i = 0; i < len; i++)); do
      char=${line:i:1}
      if [[ -n "$quote" ]]; then
        if [[ "$quote" == "'" ]]; then
          if [[ "$char" == "'" ]]; then
            quote=""
          else
            token+="$char"
          fi
        elif [[ "$char" == '"' ]]; then
          quote=""
        elif [[ "$char" == "\\" ]]; then
          i=$((i + 1))
          if ((i >= len)); then
            invalid=1
            break
          fi
          next=${line:i:1}
          case "$next" in
            '$'|'`'|'"'|"\\") token+="$next" ;;
            *) token+="\\$next" ;;
          esac
        else
          token+="$char"
        fi
      else
        case "$char" in
          [[:space:]])
            if ((in_token)); then
              tokens+=("$token")
              token=""
              in_token=0
            fi
            ;;
          "'")
            quote="'"
            in_token=1
            ;;
          '"')
            quote='"'
            in_token=1
            ;;
          "\\")
            in_token=1
            i=$((i + 1))
            if ((i >= len)); then
              invalid=1
              break
            fi
            token+="${line:i:1}"
            ;;
          *)
            token+="$char"
            in_token=1
            ;;
        esac
      fi
    done
    if ((invalid)) || [[ -n "$quote" ]]; then
      echo "Warning: ignoring invalid line in $file: $line" >&2
      continue
    fi
    if ((in_token)); then
      tokens+=("$token")
    fi
    FLAGS+=("${tokens[@]}")
  done < "$file"
}

append_flags_file "$USR_CONF"

export CHROME_WRAPPER
export LD_LIBRARY_PATH="$HERE:$HERE/lib:$HERE/lib.target${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"

exec "$HERE/helium" "${FLAGS[@]}" "$@"
