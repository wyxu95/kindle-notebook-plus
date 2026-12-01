#!/bin/sh
# Continuous scrolling notebook hooks for KS3 5.20.1.0.2 KPPMainAppV2.
# Uses 7 pure vtable slots (no .text instruction patching).
set -eu
pid=$(pidof KPPMainApp)
expected=ba69626820a0fd55d636dc495a510d77d651f2f7dba923f63ff2f8781e624006
expected_tr=6a3f8e19307845330a66dad6293efec5b1aa5fd44f447964b213ebd854a8edc8
actual=$(sha256sum "/proc/$pid/exe" | cut -d ' ' -f 1)
test "$actual" = "$expected" -o "$actual" = "$expected_tr"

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
if \$f_setup == 0 || \$f_reg == 0 || \$f_dereg == 0 || \$f_act == 0 || \$f_pan == 0 || \$f_strk == 0 || \$f_layer == 0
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
printf "Restored native continuous notes vtable slots.\n"
detach
GDB
        ;;
    status)
        cat >"$gdb_file" <<'GDB'
if *(unsigned int*)0x3141ec0 != 0x016b0601 && *(unsigned int*)0x313b5c8 != 0x0161b7d9 && *(unsigned int*)0x314eb24 != 0x018a95b1
  printf "continuous-notes: installed (setup=0x%x pan=0x%x stroke=0x%x layer=0x%x)\n", *(unsigned int*)0x3141ec0, *(unsigned int*)0x313b5c8, *(unsigned int*)0x314abf4, *(unsigned int*)0x314eb24
else
  printf "continuous-notes: stock (setup=0x%x pan=0x%x stroke=0x%x layer=0x%x)\n", *(unsigned int*)0x3141ec0, *(unsigned int*)0x313b5c8, *(unsigned int*)0x314abf4, *(unsigned int*)0x314eb24
end
detach
GDB
        ;;
    *)
        printf 'usage: %s install|reload|remove|status\n' "$0" >&2
        exit 2
        ;;
esac

timeout 15 gdb -nx -q -batch -iex 'set auto-solib-add off' \
    -iex 'set print thread-events off' -p "$pid" -x "$gdb_file"
