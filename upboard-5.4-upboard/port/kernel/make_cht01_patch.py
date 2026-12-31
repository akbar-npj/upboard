#!/usr/bin/env python3
"""Regenerate the CHT01 DMI patch for pinctrl-upboard v1.2.0.

The patch is a generated artifact: this script creates
``patches/0001-cht01-dmi-match.patch`` (and the ``patches/`` directory
itself) from the canonical entry below, so a fresh copy of this project
never depends on a hand-created folder. Safe to re-run: it simply
rewrites the file with the same content.

Background: ``BOARD_UP_CHT01`` is defined in files/pinctrl-upboard.c but
v1.2.0 has no DMI entry for it, so probe falls through to ``default:``
with board_id defaulted to BOARD_UP_ADLN01. The entry below makes the
driver select the original-UP (Cherry Trail) pin mapping.

Run from anywhere:
    python3 upboard-5.4-upboard/port/kernel/make_cht01_patch.py
"""

from __future__ import annotations

from pathlib import Path

PATCH_NAME = "0001-cht01-dmi-match.patch"

PATCH_TEXT = """diff --git a/files/pinctrl-upboard.c b/files/pinctrl-upboard.c
index fe582f4..37b11e5 100644
--- a/files/pinctrl-upboard.c
+++ b/files/pinctrl-upboard.c
@@ -1277,6 +1277,13 @@ static struct gpio_chip upboard_gpio_chip = {
 
 /* DMI Matches to assign pin mapping driver data */
 static const struct dmi_system_id upboard_dmi_table[] = {
+	{
+		.ident = STR_ID(BOARD_UP_CHT01),
+		.matches = { /* UP (original, Cherry Trail Z8350) */
+			DMI_EXACT_MATCH(DMI_SYS_VENDOR, "AAEON"),
+			DMI_EXACT_MATCH(DMI_BOARD_NAME, "UP-CHT01"),
+		},
+	},
 	{
 		.ident = STR_ID(BOARD_UP_APL01),
 		.matches = { /* UP SQUARED */
"""


def main() -> int:
    out = Path(__file__).resolve().parent / "patches" / PATCH_NAME
    out.parent.mkdir(parents=True, exist_ok=True)  # create patches/ if absent
    out.write_text(PATCH_TEXT)
    print(f"wrote {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
