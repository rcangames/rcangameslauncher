# RCAN Games OS visual identity assets

- Branding: `assets/branding/` contains the horizontal Hub logo and square OS icon.
- Cursor artwork: `assets/cursors/{cyan,red,yellow}/` contains 18 editable SVG cursor illustrations per accent colour.
- Cursor bodies use metallic white/silver; accent details use the selected RCAN identity colour.

## Installation

The Hub build keeps the editable SVG sources under
`/usr/local/share/rcan/cursor-source` and installs the logo assets under
`/usr/local/share/rcan/branding`.

`os/scripts/build-cursors.sh` converts each SVG set into native Xcursor files
at 32, 48 and 64 pixels. The build host needs `librsvg` (`rsvg-convert`) and
`xorg-xcursorgen`. The resulting themes are installed system-wide as:

- `/usr/share/icons/RCAN-Cyan`
- `/usr/share/icons/RCAN-Red`
- `/usr/share/icons/RCAN-Yellow`

The locked session exports `XCURSOR_THEME` and `XCURSOR_SIZE` before
starting Gamescope. Cyan is the default. An administrator can select one of
the three shipped themes by setting `RCAN_CURSOR_THEME` in the root-owned
`/etc/rcan/session.conf`. The value is allow-listed by `rcan-session`;
unknown values safely fall back to `RCAN-Cyan`.

The Hub brand logo is displayed in the top bar. Cursor SVGs remain the
editable source of truth; generated Xcursor binaries are build artefacts.
