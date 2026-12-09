#!/bin/sh
# Record button hooks for Kindle Scribe 3 firmware 5.20.1.0.2 KPPMainAppV2.
set -eu
pid=$(pidof KPPMainApp)
expected=ba69626820a0fd55d636dc495a510d77d651f2f7dba923f63ff2f8781e624006
expected_tr=6a3f8e19307845330a66dad6293efec5b1aa5fd44f447964b213ebd854a8edc8

# Status reads the slots without stopping the UI.
word() {
    printf '0x%x' "0x$(dd if="/proc/$pid/mem" bs=4 skip=$(($1 / 4)) count=1 2>/dev/null | od -An -tx4 | tr -d ' ')"
}

runtime=/var/run/kindle-notebook-recorder
so="$runtime/native-toolbar-status.so"
gdb_file=$(mktemp "$runtime/hook.XXXXXX")
trap 'unlink "$gdb_file"' EXIT

prepare_so() {
    test -f "$so"
    so_hash=$(sha256sum "$so" | cut -c 1-12)
    so_ver="$runtime/native-toolbar-status.${so_hash}.so"
    if [ ! -f "$so_ver" ]; then
        cp "$so" "$so_ver"
        chmod 755 "$so_ver"
    fi
}

case "${1:-}" in
    install|reload|remove)
        actual=$(sha256sum "/proc/$pid/exe" | cut -d ' ' -f 1)
        test "$actual" = "$expected" -o "$actual" = "$expected_tr"
        ;;
esac

case "${1:-}" in
    install|reload)
        test -S "$runtime/control"
        prepare_so
        cat >"$gdb_file" <<GDB
set unwindonsignal on
if !((*(unsigned int*)0x3153dc4 == 0x01983101 && *(unsigned int*)0x19721bc == 0x4b324a31 && *(unsigned int*)0x19721c0 == 0xb08fb5f0) || (*(unsigned int*)0x19721bc == 0xf000f8df && *(unsigned int*)0x3153dc4 != 0x01983101))
  printf "The toolbar has a different hook or instruction sequence.\n"
  detach
  quit 1
end
sharedlibrary libc
set \$library = (void*)dlopen("$so_ver", 2)
if \$library == 0
  printf "Module load failed: %s\n", (char*)dlerror()
  detach
  quit 1
end
set \$build = (unsigned int)dlsym(\$library, "native_recorder_build")
set \$tap = (unsigned int)dlsym(\$library, "native_recorder_tap")
set \$guard = (unsigned int)dlsym(\$library, "native_recorder_delete")
set \$folder = (unsigned int)dlsym(\$library, "native_recorder_delete_folder")
if \$folder == 0 || \$guard == 0 || \$build == 0 || \$tap == 0
  printf "The recording module has missing symbols.\n"
  detach
  quit 1
end
set {unsigned int}0x19721c0 = \$tap
set {unsigned int}0x19721bc = 0xf000f8df
set {unsigned int}0x3153dc4 = \$build
set {unsigned int}0x30e9bb0 = \$guard
set {unsigned int}0x30e9b48 = \$folder
printf "Native recording hooks (%s): layout 0x%x, tap 0x%x\n", "$so_hash", \$build, \$tap
detach
GDB
        ;;
    remove)
        cat >"$gdb_file" <<'GDB'
if *(unsigned int*)0x19721bc == 0x4b324a31 && *(unsigned int*)0x3153dc4 == 0x01983101
  set {unsigned int}0x30e9bb0 = 0x02411445
  set {unsigned int}0x30e9b48 = 0x0240ffb5
  printf "Recording hook already absent.\n"
  detach
  quit 0
end
if *(unsigned int*)0x19721bc != 0xf000f8df
  printf "Unexpected toolbar instruction sequence.\n"
  detach
  quit 1
end
set {unsigned int}0x30e9bb0 = 0x02411445
set {unsigned int}0x30e9b48 = 0x0240ffb5
set {unsigned int}0x3153dc4 = 0x01983101
set {unsigned int}0x19721bc = 0x4b324a31
set {unsigned int}0x19721c0 = 0xb08fb5f0
printf "Restored native toolbar code and configuration.\n"
detach
GDB
        ;;
    status)
        layout=$(word 0x3153dc4); patch=$(word 0x19721bc); tap=$(word 0x19721c0)
        if [ "$patch" = 0xf000f8df ] && [ "$layout" != 0x1983101 ]; then
            echo "recorder: installed (layout=$layout tap=$tap)"
        else
            echo "recorder: stock (0x3153dc4=$layout 0x19721bc=$patch)"
        fi
        exit 0
        ;;
    *)
        printf 'usage: %s install|reload|remove|status\n' "$0" >&2
        exit 2
        ;;
esac

# gdb runs dlopen on the stopped main thread. Attach while that thread waits
# in poll rather than inside malloc or the loader.
i=0
while [ $i -lt 20 ]; do
    case "$(cat "/proc/$pid/wchan" 2>/dev/null)" in *poll* | *select*) break ;; esac
    usleep 100000
    i=$((i + 1))
done
timeout 15 gdb -nx -q -batch -iex 'set auto-solib-add off' \
    -iex 'set print thread-events off' -p "$pid" -x "$gdb_file"
