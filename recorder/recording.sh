#!/bin/sh
# Run with access to the Kindle's audio group. The worker outlives the caller.
set -eu
umask 077

runtime=$(dirname "$0")
state=/var/run/kindle-notebook-recorder/state
recordings=/mnt/base-us/documents/Recordings
mkdir -p "$state"

case "${1:-}" in
    worker)
        draft=$2
        destination=$3
        exec 8>"$state/worker.lock"
        flock -x 8
        trap 'rm -f "$state/pid"' EXIT
        /usr/bin/arecord -D hw:0,14 -f S16_LE -r 16000 -c 1 -t wav \
            --fatal-errors "$draft" &
        mic_pid=$!
        printf '%s\n' "$mic_pid" > "$state/pid"
        # The notice follows this worker and exits with it. Keep the audio
        # lock private to the worker and recorder.
        DISPLAY=:0.0 "$runtime/luajit" "$runtime/notice.lua" workspace "$4" "$$" \
            </dev/null >/dev/null 8>&- &
        set +e
        wait "$mic_pid"
        result=$?
        set -e
        if [ -s "$draft" ] && [ "$(wc -c < "$draft")" -gt 44 ]; then
            chmod 660 "$draft"
            mv "$draft" "$destination"
        else
            rm -f "$draft"
        fi
        exit "$result"
        ;;
esac

exec 9>"$state/control"
flock -x 9
recording() {
    [ -f "$state/pid" ] || return 1
    mic_pid=$(cat "$state/pid")
    [ "$(readlink "/proc/$mic_pid/exe" 2>/dev/null)" = /usr/bin/aplay ] &&
        tr '\000' '\n' 2>/dev/null < "/proc/$mic_pid/cmdline" | awk -v output="$recordings/" '
            NR == 1 && $0 == "/usr/bin/arecord" { recorder = 1 }
            index($0, output ".recording.") == 1 { target = 1 }
            END { exit !(recorder && target) }
        '
}

current_notebook() {
    context=$(lipc-get-prop com.lab126.appmgrd activeContext) || return 1
    case "$context" in
        *:app://com.lab126.notebookappmanager\?*) ;;
        *) return 1 ;;
    esac
    notebook=$(printf '%s\n' "${context#*\?}" | tr '&' '\n' | sed -n 's/^NotebookId=//p' | sed 's/%21/!/g; s/%2[dD]/-/g; s/%5[fF]/_/g')
    case "$notebook" in ''|*[!a-zA-Z0-9_!-]*) return 1 ;; esac
}

recording_owner() {
    destination=$(cat "$state/ready")
    owner=${destination#"$recordings"/}
    owner=${owner%%/*}
}

case "${1:-}" in
    can-delete)
        if recording; then
            recording_owner
            if [ "$owner" = "$2" ]; then
                DISPLAY=:0.0 "$runtime/luajit" "$runtime/notice.lua" deleting "$owner" \
                    </dev/null >/dev/null 2>&1 9>&- &
                echo "笔记正在录音" >&2
                exit 1
            fi
        fi
        echo allowed
        exit 0
        ;;
    start|toggle)
        if recording; then
            # Only the notebook that started the recording may toggle it off.
            current_notebook || exit 1
            recording_owner
            if [ "$notebook" != "$owner" ]; then
                DISPLAY=:0.0 "$runtime/luajit" "$runtime/notice.lua" conflict "$owner" \
                    </dev/null >/dev/null 2>&1 9>&- &
                echo "Another notebook is recording." >&2
                exit 1
            fi
            if [ "$1" = start ]; then
                printf '%s\n' recording
                exit 0
            fi
        else
            if ! flock -n "$state/worker.lock" /bin/true; then
                printf '%s\n' 'The previous recording is still saving.' >&2
                exit 1
            fi
            current_notebook || { echo "Open a notebook to record." >&2; exit 1; }
            # New notebooks can be private to root on the backing filesystem.
            if [ ! -r "/mnt/us/.notebooks/$notebook/nbk" ]; then
                printf '%s\n' 'Cannot read the active notebook through Kindle storage.' >&2
                exit 1
            fi
            page=$(/bin/sh "$runtime/active-page.sh" "$notebook") || {
                printf '%s\n' 'Cannot identify the active notebook page.' >&2; exit 1
            }
            [ "$(lipc-get-prop com.lab126.appmgrd activeContext)" = "$context" ] || exit 1
            mkdir -p -m 2770 "$recordings/$notebook" "$recordings/$notebook/$page"
            chmod 2770 "$recordings/$notebook" "$recordings/$notebook/$page" 2>/dev/null || true
            draft=$(mktemp "$recordings/.recording.XXXXXX")
            name="$(date +%Y-%m-%d_%H-%M-%S)-${draft##*.}.wav"
            destination="$recordings/$notebook/$page/$name"
            printf '%s\n' "$destination" > "$state/ready"
            setsid /bin/sh "$0" worker "$draft" "$destination" "$notebook" \
                </dev/null >"$state/arecord.log" 2>&1 9>&- &
            for attempt in 1 2 3 4 5 6 7 8 9 10; do
                if recording && [ "$(wc -c < "$draft")" -gt 44 ]; then
                    printf '%s\n' recording
                    exit 0
                fi
                usleep 100000
            done
            if recording; then kill -INT "$mic_pid"; fi
            cat "$state/arecord.log" >&2
            exit 1
        fi
        ;;
    stop)
        if ! recording; then
            printf '%s\n' idle
            exit 0
        fi
        ;;
    status)
        if recording; then
            recording_owner
            if ! current_notebook || [ "$notebook" = "$owner" ]; then
                echo recording
                exit 0
            fi
        fi
        printf '%s\n' idle
        exit 0
        ;;
    *)
        printf '%s\n' 'usage: recording.sh start|stop|status|toggle' >&2
        exit 2
        ;;
esac

destination=$(cat "$state/ready")
kill -INT "$mic_pid"
for attempt in 1 2 3 4 5 6 7 8 9 10; do
    if [ -s "$destination" ]; then
        printf '%s\n' "$destination"
        exit 0
    fi
    usleep 100000
done
cat "$state/arecord.log" >&2
exit 1
