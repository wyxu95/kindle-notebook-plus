#!/bin/sh
# Run with access to the Kindle's audio group. The worker outlives the caller.
set -eu
umask 077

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
        set +e
        wait "$mic_pid"
        result=$?
        set -e
        if [ -s "$draft" ] && [ "$(wc -c < "$draft")" -gt 44 ]; then
            chmod 640 "$draft"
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

case "${1:-}" in
    start|toggle)
        if recording; then
            if [ "$1" = start ]; then
                printf '%s\n' recording
                exit 0
            fi
        else
            if ! flock -n "$state/worker.lock" /bin/true; then
                printf '%s\n' 'The previous recording is still saving.' >&2
                exit 1
            fi
            context=$(lipc-get-prop com.lab126.appmgrd activeContext)
            case "$context" in
                *:app://com.lab126.notebookappmanager\?*) ;;
                *) printf '%s\n' 'Open the notebook before starting a recording.' >&2; exit 1 ;;
            esac
            notebook=$(printf '%s\n' "${context#*\?}" | tr '&' '\n' | sed -n 's/^NotebookId=//p' | sed 's/%21/!/g; s/%2[dD]/-/g; s/%5[fF]/_/g')
            case "$notebook" in
                ''|*[!a-zA-Z0-9_!-]*) printf '%s\n' 'Invalid notebook ID.' >&2; exit 1 ;;
            esac
            test -f "/mnt/base-us/.notebooks/$notebook/nbk"
            page=$(/bin/sh "$(dirname "$0")/active-page.sh" "$notebook") || {
                printf '%s\n' 'Cannot identify the active notebook page.' >&2; exit 1
            }
            [ "$(lipc-get-prop com.lab126.appmgrd activeContext)" = "$context" ] || exit 1
            mkdir -p -m 2750 "$recordings/$notebook" "$recordings/$notebook/$page"
            draft=$(mktemp "$recordings/.recording.XXXXXX")
            name="$(date +%Y-%m-%d_%H-%M-%S)-${draft##*.}.wav"
            destination="$recordings/$notebook/$page/$name"
            printf '%s\n' "$destination" > "$state/ready"
            setsid /bin/sh "$0" worker "$draft" "$destination" \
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
        if recording; then printf '%s\n' recording; else printf '%s\n' idle; fi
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
