#!/bin/sh
# Continuous scrolling notebook hooks for KS3 5.20.1.0.2 KPPMainAppV2.
# Uses 10 pure vtable slots (no .text instruction patching).
set -eu
pid=$(pidof KPPMainApp)
expected=ba69626820a0fd55d636dc495a510d77d651f2f7dba923f63ff2f8781e624006
expected_tr=6a3f8e19307845330a66dad6293efec5b1aa5fd44f447964b213ebd854a8edc8

# Status reads the slots without stopping the UI.
word() {
    printf '0x%x' "0x$(dd if="/proc/$pid/mem" bs=4 skip=$(($1 / 4)) count=1 2>/dev/null | od -An -tx4 | tr -d ' ')"
}

runtime=/var/run/kindle-continuous-notes
so="$runtime/continuous_notes.so"
gdb_file=$(mktemp "$runtime/hook.XXXXXX")
trap 'unlink "$gdb_file"' EXIT

prepare_so() {
    test -f "$so"
    so_hash=$(sha256sum "$so" | cut -c 1-12)
    so_ver="$runtime/continuous_notes.${so_hash}.so"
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
        prepare_so
        cat >"$gdb_file" <<GDB
set unwindonsignal on
sharedlibrary libc
set \$lib = (void*)dlopen("$so_ver", 2)
if \$lib == 0
  printf "dlopen failed: %s\n", (char*)dlerror()
  detach
  quit 1
end
set \$f_setup = (unsigned int)dlsym(\$lib, "cn_setup_standalone")
set \$f_reg   = (unsigned int)dlsym(\$lib, "cn_reg_ev")
set \$f_dereg = (unsigned int)dlsym(\$lib, "cn_dereg_ev")
set \$f_act   = (unsigned int)dlsym(\$lib, "cn_set_act")
set \$f_pan   = (unsigned int)dlsym(\$lib, "cn_on_pan")
set \$f_strk  = (unsigned int)dlsym(\$lib, "cn_on_stroke")
set \$f_layer = (unsigned int)dlsym(\$lib, "cn_layer_changed")
set \$f_close = (unsigned int)dlsym(\$lib, "cn_em_closing")
set \$f_destroy = (unsigned int)dlsym(\$lib, "cn_em_destroyed")
set \$f_delete = (unsigned int)dlsym(\$lib, "cn_em_deleted")
if \$f_setup == 0 || \$f_reg == 0 || \$f_dereg == 0 || \$f_act == 0 || \$f_pan == 0 || \$f_strk == 0 || \$f_layer == 0 || \$f_close == 0 || \$f_destroy == 0 || \$f_delete == 0
  printf "Missing symbols in continuous_notes.so\n"
  detach
  quit 1
end
set {unsigned int}0x3141ec0 = \$f_setup
set {unsigned int}0x3143ad4 = \$f_reg
set {unsigned int}0x3143ae0 = \$f_act
set {unsigned int}0x3143ae4 = \$f_dereg
set {unsigned int}0x313b5c8 = \$f_pan
set {unsigned int}0x314abf4 = \$f_strk
set {unsigned int}0x314eb24 = \$f_layer
set {unsigned int}0x3141e48 = \$f_close
set {unsigned int}0x3141e38 = \$f_destroy
set {unsigned int}0x3141e3c = \$f_delete
printf "Installed continuous notes hooks (%s): setup=0x%x pan=0x%x stroke=0x%x layer=0x%x\n", "$so_hash", \$f_setup, \$f_pan, \$f_strk, \$f_layer
detach
GDB
        ;;
    remove)
        cat >"$gdb_file" <<'GDB'
set {unsigned int}0x3141ec0 = 0x016b0601
set {unsigned int}0x3143ad4 = 0x016de9d5
set {unsigned int}0x3143ae0 = 0x016df1bd
set {unsigned int}0x3143ae4 = 0x016dbbe9
set {unsigned int}0x313b5c8 = 0x0161b7d9
set {unsigned int}0x314abf4 = 0x0182f391
set {unsigned int}0x314eb24 = 0x018a95b1
set {unsigned int}0x3141e48 = 0x016aec05
set {unsigned int}0x3141e38 = 0x016ac651
set {unsigned int}0x3141e3c = 0x016ac729
printf "Restored native continuous notes vtable slots.\n"
detach
GDB
        ;;
    status)
        setup=$(word 0x3141ec0); pan=$(word 0x313b5c8); stroke=$(word 0x314abf4); layer=$(word 0x314eb24)
        if [ "$setup" != 0x16b0601 ] && [ "$pan" != 0x161b7d9 ] && [ "$layer" != 0x18a95b1 ]; then
            echo "continuous-notes: installed (setup=$setup pan=$pan stroke=$stroke layer=$layer)"
        else
            echo "continuous-notes: stock (setup=$setup pan=$pan stroke=$stroke layer=$layer)"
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
