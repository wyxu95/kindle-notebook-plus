#!/bin/sh
# The launch URI keeps the opening page. Follow the view selected by the editor.
set -eu
notebook=$1
# The recorder can see the process even when the framework owns a private PID file.
pid=$(pidof KPPMainApp)
case "$pid" in ''|*[!0-9]*) exit 1 ;; esac
pattern=" KPPMainApp: \\[$pid:[0-9]+\\] (\\[NotebookAppManager:INFO\\] Opening notebook with ID:|\\[EditorCoordinator:INFO\\] (Registering EditorView|Updating context for EditorView|Setting active EditorView|Deregistering EditorView))"

# The recorder bridge journals the latest notebook across syslog rotation.
events=$(grep -E "$pattern" /var/run/kindle-notebook-recorder/page-events 2>/dev/null || :)
case "$events" in
    *'Opening notebook with ID:'*) ;;
    *)
        # Capture the live events first. Prepend archives only as far as the latest open.
        exec 3</var/log/messages
        archives=$(ls -1r /var/local/log/messages_*.gz 2>/dev/null || :)
        events=$(grep -E "$pattern" <&3 || :)
        for archive in $archives; do
            case "$events" in *'Opening notebook with ID:'*) break ;; esac
            older=$(zcat "$archive" | grep -E "$pattern" || :)
            events="$older
$events"
        done
        ;;
esac
printf '%s\n' "$events" | awk -v notebook="$notebook" '
    /Opening notebook with ID:/ {
        book = $9; sub(/,$/, "", book)
        delete pages; active = ""
    }
    /Registering EditorView|Updating context for EditorView/ { pages[$(NF-3)] = $NF }
    /Deregistering EditorView/ { delete pages[$7] }
    /Setting active EditorView/ { active = $8; sub(/,$/, "", active) }
    END {
        page = pages[active]
        if (book != notebook || page !~ /^[A-Za-z0-9_!-]+$/) exit 1
        print page
    }
'
