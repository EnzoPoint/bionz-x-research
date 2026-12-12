#!/bin/bash
# Builds RawLive V71.3 (SMOD v2, ILCE-6400 firmware 2.00 build 8.2.5.7 only) inside the mlv2-build:24.04 container.
# Run it through build_docker.sh, or by hand with /w = this folder (writable) and /bx = the repository root (read-only):
#   docker run --rm --network none -v "$PWD/mods/rawlive":/w -v "$PWD":/bx:ro -w /w mlv2-build:24.04 bash build.sh
# Output: out/RAWLIVE-24P-V713.mod and out/rl_stub_v71.bin, with out/SHA256SUMS.
# The flags, menu and hooks are the ones the frozen RAWLIVE-24P-V713.mod was built with; any change changes its SHA-256.
set -euo pipefail
cd /w
M=src
OUT=out
rm -rf "$OUT"; mkdir -p "$OUT"
common=(-mthumb -mcpu=cortex-a5 -mno-unaligned-access -mfpu=vfpv3-d16 -mfloat-abi=softfp -O2
        -ffreestanding -fno-builtin -nostdlib -fno-stack-protector -fno-tree-vectorize
        -fno-jump-tables -fno-tree-switch-conversion -fno-tree-loop-distribute-patterns
        -fno-unwind-tables -fno-asynchronous-unwind-tables -fomit-frame-pointer
        -Wall -Wextra -Werror -fpie -fvisibility=hidden -I"$M")
{
  echo "toolchain: $(arm-linux-gnueabi-gcc --version | head -1)"
  echo "pack_mod_v2.py sha256: $(sha256sum /bx/tools/research/pack_mod_v2.py | cut -c1-64)"
  echo "mod_v2.ld sha256: $(sha256sum /bx/tools/native_camera/mlv2/mod_v2.ld | cut -c1-64)"
} > "$OUT/toolchain.txt"
noabs() {
  if arm-linux-gnueabi-readelf -rW "$1" | grep -E "R_ARM_(ABS32|GOT|TARGET1|PLT32|JUMP_SLOT|GLOB_DAT)"; then
    echo "$1: absolute or GOT relocations, not position independent" >&2; exit 1
  fi
}
nohelper() {
  if arm-linux-gnueabi-objdump -d "$1" | grep -qE "<(memcpy|memset|__aeabi_[a-z0-9]*|__udivsi3|__divsi3)>"; then
    echo "unexpected runtime helper in $1" >&2; exit 1
  fi
}

# 1. av-cam stub: position-independent blob, no outside call, at most 3200 bytes.
#    rl_blob.S embeds out/rl_stub_v56.bin (the stub has not changed since V55); the V71 flags must give the same bytes.
arm-linux-gnueabi-gcc "${common[@]}" -c "$M/rl_stub_entry.S" -o "$OUT/rl_stub_entry.o"
noabs "$OUT/rl_stub_entry.o"
build_stub() {   # $1 = suffix, $2 = flags
  arm-linux-gnueabi-gcc "${common[@]}" $2 -c "$M/rl_stub.c" -o "$OUT/rl_stub$1.o"
  noabs "$OUT/rl_stub$1.o"
  arm-linux-gnueabi-ld --build-id=none -T "$M/rl_stub.ld" "$OUT/rl_stub_entry.o" "$OUT/rl_stub$1.o" -o "$OUT/rl_stub$1.elf"
  if arm-linux-gnueabi-nm -u "$OUT/rl_stub$1.elf" | grep -q .; then echo "undefined symbol in stub$1" >&2; exit 1; fi
  nohelper "$OUT/rl_stub$1.elf"
  arm-linux-gnueabi-objcopy -O binary -j .text "$OUT/rl_stub$1.elf" "$OUT/rl_stub$1.bin"
  if [ "$(stat -c %s "$OUT/rl_stub$1.bin")" -gt 3200 ]; then echo "stub$1 > 3200 bytes" >&2; exit 1; fi
}
STUB_V56="-DRL_SERIE=1 -DRL_V47=1 -DRL_V48=1 -DRL_V49=1 -DRL_V50=1 -DRL_V51=1 -DRL_V53B=1 -DRL_V55=1 -DRL_V56=1"
build_stub _v56 "$STUB_V56 -Os"
build_stub _v71 "$STUB_V56 -DRL_V57=1 -DRL_V58=1 -DRL_V59=1 -DRL_V60=1 -DRL_V61=1 -DRL_V62=1 -DRL_V63=1 -DRL_V64=1 -DRL_V65=1 -DRL_V66=1 -DRL_V67=1 -DRL_V68=1 -DRL_V69=1 -DRL_V70C=1 -DRL_V71A=1 -DRL_V71C=1 -DRL_V71S=1 -DRL_V71R=1 -DRL_V71F=1 -DRL_V71K=1 -Os"
cmp "$OUT/rl_stub_v56.bin" "$OUT/rl_stub_v71.bin" || { echo "V71 stub differs from the embedded one" >&2; exit 1; }

# 2. the mod (im.elf side): rl_mod.c includes the other .c files.
NAME=RAWLIVE-24P-V713
CF="-DRL_VARIANT=3 -DRL_SERIE=1 -DRL_V46=1 -DRL_V47=1 -DRL_V48=1 -DRL_V49=1 -DRL_V50=1 -DRL_V51=1 -DRL_V52=1 -DRL_V53B=1 -DRL_V55=1 -DRL_V56=1 -DRL_V57=1 -DRL_V58=1 -DRL_V59=1 -DRL_V60=1 -DRL_V61=1 -DRL_V62=1 -DRL_V63=1 -DRL_V64=1 -DRL_V65=1 -DRL_V66=1 -DRL_V67=1 -DRL_V68=1 -DRL_V69=1 -DRL_V70C=1 -DRL_V71A=1 -DRL_V71C=1 -DRL_V71S=1 -DRL_V71R=1 -DRL_V71F=1 -DRL_V71K=1 -DRL_V712=1 -DRL_V713=1"
for s in rl_core rl_mod; do arm-linux-gnueabi-gcc "${common[@]}" $CF -c "$M/$s.c" -o "$OUT/$s.o"; done
arm-linux-gnueabi-gcc "${common[@]}" $CF -c "$M/rl_blob.S" -o "$OUT/rl_blob.o"
arm-linux-gnueabi-gcc "${common[@]}" -c "$M/rl_guard.S" -o "$OUT/rl_guard.o"
for o in "$OUT/rl_core.o" "$OUT/rl_mod.o" "$OUT/rl_blob.o" "$OUT/rl_guard.o"; do noabs "$o"; done
arm-linux-gnueabi-ld --build-id=none -T /bx/tools/native_camera/mlv2/mod_v2.ld \
  "$OUT/rl_core.o" "$OUT/rl_mod.o" "$OUT/rl_blob.o" "$OUT/rl_guard.o" -o "$OUT/rawlive.elf"
nohelper "$OUT/rawlive.elf"
arm-linux-gnueabi-nm -n "$OUT/rawlive.elf" > "$OUT/rawlive.sym"

# Menu labels and hooks as built for the frozen V71.3 file (the French labels "Affichage", "Son", "Bip", "Viseur" are part of it).
# The loader takes at most 6 choices per item, so 1090 left the Geometry menu when 736 came in (844 is now index 3).
pack() {   # $1 = output
  (cd /bx && PYTHONDONTWRITEBYTECODE=1 python3 -m tools.research.pack_mod_v2 \
    --elf "/w/$OUT/rawlive.elf" --name "$NAME" --on rl_on --off rl_off --bss 16384 \
    --submenu-bss-off 4 --submenu-cfg rl_cfg --data-symbol rl_stub_blob \
    --reloc-layout tools/native_camera/mlv2/reference_layout_ilce6400.txt \
    --hook 0x0655a598:2de9f04184b0044602af0846:rl_event_push \
    --hook 0x06443430:2de9f04184b0054604af036b:rl_ppf_hook \
    --data-symbol o58_font --data-symbol o60_font \
    --submenu-item "Trigger:0:REC|C1|C2" \
    --submenu-item "Geometry (24p only):3:1134 full|1080 1080p|858 2.35:1|844 2.39:1|736 band|720 band" \
    --submenu-item "Max clip:2:30 s|2 min|until card" \
    --submenu-item "Affichage:0:REC Sony|Off" --submenu-item "Son:0:On|Off" --submenu-item "Bip:0:On|Off" \
    --submenu-item "Viseur:0:Pause|Continu (essai)" \
    --out "$1")
}
# Exactly three relocated words, all in libObj.so: push resume (ev_push_orig + 16), PPF resume (ppf_orig + 16) and the
# PA-to-VA slot (rl_pa2va_slot), with their reference values. Sony's functions are resolved by name, nothing else moves.
check_relocs() {
  python3 -I -c "import json,sys
s={l.split()[2]:int(l.split()[0],16) for l in open('$OUT/rawlive.sym') if len(l.split())==3}
want={(s['ev_push_orig']&~1)+16:'0x655a5a5',(s['ppf_orig']&~1)+16:'0x644343d',s['rl_pa2va_slot']:'0x6448151'}
w=json.load(open(sys.argv[1])).get('reloc_words',[])
got={int(x['offset'],16):x['value'] for x in w if x['lib']=='libObj.so'}
sys.exit(0 if len(w)==3 and got==want else 'unexpected relocated words: %s (expected %s)'%(w,{hex(k):v for k,v in want.items()}))" "$1"
}
pack "/w/$OUT/$NAME.mod" > "/w/$OUT/pack.json"
check_relocs "$OUT/pack.json"
(cd "$OUT" && sha256sum "$NAME.mod" rl_stub_v71.bin > SHA256SUMS)
cat "$OUT/SHA256SUMS"
