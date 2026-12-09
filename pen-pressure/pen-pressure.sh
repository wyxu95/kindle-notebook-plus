#!/bin/sh
set -eu

state_dir=/var/run/kindle-pen-pressure
state_file="$state_dir/state"

verify_handler() {
    case "$(sha256sum /app/bin/WetInkHandler)" in
        edcab24dc2c4130bf298f7b3551dac753376fe68b29b01ca6fcfb2bea3711b20' '*) ;;
        *) echo "This curve is for Kindle Scribe 3 firmware 5.20.1.0.2." >&2; exit 1 ;;
    esac
}

case "${1:-on}" in
    on)
        points='[[0,-0.5],[0.20,-0.10],[0.55,0.55],[1,1.0]]'
        mode=on
        ;;
    off)
        points='[[0,0],[0.20,0],[0.55,0],[1,0]]'
        mode=off
        ;;
    status)
        if pid=$(pidof WetInkHandler 2>/dev/null); then
            cur=unknown
            set_pid=
            read -r cur set_pid 2>/dev/null < "$state_file" || true
            # WetInkHandler keeps the curve in memory. A new process uses the stock curve.
            if [ -n "$set_pid" ] && [ "$set_pid" != "$pid" ]; then
                cur="stock (WetInkHandler restarted, run '$0 on')"
            fi
            printf 'pen-pressure: %s (WetInkHandler pid=%s)\n' "$cur" "$pid"
        else
            printf 'pen-pressure: WetInkHandler not running\n'
        fi
        exit 0
        ;;
    *)
        echo "Usage: $0 [on|off|status]" >&2
        exit 2
        ;;
esac

# The 5.20.1.0.2 handler defaults to ordinary pen (mode 0) when the mode
# is omitted. Supplying a mode also switches tools in the debug client.
# The renderer adds one to the curve value to obtain the width multiplier.
verify_handler

lipc-set-prop com.lab126.wetinkhandler setAllInOneCustomConfig \
    "{\"thicknessPressureControlPoints\":$points}"

mkdir -p "$state_dir"
printf '%s %s\n' "$mode" "$(pidof WetInkHandler || true)" > "$state_file"
printf 'pen-pressure: %s\n' "$mode"
