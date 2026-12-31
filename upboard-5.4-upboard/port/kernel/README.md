# Kernel port: UP (CHT01) HAT driver on Ubuntu 24.04 / kernel 6.8

Target: **Ubuntu 24.04 LTS (amd64), kernel 6.8**, run on the UP board itself.
This replaces the Ubuntu 20.04 / vendor 5.4.0-1.0~upboard5 path described in the repo-level README (`../../README.md`).

## Why not mainline / upstream `pinctrl-upboard`?

Bootlin upstreamed the AAEON UP FPGA support in two steps:

- `mfd: Add support for AAEON UP board FPGA` + LED driver — **Linux 6.14**
- `pinctrl: Add pin controller driver for AAEON UP boards` — **Linux 6.18**

At the time of writing (6.18) the upstream pinctrl driver only has DMI
mappings for **UP Squared (`UP-APL01`)**. The original UP (CHT01, Cherry
Trail Z8350) needs its own pin mapping / `INT3452` Cherryview pin groups,
which upstream does not yet have. Ubuntu 24.04 ships **6.8** and Ubuntu
26.04 (not yet released at writing time) will ship 6.17/6.18 — so neither
gives CHT01 support out of the box.

The practical, tested path is therefore AAEON's out-of-tree DKMS driver,
`up-division/pinctrl-upboard` **v1.2.0** (kernel 6.17+ supported, changelog
1.1.9), which already contains:

- `upboard-fpga` — binds ACPI `AANT0F01` (UP2) / **`AANT0F04` (original UP)**
- `pinctrl-upboard` — 40-pin HAT mux / GPIO chip, with the original-UP pin
  tables (`upboard_up_pinctrl_desc`, `upboard_up_rpi_mapping`)
- `pwm-upboard` / `pwm-lpss*` — HAT PWM
- `spi-pxa2xx-up` — HAT SPI (also supplies the `pc00.spi*.aml` ACPI upgrades)
- `leds-upboard` — board LEDs

The in-tree Cherryview drivers Ubuntu 24.04 already ships cover the SoC
side (`pinctrl-cherryview`, `i2c-designware-pci`, `serial 8250_dw`,
`pwm-lpss-pci`); no vendor override for those is needed on 6.8.

## The one real gap: CHT01 has no DMI entry

`BOARD_UP_CHT01` (`= 0`) is defined in `files/pinctrl-upboard.c` but never
listed in `upboard_dmi_table`. Without a match, `pinctrl-upboard` probe
falls through to the `default:` case — the *correct* `upboard_up` desc /
rpi mapping, but with `board_id` defaulted to `BOARD_UP_ADLN01`, so
`upboard_alt_func_enable()` takes ADLN01-family pin-mux mode overrides
(e.g. SPI `mode=7`, UART `mode=2`) instead of the generic defaults the
original UP needs, and the `switch(pctrl->ident)` CS/PWM handling is skipped.

`patches/0001-cht01-dmi-match.patch` adds the missing entry:

```c
{
	.ident = STR_ID(BOARD_UP_CHT01),
	.matches = { /* UP (original, Cherry Trail Z8350) */
		DMI_EXACT_MATCH(DMI_SYS_VENDOR, "AAEON"),
		DMI_EXACT_MATCH(DMI_BOARD_NAME, "UP-CHT01"),
	},
},
```

Verified: `git stash` → `git apply --check` passes against the pristine
v1.2.0 tree; the edit is also applied in-tree in
`pinctrl-upboard/files/pinctrl-upboard.c` (line 1284).

The patch file is a generated artifact, not hand-maintained:
`make_cht01_patch.py` creates `patches/` and writes the patch from the
canonical entry above, so a fresh copy of the project regenerates it
instead of relying on a pre-existing folder. Re-run it with
`python3 port/kernel/make_cht01_patch.py` (also done automatically by
`../homeassistant/install-on-upboard.sh` and by
`../homeassistant/test/check_config.py`).

> `UP-CHT01` is the DMI board name reported by the original UP. If your
> board reports something else, check with
> `cat /sys/class/dmi/id/board_name` and adjust the patch.

## Build & install (on the UP board)

```sh
# 1. Ubuntu 24.04, then:
sudo apt install -y dkms linux-headers-generic

# 2. copy this port/ tree to the board, then:
cd port/kernel/pinctrl-upboard
git checkout -- files/pinctrl-upboard.c   # ensure pristine v1.2.0
git apply /path/to/port/kernel/patches/0001-cht01-dmi-match.patch

# 3. build the .deb (dh-dkms + debhelper) and install it:
sudo apt install -y dh-dkms debhelper devscripts
debuild -i -us -uc
sudo dpkg -i ../../pinctrl-upboard_1.2.0_amd64.deb   # debuild drops it in port/kernel/
sudo reboot
```

DKMS builds the 9 modules for the running kernel (`dkms.conf`,
`BUILT_MODULE_NAME[0..8]`) and `setup.sh` (via `make setup`) installs the
`acpi-upgrades` hook + `adc/*.aml` / `spi/*.aml` into the initramfs,
blacklists the conflicting in-tree `gpio_aaeon` / `spi_pxa2xx_platform` /
`spi_pxa2xx_core`, and runs `update-initramfs -u -k all`.

Verify after reboot with `../scripts/verify-hat.sh` (it warns on any
kernel other than the 5.4 vendor one — on 6.8 expect `WARN: not the
vendor 5.4.0-1 kernel`; the I2C/SPI/UART/PWM/GPIO/LED sections are the
real checks). Also confirm:

```sh
lsmod | grep -E 'upboard|pinctrl_upboard|spi_pxa2xx_up|pwm_upboard'
dmesg | grep -i 'compatible upboard id'   # expect: compatible upboard id 0
cat /sys/class/dmi/id/board_name          # expect: UP-CHT01
```

## What is NOT ported here

- **Upstream 6.18+ pinctrl mappings for CHT01** — still upstream work
  (Bootlin notes only UP Squared is supported). When an upstream kernel
  with CHT01 mappings lands, this DKMS tree can be dropped.
- **Cherryview pinctrl / DesignWare I2C / 8250_dw / pwm-lpss** — upstream
  in 6.8, no port needed.
- `files/dkms.conf` still says `PACKAGE_VERSION="1.1.6"` (upstream
  inconsistency); the deb packaging uses `debian/changelog` (1.2.0), so
  the .deb/DKMS version is correct. Do not "fix" the dkms.conf version
  without also checking `debian/pinctrl-upboard.dkms` (`#MODULE_VERSION#`).
