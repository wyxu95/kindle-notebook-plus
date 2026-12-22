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
        # BusyBox wc scans the whole WAV and can outlast the toolbar's stop timeout.
        size=$(stat -c %s "$draft")
        if [ "$size" -gt 44 ]; then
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

# Any notebook may stop a recording whose notebook has left the device.
owner_present() {
    [ -d "/mnt/us/.notebooks/$owner" ]
}

# Deleting a folder deletes every notebook below it. Both IDs are validated.
# An unreadable library keeps the folder.
owner_inside() {
    inside=$(sqlite3 -readonly /var/local/ksdk.asset.db "WITH RECURSIVE tree(id) AS (
        SELECT '$1' UNION SELECT FOLDER_ID FROM Folders JOIN tree ON PARENT_FOLDER_ID = id)
        SELECT 1 FROM Nodes WHERE ASSET_ID = '$owner' AND PARENT_FOLDER_ID IN tree LIMIT 1") || return 0
    [ -n "$inside" ]
}

case "${1:-}" in
    can-delete)
        if recording; then
            recording_owner
            if [ "$owner" = "$2" ] || owner_inside "$2"; then
                DISPLAY=:0.0 "$runtime/luajit" "$runtime/notice.lua" deleting "$owner" \
                    </dev/null >/dev/null 2>&1 9>&- &
                echo "笔记正在录音: kept $2" >&2
                exit 1
            fi
        fi
        echo "can-delete: allowed $2" >&2
        echo allowed
        exit 0
        ;;
    start|toggle)
        if recording; then
            # Only the notebook that started the recording may toggle it off.
            current_notebook || exit 1
            recording_owner
            if [ "$notebook" != "$owner" ] && owner_present; then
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
            worker=$!
            # The toolbar waits on this reply. Answer as soon as audio flows,
            # and stop waiting once a failed worker has exited.
            i=0
            while [ $i -lt 50 ]; do
                size=$(stat -c %s "$draft" 2>/dev/null || :)
                if recording && [ "${size:-0}" -gt 44 ]; then
                    printf '%s\n' recording
                    exit 0
                fi
                kill -0 "$worker" 2>/dev/null || break
                usleep 20000
                i=$((i + 1))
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
            if ! current_notebook || [ "$notebook" = "$owner" ] || ! owner_present; then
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
i=0
while [ $i -lt 50 ]; do
    if [ -s "$destination" ]; then
        printf '%s\n' "$destination"
        exit 0
    fi
    usleep 20000
    i=$((i + 1))
done
cat "$state/arecord.log" >&2
exit 1
