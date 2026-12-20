# mpv16: the patched mpv 0.40.0 for the 16-channel card (P11r, ADR-0020) and the PCM tap (P11v, ADR-0023)

mpv 0.40.0 cannot open more than 8 channels in WASAPI exclusive mode. In
`audio/out/ao_wasapi_utils.c`, `set_waveformat()` turns every layout with more than 8 channels into
7.1 before Windows is asked. `search_channels()` then tries only layouts of up to 8 channels. The
bench's log (measurements/adr20-exp2-2026-10-05.md) shows exactly this, and v0.41.0 and master have
the same code. The patch in this folder keeps such a layout **in exclusive mode only, and only when
its named positions fit the WAVEFORMATEXTENSIBLE mask exactly** (for the card:
`fl-fr-fc-lfe-bl-br-flc-frc-bc-sl-sr-tc-tfl-tfc-tfr-tbl` = 0x0000FFFF). It also tries that layout
first in the exclusive search, so the card's 32-bit container with 24 valid bits is found. Shared
mode, `unknown16` and layouts that do not fit the mask behave as before. The patch carries a
commit message and can be offered upstream as it is.

| File | What |
|---|---|
| `0001-ao_wasapi-exclusive-mode-more-than-8-channels.patch` | the patch (`patch -p1` in mpv's source) |
| `0002-ao-pcm-tap-shared-memory-copy-of-device-samples.patch` | P11v: `--wasapi-pcm-tap=<name>` (and `--ao-pcm-tap` for tests): every block the card gets, with its position and epoch, in a shared-memory ring `Local\<name>` for the laptop encoder service (layout in audio/out/pcm_tap.h; the design notes of the player "Version 0.30.0 (P11v)") |
| `build.ps1` | downloads (SHA256-checked), MSYS2 in `D:\msys64`, packages, build token, runs build.sh |
| `build.sh` | in MSYS2 UCRT64: FFmpeg 7.1.1 (shared, dav1d, d3d11va/dxva2/nvdec), libopus 1.5.2 (for the encoder service), mpv 0.40.0 + the patches (meson), the folder with its DLLs, `libopus-COPYING.txt`, `PROVENANCE.txt`, `SHA256SUMS.txt` |

```powershell
.\app-player\tools\mpv16\build.ps1                     # -> $env:AURACAST_BUILD_ROOT\mpv-0.40.0-p16
```

The build is not the pinned shows' mpv (shinchiro's static 0.40.0 with FFmpeg n7.1.1-57). The
player keeps that one as the default until this build passes the player's real-mpv suite and the
test bench's check on the 16-channel card. Provenance, results and how the player
uses it: the design notes of the player, "P11r".
