#!/usr/bin/env bash
# Unified installer for kindle-notebook-plus on Kindle Scribe 3 (5.20.1.0.2).
# Installs, checks, or removes all three native notebook enhancements:
#   1. Continuous Notes (1/4-page vertical scrolling, seam divider, auto-add page)
#   2. Notebook Recorder (native toolbar mic/stop button + WAV recording)
#   3. Pen Pressure (pressure-sensitive thickness curve for the regular Pen)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ACTION="install"
HOST="kindle"
ENABLE_CONTINUOUS=1
ENABLE_RECORDER=1
ENABLE_PRESSURE=1
DO_BUILD=1

usage() {
    cat <<'EOF'
Usage: ./install.sh [install|remove|status] [ssh-host] [options]

Commands:
  install   Build (if needed), deploy, and enable features on the Kindle (default)
  remove    Restore stock KPPMainApp hooks and reset pen pressure curve
  status    Show live status of all features on the Kindle

Arguments:
  ssh-host  SSH host alias or user@ip for the Kindle (default: kindle)

Options:
  --no-continuous   Skip continuous scrolling notebook
  --no-recorder     Skip native toolbar audio recorder
  --no-pressure     Skip pen pressure sensitivity
  --no-build        Skip local build step (use existing build/*.so)
  -h, --help        Show this help

Environment:
  ZIG               Override Zig compiler command (e.g. "python3 -m ziglang")
EOF
}

POSITIONAL=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-continuous) ENABLE_CONTINUOUS=0; shift ;;
        --no-recorder)   ENABLE_RECORDER=0; shift ;;
        --no-pressure)   ENABLE_PRESSURE=0; shift ;;
        --no-build)      DO_BUILD=0; shift ;;
        -h|--help)       usage; exit 0 ;;
        -*)              echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
        *)               POSITIONAL+=("$1"); shift ;;
    esac
done

if [[ ${#POSITIONAL[@]} -ge 1 ]]; then
    case "${POSITIONAL[0]}" in
        install|remove|status)
            ACTION="${POSITIONAL[0]}"
            if [[ ${#POSITIONAL[@]} -ge 2 ]]; then
                HOST="${POSITIONAL[1]}"
            fi
            ;;
        *)
            HOST="${POSITIONAL[0]}"
            ;;
    esac
fi

detect_zig() {
    if [[ -n "${ZIG:-}" ]]; then
        printf '%s\n' "$ZIG"
        return 0
    fi
    if command -v zig >/dev/null 2>&1; then
        printf 'zig\n'
        return 0
    fi
    if command -v python3 >/dev/null 2>&1 && python3 -c 'import ziglang' >/dev/null 2>&1; then
        printf 'python3 -m ziglang\n'
        return 0
    fi
    echo "Error: Zig cross-compiler not found." >&2
    echo "Install zig (e.g. 'brew install zig' or 'pip install ziglang') or pass ZIG=..." >&2
    exit 1
}

build_modules() {
    local targets=()
    if [[ $ENABLE_CONTINUOUS -eq 1 ]]; then
        targets+=("build/continuous_notes.so")
    fi
    if [[ $ENABLE_RECORDER -eq 1 ]]; then
        targets+=("build/native-toolbar-status.so")
    fi
    if [[ ${#targets[@]} -eq 0 ]]; then
        return 0
    fi

    local zig_cmd
    zig_cmd="$(detect_zig)"
    echo "==> Building native modules with ZIG=\"$zig_cmd\"..."
    make -C "$ROOT_DIR" ZIG="$zig_cmd" "${targets[@]}"
}

do_install() {
    if [[ $DO_BUILD -eq 1 ]]; then
        build_modules
    else
        if [[ $ENABLE_CONTINUOUS -eq 1 && ! -f "$ROOT_DIR/build/continuous_notes.so" ]]; then
            echo "Error: build/continuous_notes.so not found (remove --no-build to build it)." >&2
            exit 1
        fi
        if [[ $ENABLE_RECORDER -eq 1 && ! -f "$ROOT_DIR/build/native-toolbar-status.so" ]]; then
            echo "Error: build/native-toolbar-status.so not found (remove --no-build to build it)." >&2
            exit 1
        fi
    fi

    echo "==> Uploading payload to $HOST..."
    local files=()
    if [[ $ENABLE_CONTINUOUS -eq 1 ]]; then
        files+=(
            "build/continuous_notes.so"
            "continuous-notes/divider.svg"
            "continuous-notes/hook.sh"
        )
    fi
    if [[ $ENABLE_RECORDER -eq 1 ]]; then
        files+=(
            "build/native-toolbar-status.so"
            "recorder/bridge.lua"
            "recorder/notice.lua"
            "recorder/recording.sh"
            "recorder/active-page.sh"
            "recorder/hook.sh"
            "recorder/microphone.svg"
            "recorder/stop.svg"
        )
    fi
    if [[ $ENABLE_PRESSURE -eq 1 ]]; then
        files+=("pen-pressure/pen-pressure.sh")
    fi

    tar -C "$ROOT_DIR" -czf - "${files[@]}" | ssh "$HOST" "
        set -eu
        stage=\$(mktemp -d /var/run/knp-stage.XXXXXX)
        trap 'rm -rf \"\$stage\"' EXIT
        tar -xzf - -C \"\$stage\"
        chown -R 0:0 \"\$stage\"

        if [ '$ENABLE_CONTINUOUS' = '1' ]; then
            echo '==> [1/3] Installing Continuous Notes...'
            cn_dir=/var/run/kindle-continuous-notes
            mkdir -p \"\$cn_dir\"
            chmod 755 \"\$cn_dir\"
            # Atomic move avoids overwriting an already-mapped shared object in place.
            mv \"\$stage/build/continuous_notes.so\" \"\$cn_dir/continuous_notes.so\"
            mv \"\$stage/continuous-notes/divider.svg\" \"\$cn_dir/divider.svg\"
            mv \"\$stage/continuous-notes/hook.sh\" \"\$cn_dir/hook.sh\"
            chmod 755 \"\$cn_dir/continuous_notes.so\" \"\$cn_dir/hook.sh\"
            chmod 644 \"\$cn_dir/divider.svg\"
            \"\$cn_dir/hook.sh\" install
        fi

        if [ '$ENABLE_RECORDER' = '1' ]; then
            echo '==> [2/3] Installing Notebook Recorder...'
            rec_dir=/var/run/kindle-notebook-recorder
            mkdir -p \"\$rec_dir\" \"\$rec_dir/state\" /mnt/base-us/documents/Recordings
            chmod 755 \"\$rec_dir\"
            chown voicetranscriptiond \"\$rec_dir/state\"
            chmod 700 \"\$rec_dir/state\"
            chown voicetranscriptiond:javausers /mnt/base-us/documents/Recordings
            chmod 2750 /mnt/base-us/documents/Recordings

            mv \"\$stage/build/native-toolbar-status.so\" \"\$rec_dir/native-toolbar-status.so\"
            # Reload a running bridge when upgrading its socket protocol.
            if ! cmp -s \"\$stage/recorder/bridge.lua\" \"\$rec_dir/bridge.lua\"; then
                old_bridge=\$(pgrep -f \"^\$rec_dir/luajit \$rec_dir/bridge[.]lua([ ]|\$)\" || true)
            else
                old_bridge=''
            fi
            mv \"\$stage/recorder/bridge.lua\" \"\$rec_dir/bridge.lua\"
            mv \"\$stage/recorder/notice.lua\" \"\$rec_dir/notice.lua\"
            mv \"\$stage/recorder/recording.sh\" \"\$rec_dir/recording.sh\"
            mv \"\$stage/recorder/active-page.sh\" \"\$rec_dir/active-page.sh\"
            mv \"\$stage/recorder/hook.sh\" \"\$rec_dir/hook.sh\"
            mv \"\$stage/recorder/microphone.svg\" \"\$rec_dir/microphone.svg\"
            mv \"\$stage/recorder/stop.svg\" \"\$rec_dir/stop.svg\"
            chmod 755 \"\$rec_dir/native-toolbar-status.so\" \"\$rec_dir/recording.sh\" \"\$rec_dir/active-page.sh\" \"\$rec_dir/hook.sh\"
            chmod 644 \"\$rec_dir/bridge.lua\" \"\$rec_dir/microphone.svg\" \"\$rec_dir/stop.svg\" \"\$rec_dir/notice.lua\"

            if [ -n \"\$old_bridge\" ]; then
                kill \$old_bridge
                sleep 1
            fi
            # Start bridge.lua daemon if not already serving the control socket.
            bridge_alive=0
            if [ -S \"\$rec_dir/control\" ] && pgrep -f \"^\$rec_dir/luajit \$rec_dir/bridge[.]lua([ ]|\$)\" >/dev/null; then
                bridge_alive=1
            fi
            if [ \"\$bridge_alive\" = '0' ]; then
                rm -f \"\$rec_dir/control\"
                luajit_bin=''
                for cand in \"\$rec_dir/luajit\" /mnt/userstore/koreader/luajit /mnt/us/koreader/luajit \"\$(command -v luajit 2>/dev/null || true)\"; do
                    if [ -n \"\$cand\" ] && [ -x \"\$cand\" ]; then
                        luajit_bin=\"\$cand\"
                        break
                    fi
                done
                if [ -z \"\$luajit_bin\" ]; then
                    echo 'Error: luajit not found (install KOReader or place luajit at /var/run/kindle-notebook-recorder/luajit).' >&2
                    exit 1
                fi
                if [ \"\$luajit_bin\" != \"\$rec_dir/luajit\" ]; then
                    cp \"\$luajit_bin\" \"\$rec_dir/luajit\"
                    chmod 755 \"\$rec_dir/luajit\"
                fi
                setsid \"\$rec_dir/luajit\" \"\$rec_dir/bridge.lua\" </dev/null >\"\$rec_dir/bridge.log\" 2>&1 &
                i=0
                while [ \$i -lt 50 ]; do
                    [ -S \"\$rec_dir/control\" ] && break
                    usleep 100000
                    i=\$((i + 1))
                done
                test -S \"\$rec_dir/control\"
            fi
            \"\$rec_dir/hook.sh\" install
        fi

        if [ '$ENABLE_PRESSURE' = '1' ]; then
            echo '==> [3/3] Enabling Pen Pressure...'
            pp_dir=/var/run/kindle-pen-pressure
            mkdir -p \"\$pp_dir\"
            chmod 755 \"\$pp_dir\"
            mv \"\$stage/pen-pressure/pen-pressure.sh\" \"\$pp_dir/pen-pressure.sh\"
            chmod 755 \"\$pp_dir/pen-pressure.sh\"
            \"\$pp_dir/pen-pressure.sh\" on
        fi

        echo '==> Done! Reopen a notebook (or switch pages) to see toolbar and layout updates.'
    "
}

do_remove() {
    echo "==> Removing kindle-notebook-plus hooks on $HOST..."
    ssh "$HOST" "
        set -eu
        if [ '$ENABLE_CONTINUOUS' = '1' ] && [ -x /var/run/kindle-continuous-notes/hook.sh ]; then
            /var/run/kindle-continuous-notes/hook.sh remove
        fi
        if [ '$ENABLE_RECORDER' = '1' ] && [ -x /var/run/kindle-notebook-recorder/hook.sh ]; then
            /var/run/kindle-notebook-recorder/hook.sh remove
        fi
        if [ '$ENABLE_PRESSURE' = '1' ] && [ -x /var/run/kindle-pen-pressure/pen-pressure.sh ]; then
            /var/run/kindle-pen-pressure/pen-pressure.sh off
        fi
    "
}

do_status() {
    echo "==> Checking kindle-notebook-plus status on $HOST..."
    ssh "$HOST" "
        set -eu
        pid=\$(pidof KPPMainApp 2>/dev/null || true)
        echo \"KPPMainApp pid: \${pid:-not running}\"

        if [ -x /var/run/kindle-continuous-notes/hook.sh ]; then
            /var/run/kindle-continuous-notes/hook.sh status
        else
            echo 'continuous-notes: not deployed'
        fi

        if [ -x /var/run/kindle-notebook-recorder/hook.sh ]; then
            /var/run/kindle-notebook-recorder/hook.sh status
            if [ -S /var/run/kindle-notebook-recorder/control ] && ps -ef | grep -v grep | grep -q '/var/run/kindle-notebook-recorder/bridge.lua'; then
                echo 'recorder-bridge: running (socket ready)'
            else
                echo 'recorder-bridge: stopped'
            fi
        else
            echo 'recorder: not deployed'
        fi

        if [ -x /var/run/kindle-pen-pressure/pen-pressure.sh ]; then
            /var/run/kindle-pen-pressure/pen-pressure.sh status
        else
            echo 'pen-pressure: not deployed'
        fi
    "
}

case "$ACTION" in
    install) do_install ;;
    remove)  do_remove ;;
    status)  do_status ;;
    *)       usage >&2; exit 2 ;;
esac
