#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT
# The patched mpv 0.40.0 for 16-channel WASAPI exclusive output (P11r, ADR-0020): FFmpeg 7.1.1 from
# its release tarball (shared, with dav1d), then mpv 0.40.0 from its tag tarball with the patches in
# this folder, linked against MSYS2's UCRT64 packages, then the folder the Show Player uses: mpv.exe,
# mpv.com and every DLL they load, with a SHA256 manifest and the provenance.
# Run by build.ps1 inside MSYS2 (MSYSTEM=UCRT64); see app-player/tools/mpv16/README.md.
#   WORK  work folder (downloads in $WORK/dl, sources, builds), e.g. /e/cache/player/mpv16
#   OUT   the finished folder, e.g. /c/esp/b/player/mpv-0.40.0-p16 (replaced)
#   JOBS  parallel compile jobs (default 6)
set -euo pipefail

: "${WORK:?}" "${OUT:?}"
JOBS="${JOBS:-6}"
HERE="$(cd "$(dirname "$0")" && pwd)"
FF_VER=7.1.1
MPV_VER=0.40.0
OPUS_VER=1.5.2
OPUS_PREFIX="$WORK/opus-$OPUS_VER-prefix"
SRC="$WORK/src"
FF_PREFIX="$WORK/ffmpeg-$FF_VER-prefix"
MPV_BUILD="$WORK/build-mpv"
export PATH="/ucrt64/bin:/usr/bin:$PATH"

[ "${MSYSTEM:-}" = UCRT64 ] || { echo "run in MSYS2 UCRT64 (build.ps1 does)"; exit 2; }
mkdir -p "$SRC"

echo "== FFmpeg $FF_VER (shared, as close to the pinned build's n7.1.1 as the tarball allows)"
# Network with Windows' own TLS (schannel): the player's music plays internet radio through mpv.
FF_CONF=(--prefix="$FF_PREFIX"
    --enable-shared --disable-static --disable-programs --disable-doc --disable-debug
    --enable-gpl --enable-version3
    --enable-libdav1d --enable-zlib --enable-bzlib
    --enable-d3d11va --enable-dxva2 --enable-ffnvcodec --enable-nvdec
    --enable-network --enable-schannel
    --disable-vulkan --disable-autodetect --enable-w32threads)
if [ "$(cat "$FF_PREFIX/.configure" 2>/dev/null)" != "${FF_CONF[*]}" ]; then
    rm -rf "$SRC/ffmpeg-$FF_VER" "$WORK/build-ffmpeg" "$FF_PREFIX"
    tar -xJf "$WORK/dl/ffmpeg-$FF_VER.tar.xz" -C "$SRC"
    mkdir -p "$WORK/build-ffmpeg"
    cd "$WORK/build-ffmpeg"
    "$SRC/ffmpeg-$FF_VER/configure" "${FF_CONF[@]}"
    make -j"$JOBS"
    make install
    echo "${FF_CONF[*]}" > "$FF_PREFIX/.configure"
fi

echo "== libopus $OPUS_VER (shared, float; the laptop encoder service's codec, P11v)"
OPUS_CONF=(--prefix="$OPUS_PREFIX" --enable-shared --disable-static --disable-doc --disable-extra-programs)
if [ "$(cat "$OPUS_PREFIX/.configure" 2>/dev/null)" != "${OPUS_CONF[*]}" ]; then
    rm -rf "$SRC/opus-$OPUS_VER" "$WORK/build-opus" "$OPUS_PREFIX"
    tar -xzf "$WORK/dl/opus-$OPUS_VER.tar.gz" -C "$SRC"
    mkdir -p "$WORK/build-opus"
    cd "$WORK/build-opus"
    CFLAGS="-O2" "$SRC/opus-$OPUS_VER/configure" "${OPUS_CONF[@]}"
    make -j"$JOBS"
    make install
    echo "${OPUS_CONF[*]}" > "$OPUS_PREFIX/.configure"
fi

echo "== mpv $MPV_VER + patches"
rm -rf "$SRC/mpv-$MPV_VER" "$MPV_BUILD"
tar -xzf "$WORK/dl/mpv-$MPV_VER.tar.gz" -C "$SRC"
for p in "$HERE"/*.patch; do
    echo "patch: $(basename "$p")"
    patch -d "$SRC/mpv-$MPV_VER" -p1 --no-backup-if-mismatch < "$p"
done
export PKG_CONFIG_PATH="$FF_PREFIX/lib/pkgconfig"
meson setup "$MPV_BUILD" "$SRC/mpv-$MPV_VER" --buildtype=release --prefix="$WORK/mpv-prefix" \
    -Dlibmpv=false -Dcplayer=true \
    -Dwasapi=enabled -Dd3d11=enabled -Dd3d-hwaccel=enabled -Dgl-win32=enabled \
    -Dvulkan=enabled -Dshaderc=enabled -Dspirv-cross=enabled \
    -Dlua=luajit -Djavascript=enabled -Dlcms2=enabled -Djpeg=enabled -Duchardet=enabled \
    -Dzimg=enabled -Drubberband=enabled -Dlibarchive=enabled \
    -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
meson compile -C "$MPV_BUILD" -j "$JOBS"

echo "== the folder: $OUT"
rm -rf "$OUT"
mkdir -p "$OUT"
cp "$MPV_BUILD/mpv.exe" "$MPV_BUILD/mpv.com" "$OUT/"
# Every DLL mpv.exe loads that is not Windows' own (ldd lists them with their MSYS2 path; FFmpeg's
# own are found through PATH).
export PATH="$FF_PREFIX/bin:$PATH"
if ldd "$OUT/mpv.exe" | grep -qE 'not found|\?\?\?'; then
    ldd "$OUT/mpv.exe" | grep -E 'not found|\?\?\?'
    echo "a DLL of mpv.exe was not found"; exit 1
fi
ldd "$OUT/mpv.exe" | awk '{print $3}' | grep -iE '^/(ucrt64|e|c)/' | grep -viE '/windows/' | sort -u |
    while read -r dll; do cp "$dll" "$OUT/"; done
cp "$HERE"/*.patch "$OUT/"
# libopus and what it loads, for the encoder service (player_core bin/inclusia_encoder.dart, P11v).
cp "$OPUS_PREFIX/bin/libopus-0.dll" "$OUT/"
cp "$SRC/opus-$OPUS_VER/COPYING" "$OUT/libopus-COPYING.txt"
# (it loads only Windows' own today: the grep finds nothing, which must not end the build)
{ ldd "$OUT/libopus-0.dll" | awk '{print $3}' | grep -iE '^/(ucrt64|e|c)/' | grep -viE '/windows/' || true; } | sort -u |
    while read -r dll; do [ -e "$OUT/$(basename "$dll")" ] || cp "$dll" "$OUT/"; done

echo "== provenance"
{
    echo "mpv $MPV_VER patched for 16-channel WASAPI exclusive and the PCM tap (app-player/tools/mpv16, P11r, P11v)"
    echo "built: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "sources:"
    (cd "$WORK/dl" && sha256sum "ffmpeg-$FF_VER.tar.xz" "mpv-$MPV_VER.tar.gz" "opus-$OPUS_VER.tar.gz")
    echo "patches:"
    (cd "$HERE" && sha256sum ./*.patch)
    echo "ffmpeg configuration:"
    grep -m1 'FFMPEG_CONFIGURATION' "$WORK/build-ffmpeg/config.h" || true
    echo "MSYS2 packages:"
    pacman -Q
} > "$OUT/PROVENANCE.txt"
# Run without the MSYS2 and FFmpeg folders on PATH: the folder must hold every DLL itself.
(PATH=/usr/bin; "$OUT/mpv.com" --no-config --version) >> "$OUT/PROVENANCE.txt"
(cd "$OUT" && sha256sum -- *.exe *.com *.dll *.patch libopus-COPYING.txt PROVENANCE.txt > SHA256SUMS.txt)
echo "done: $OUT ($(ls "$OUT" | wc -l) files)"
