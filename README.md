# UP board (CHT01 / Atom x5-Z8350) — 40-pin HAT enablement for Home Assistant

[![License: GPL v2](https://img.shields.io/badge/License-GPL%20v2-blue.svg)](https://www.gnu.org/licenses/old-licenses/gpl-2.0.en.html)

This repo makes the **original UP board** (4GB, 32GB eMMC, Intel Atom x5-Z8350 / Cherry Trail) work with **Home Assistant** — giving Home Assistant software control over the 40-pin HAT header: GPIO, PWM, I2C, UART, SPI and the onboard LEDs.

It provides **two install paths** and documents the full **upstreaming plan** for getting the remaining gap into the Linux kernel.

---

## Quick start — which path should you use?

| Your OS / kernel | Path | One-liner |
|---|---|---|
| **Ubuntu 20.04** (original vendor kernel) | Vendor 5.4 — no driver porting needed | `sudo ./upboard-5.4-upboard/scripts/install-on-upboard.sh` |
| **Ubuntu 24.04** / kernel 6.8 (or any 6.8+ that is not yet mainline 6.18+ with CHT01 support) | Current-kernel DKMS port | `sudo ./upboard-5.4-upboard/port/homeassistant/install-on-upboard.sh` |
| **A future kernel 6.18+** with CHT01 in mainline | No port needed — only udev rules + groups | Scripts still help: `make_cht01_patch.py` is no longer needed |

> **Prefer the DKMS port** (`upboard-5.4-upboard/port/` path) if you are on Ubuntu 24.04 or later. The vendor 5.4 path is the fallback for systems that must stay on the original firmware.

---

## Architecture

The UP board's 40-pin HAT is a combination of **SoC-integrated controllers** (Cherryview pinctrl, DesignWare I2C, pxa2xx SPI, 8250_dw UART, pwm-lpss) and an **FPGA** that connects them to the physical header pins. The FPGA is managed by `upboard-fpga`, `leds-upboard` and the HAT-specific `pinctrl-upboard` / `pwm-upboard` / `spi-pxa2xx-up` drivers.

```
┌─────────────────────────────────────────────┐
│                 UP board (CHT01)             │
│  Intel Atom x5-Z8350 / Cherry Trail          │
│                                              │
│  ┌──────────────────────────────────────┐   │
│  │ SoC (upstream kernel drivers)        │   │
│  │  pinctrl-cherryview  (GPIO)          │   │
│  │  i2c-designware-pci  (I2C buses)     │   │
│  │  spi-pxa2xx          (SPI controller)│   │
│  │  8250_dw             (UART)          │   │
│  │  pwm-lpss-pci        (SoC PWM)       │   │
│  └──────────┬───────────────────────────┘   │
│             │                                │
│  ┌──────────▼───────────────────────────┐   │
│  │ FPGA (DKMS / out-of-tree)            │   │
│  │  upboard-fpga   — ACPI AANT0F04      │   │
│  │  leds-upboard   — board LEDs         │   │
│  │  pinctrl-upboard — HAT mux / GPIO    │   │
│  │  pwm-upboard     — HAT PWM           │   │
│  │  spi-pxa2xx-up   — HAT SPI + ACPI    │   │
│  │  upboard-ec      — embedded control  │   │
│  └──────────────────────────────────────┘   │
│                                              │
│  ┌──────────────────────────────────────┐   │
│  │ 40-pin HAT header                    │   │
│  │ GPIO 17-27, I2C-1, SPI1, UART/ttyS5 │   │
│  │ PWM 0-1, LEDs (power, wifi, user)   │   │
│  └──────────────────────────────────────┘   │
└─────────────────────────────────────────────┘
```

**The SoC drivers are upstream in every modern kernel** and need no vendor code. The FPGA/HAT drivers come from AAEON's public [pinctrl-upboard](https://github.com/up-division/pinctrl-upboard) repo, which is already **partly upstream** (FPGA + LED in Linux 6.14, pinctrl in Linux 6.18 — but only for UP Squared, not the original UP CHT01).

---

## What's in this repo

```
upboard-5.4-upboard/
├── README.md                  ← (detailed fallback doc — start here instead)
├── scripts/
│   ├── install-on-upboard.sh   ← vendor 5.4 kernel + udev installer (for Ubuntu 20.04)
│   ├── verify-hat.sh           ← read-only post-reboot checks (both paths)
│   └── 99-pwm.rules            ← vendor PWM udev rule (missing from upboard-extras)
├── src/
│   ├── upboard-extras/         ← extracted udev rules (5 files) + deb packaging
│   └── kernel/                 ← HAT-relevant kernel packaging from vendor tarball
├── port/
│   ├── README.md               ← TL;DR for the current-kernel port
│   ├── UPSTREAMING.md          ← open-source finding + upstreaming procedure
│   ├── kernel/
│   │   ├── README.md           ← DKMS build + CHT01 DMI gap explanation
│   │   ├── make_cht01_patch.py ← generates the CHT01 DMI patch (run automatically)
│   │   ├── patches/
│   │   │   └── 0001-cht01-dmi-match.patch  ← adds UP-CHT01 to v1.2.0 DMI table
│   │   └── pinctrl-upboard/    ← git clone of up-division/pinctrl-upboard v1.2.0
│   │                            (not tracked in git — fetch it yourself)
│   └── homeassistant/
│       ├── README.md           ← HA-side plan and device table
│       ├── install-on-upboard.sh  ← DKMS build + udev + groups + HA user (one pass)
│       ├── config/
│       │   └── configuration.yaml.snippet
│       └── custom_components/
│           └── upboard_hat/    ← HA integration: GPIO/PWM/LED sysfs entities
│               ├── __init__.py
│               ├── switch.py
│               ├── manifest.json
│               └── test/
│                   └── check_config.py  ← 30 offline checks
└── docs/                       ← (for pinout diagrams, datasheets etc.)
```

> **Note:** `debs/` (the vendor kernel .deb files, ~241 MB) and `upboard-5.4-upboard/port/kernel/pinctrl-upboard/.git` (the upstream DKMS repo) are **not tracked in git**. They are large or easily re-fetched. The installer scripts fetch or build them on the board.

---

## The two install paths

### Path 1 — Vendor 5.4 kernel (Ubuntu 20.04, fallback)

The vendor pre-built kernel `5.4.0-1.0~upboard5` already contains all HAT drivers. Installing it is the simplest option if you are on Ubuntu 20.04.

```sh
cd upboard-5.4-upboard

# BIOS: Main > CRB Setup > CRB Chipset > South Bridge > OS Selection = Intel Linux

# With internet:
sudo ./scripts/install-on-upboard.sh

# Without internet (debs/ downloaded separately):
sudo ./scripts/install-on-upboard.sh --offline

# If system hangs on reboot with HSUART DMA:
sudo ./scripts/install-on-upboard.sh --with-dw-dmac-blacklist
```

After reboot:

```sh
uname -a                      # expect: 5.4.0-1-generic … ~upboard5
sudo ./upboard-5.4-upboard/scripts/verify-hat.sh  # I2C/SPI/UART/PWM/GPIO/LED presence
```

### Path 2 — DKMS port for current kernels (Ubuntu 24.04 / 6.8+, recommended)

The DKMS port builds AAEON's `pinctrl-upboard` **v1.2.0** from source against the running kernel and applies a small **CHT01 DMI patch** so the driver correctly identifies the original UP board.

**The CHT01 gap:** `pinctrl-upboard` has the pin mapping for the original UP (CHT01, Cherry Trail) built in, but no DMI table entry to match the board on boot. Without it, the driver falls through to the wrong mode. The patch adds:

```c
{
    .ident = STR_ID(BOARD_UP_CHT01),
    .matches = {
        DMI_EXACT_MATCH(DMI_SYS_VENDOR, "AAEON"),
        DMI_EXACT_MATCH(DMI_BOARD_NAME, "UP-CHT01"),
    },
},
```

**The patch is a generated artifact** — `upboard-5.4-upboard/port/kernel/make_cht01_patch.py` creates it deterministically. The installer (`upboard-5.4-upboard/port/homeassistant/install-on-upboard.sh`) regenerates it automatically if missing, so a fresh clone always works.

```sh
cd upboard-5.4-upboard

# On the board (Ubuntu 24.04):
sudo ./port/homeassistant/install-on-upboard.sh
```

This one command:

1. Installs `dkms`, `linux-headers-generic`, build toolchain
2. Applies the CHT01 DMI patch and builds the DKMS .deb from `port/kernel/pinctrl-upboard/`
3. Installs the `upboard-extras` udev rules (5 rules) + the vendor `99-pwm.rules`
4. Creates `gpio`, `leds`, `spi`, `i2c` groups
5. Adds the current user and the `homeassistant` system user to `gpio`, `leds`, `spi`, `i2c`, `dialout`
6. Loads `i2c-dev` module on boot

After reboot:

```sh
uname -a                         # expect: 6.8.x
lsmod | grep -E 'upboard|pinctrl_upboard|spi_pxa2xx_up|pwm_upboard'
dmesg | grep 'compatible upboard id'   # expect: compatible upboard id 0
cat /sys/class/dmi/id/board_name       # expect: UP-CHT01
```

> **Prerequisite:** clone the DKMS tree first:
> ```sh
> cd upboard-5.4-upboard/port/kernel
> git clone https://github.com/up-division/pinctrl-upboard.git && cd pinctrl-upboard && git checkout v1.2.0
> ```
> Or copy it from a USB stick — it is not tracked in this repo.

---

## Home Assistant integration

Home Assistant has **no native local GPIO/I2C/SPI integration for x86 hosts** (ADR-0019 removed host-bus integrations). The header works through standard Linux interfaces, which HA integrations already speak.

| Bus | Device | HA path | Needs group |
|---|---|---|---|
| **UART** (pins 14/15) | `/dev/ttyS5` | `uart:` / `serial:` (Modbus, GPS, serial sensor) | `dialout` |
| **I2C** (pins 3/5, 1/13) | `/dev/i2c-1`, `/dev/i2c-2` | Any I2C sensor integration — point at bus 1 | `i2c` |
| **SPI** (pins 19–26) | `/dev/spi1.0`, `/dev/spi1.1` | No core HA integration — use ESPHome bridge or helper scripts | `spi` |
| **GPIO** | `/sys/class/gpio` | `upboard_hat` custom component (switch entities) | `gpio` |
| **PWM** | `/sys/class/pwm/pwmchip0` | `upboard_hat` custom component | `gpio` |
| **LEDs** | `/sys/class/leds/upboard:*` | `upboard_hat` custom component | `leds` |

### Custom component: `upboard_hat`

A minimal HA integration (`upboard-5.4-upboard/port/homeassistant/custom_components/upboard_hat/`) exposes HAT GPIO/PWM/LED lines as HA switch entities via the legacy sysfs API. Supports both **config entry** (UI) and **YAML** setup.

Copy it into the HA config directory:

```sh
cp -r upboard-5.4-upboard/port/homeassistant/custom_components/upboard_hat /home/homeassistant/.homeassistant/custom_components/
```

Then restart Home Assistant. The HAT switches appear as `switch.upboard_hat_gpio_17`, `switch.upboard_hat_pwm_0`, etc.

See `upboard-5.4-upboard/port/homeassistant/config/configuration.yaml.snippet` for a complete example.

> **Warning:** Pin-mux changes (function ↔ GPIO) are **one-way until reboot** with this pinctrl driver. Plan your pin assignments at boot time.

---

## Open-source finding

The HAT driver is **fully open source, GPL-2.0** — every `.c` / `.h` file carries an SPDX `GPL-2.0-only` (or `-or-later`) licence tag. The source is published on GitHub at [up-division/pinctrl-upboard](https://github.com/up-division/pinctrl-upboard) and maintained by AAEON and Bootlin.

**Upstream status:**

| Piece | Status |
|---|---|
| `upboard-fpga` (MFD) + `leds-upboard` | **In mainline Linux 6.14** |
| `pinctrl-upboard` (HAT pin controller) | **In mainline Linux 6.18** — but **only for UP Squared** (`UP-APL01`) |
| Original UP CHT01 pin mapping | **DKMS only** — the remaining gap |
| `pwm-upboard` / `pwm-lpss*` | DKMS only |
| `spi-pxa2xx-up` | DKMS only |

**What this means:** On a 6.18+ kernel the FPGA/LED half is upstream, but the 40-pin header still needs the DKMS driver for the original UP board — because the in-tree `pinctrl-upboard` has no CHT01 DMI entry or pin mapping.

### Upstreaming plan

The full procedure to get CHT01 into mainline is in [`upboard-5.4-upboard/port/UPSTREAMING.md`](upboard-5.4-upboard/port/UPSTREAMING.md). In short:

1. **Fork a 6.18+ kernel tree**
2. **Port the CHT01 tables** from `files/pinctrl-upboard.c` (pin descriptors, DMI entry, alt-function handling) into the in-tree `drivers/pinctrl/intel/pinctrl-upboard.c`
3. **Test on hardware** — boot the upstream kernel on the UP board, verify all device nodes
4. **Submit** to the kernel mailing list with Bootlin and AAEON on Cc

Until then, the DKMS driver is the only CHT01 path on any kernel.

---

## Verification

### Verified offline (on any machine)

| Check | How | Status |
|---|---|---|
| SPDX GPL-2.0 licence on all source files | Grep | ✅ 18/18 files |
| DKMS manifest matches modules | `files/dkms.conf` | ✅ 9 modules |
| `AANT0F04` (original UP) FPGA binding | `files/upboard-fpga.c` line 310 | ✅ Present |
| CHT01 DMI patch applies cleanly to pristine v1.2.0 | `git apply --check` | ✅ Exit 0 |
| `make_cht01_patch.py` regenerates patch + folder | Run script | ✅ Creates `patches/` directory if missing |
| HA manifest.json is valid JSON with required fields | `check_config.py` | ✅ 30 checks pass |
| `configuration.yaml.snippet` parses as valid YAML | `check_config.py` | ✅ |
| `install-on-upboard.sh` (port) passes `sh -n` | `check_config.py` | ✅ |
| Python sources compile | `py_compile` | ✅ |
| No `eval()` / `exec()` in HA component | Grep | ✅ |

```sh
# Run all offline checks:
python3 upboard-5.4-upboard/port/homeassistant/test/check_config.py
```

### Needs the physical UP board (not verifiable here)

- DKMS module compilation against real 6.8 kernel headers
- Module loading on boot (`lsmod`, `dmesg`)
- `/dev/i2c-1`, `/dev/ttyS5`, `/dev/spi1.0` device node creation
- `AANT0F04` ACPI binding on hardware
- Home Assistant opening the sysfs device nodes
- Real HAT sensor communication (I2C/SPI/UART)

This repo was developed on Fedora Asahi Remix (ARM64) — the UP board is x86-64. See `upboard-5.4-upboard/scripts/verify-hat.sh` for the post-reboot checklist to run on the board.

---

## Licence

The **kernel driver source** in this repo's references (`pinctrl-upboard/files/*`) is licensed under **GPL-2.0-only** (two files carry GPL-2.0-or-later for `spi-pxa2xx` headers). See the individual SPDX tags in each file.

The **scripts**, **HA component**, **documentation** and **patch generator** in this repo are also **GPL-2.0** unless otherwise noted, following the kernel convention.

---

## Further reading

| Document | What it covers |
|---|---|
| [`upboard-5.4-upboard/port/UPSTREAMING.md`](upboard-5.4-upboard/port/UPSTREAMING.md) | Open-source evidence, upstream status table, procedure A (mainline kernel) and procedure B (HA side). |
| [`upboard-5.4-upboard/port/kernel/README.md`](upboard-5.4-upboard/port/kernel/README.md) | DKMS build instructions, CHT01 DMI gap analysis, what is not ported. |
| [`upboard-5.4-upboard/port/homeassistant/README.md`](upboard-5.4-upboard/port/homeassistant/README.md) | HA-side plan, per-bus device/permission table, installer steps, ADR-0019. |
| [`upboard-5.4-upboard/port/homeassistant/test/check_config.py`](upboard-5.4-upboard/port/homeassistant/test/check_config.py) | Run offline verification (30 checks, no board needed). |
| [`upboard-5.4-upboard/scripts/verify-hat.sh`](upboard-5.4-upboard/scripts/verify-hat.sh) | Post-reboot checklist for the board. |
| [pinctrl-upboard v1.2.0](https://github.com/up-division/pinctrl-upboard/tree/v1.2.0) | Upstream DKMS repo by AAEON + Bootlin. |
| [UP community docs](https://github.com/akbar-npj/up-community) | Hardware spec, pinout, Ubuntu 20.04 setup, peripheral how-tos. |
| [PPA: 5.4-upboard](https://launchpad.net/~up-division/+archive/ubuntu/5.4-upboard) | Vendor kernel 5.4 package archive. |