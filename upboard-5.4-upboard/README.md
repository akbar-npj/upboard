# UP board (4GB / 32GB eMMC, Z8350) — HAT enablement for Home Assistant

## TL;DR — current-kernel port (Ubuntu 24.04 / 6.8) lives in `port/`

The port to a current kernel + Home Assistant is in `port/` (see
`port/kernel/README.md` and `port/homeassistant/README.md`): AAEON's
DKMS `pinctrl-upboard` **v1.2.0** plus a one-entry CHT01 DMI patch, and
a small `upboard_hat` Home Assistant integration. Verify it here with
`python3 port/homeassistant/test/check_config.py`.

The vendor 5.4 path below still works and is kept as the fallback.

## TL;DR — no driver porting is needed (vendor 5.4 path)

Your board is the original **UP (CHT01, Intel Atom x5-Z8350 / Cherry Trail)**:
4GB DDR3L, 32GB eMMC, 40-pin HAT header. The HAT drivers already exist in
AAEON's pre-built Ubuntu kernel `5.4.0-1.0~upboard5`:

| Function | Driver (already in the kernel) | Device |
|---|---|---|
| Pin mux / GPIO | `pinctrl-cherryview` (`CONFIG_PINCTRL_CHERRYVIEW=y`) | `/sys/class/gpio` |
| I2C | `i2c-designware` (`CONFIG_I2C_DESIGNWARE_PCI=m`) | `/dev/i2c-1` (HAT pins 3/5) |
| SPI | `spi-pxa2xx` | `/dev/spi1.0`, `/dev/spi1.1` |
| UART | `8250_dw` (`CONFIG_SERIAL_8250_DW=m`) | `/dev/ttyS5` |
| PWM | `pwm-lpss` | `/sys/class/pwm/pwmchip0` |
| LEDs | `upboard` LED class | `/sys/class/leds/upboard:*` |

"Enabling HAT" is therefore **(1) install that kernel, (2) install
`upboard-extras` (udev rules), (3) put the user in `gpio/leds/spi/i2c/dialout`**.
Porting a driver only becomes necessary if you move to a newer kernel than
5.4 — do not do that for a Home Assistant host: there is no supported
newer UP kernel in the PPA, and the Cherry Trail pinctrl/SPI/I2C ACPI
overrides are only wired into the 5.4 vendor build.

> **Important:** everything below runs **on the UP board** (x86-64, Ubuntu
> 20.04/focal), not on the machine this folder was created on (Fedora Asahi,
> ARM64). The `.deb`/source files in `debs/` are amd64 Ubuntu packages.

## What's in this folder (downloaded 2026-12-31, checksums verified)

```
debs/  linux-hwe-5.4_5.4.0-1.0~upboard5.tar.gz      kernel source (5.4.65), SHA256 ba591ec3…
       upboard-extras_0.1-3_all.deb                  udev rules for GPIO/I2C/SPI/LEDs/UART
       linux-{image,modules,modules-extra,headers}-5.4.0-1-generic_5.4.0-1.0~upboard5_*.deb
       linux-hwe-5.4-headers-5.4.0-1_…_all.deb
       linux-meta-hwe-5.4-upboard_5.4.0.1.5000~upboard2.tar.xz   (metapackage definitions)
src/   upboard-extras/   extracted source of upboard-extras 0.1-3 (the 5 .rules files)
       kernel/debian.master/config/amd64/  + drivers/  HAT-relevant driver sources only
scripts/ install-on-upboard.sh   (online via PPA, or --offline from debs/)
         verify-hat.sh           read-only post-reboot checks
         99-pwm.rules            vendor PWM udev rule (missing from upboard-extras)
```

All files came from the PPA `ppa:up-division/5.4-upboard` (focal, `pool/main`),
the same archive as https://launchpad.net/~up-division/+archive/ubuntu/5.4-upboard/+packages .
The wiki text names `5.4.0-1.0~upboard2` / `5.4.0-1` for the `.deb` files — that
revision is superseded; the current published build is **`5.4.0-1.0~upboard5`**
(kernel 5.4.65). The `linux-hwe-5.4/5.4.0-152.169~18.04.1` page you linked is
Canonical's upstream HWE kernel, **not** AAEON's — it lacks the UP pin
overrides, so do not install it.

## Install (on the UP board)

BIOS first (required for PWM, harmless otherwise):
`Main > CRB Setup > CRB Chipset > South Bridge > OS Selection = Intel Linux`.

Copy this folder to the board (USB stick / scp), then:

```sh
# with internet (simplest):
sudo ./scripts/install-on-upboard.sh
# without internet (uses debs/ in this folder):
sudo ./scripts/install-on-upboard.sh --offline
# only if the board hangs on shutdown/reboot with HSUART DMA:
sudo ./scripts/install-on-upboard.sh --with-dw-dmac-blacklist
```

This installs the vendor kernel + `upboard-extras`, adds `99-pwm.rules`,
creates the `gpio/leds/spi/i2c` groups and adds **your user and the
`homeassistant` service user** to `gpio,leds,spi,i2c,dialout`, then reboots.

After reboot:

```sh
uname -a                      # expect: 5.4.0-1-generic … ~upboard5
sudo ./scripts/verify-hat.sh  # I2C/SPI/UART/PWM/GPIO/LED presence + udev rules
```

Note: switching a pin from its function (e.g. I2C) to GPIO is **one-way until
reboot** with this pinctrl driver (vendor warning). Un-exported GPIOs keep
their last direction — set them to `in` before un-exporting.

## Using it from Home Assistant

Home Assistant itself has no "UP HAT" integration. The header works through
the normal Linux interfaces, which HA integrations already speak:

- **I2C sensors** (BMP280, BME280, …): use the `i2c` integration / a sensor
  integration pointed at bus 1. The `homeassistant` user needs the `i2c`
  group (the installer adds it). Test first: `sudo i2cdetect -y 1`.
- **UART** (e.g. `modbus`, `mqtt` over serial, GPS): `/dev/ttyS5`, 115200.
  Needs `dialout`. In HA: `uart:` / `serial:` config with `port: /dev/ttyS5`.
- **SPI** (MCP3008 etc.): HA has no generic SPI integration; use an ESPHome
  / custom component or read via a small helper. Test: `ls /dev/spi*`.
- **GPIO/PWM/LEDs**: no built-in HA integration for the legacy
  `/sys/class/gpio` API; use `shell_command`/REST or a custom integration.
  For PWM: write `period`/`duty_cycle`/`enable` under `/sys/class/pwm/pwmchip0`.

## If you do want to build the kernel yourself

Use the `debs/linux-hwe-5.4_5.4.0-1.0~upboard5.tar.gz` + `.dsc` here
(`dget`-equivalent), not a plain `linux-5.4` tarball: the UP overrides live
in the Ubuntu packaging (`debian.master/`, `debian/rules.d/`). A clean
rebuild of the `generic` flavour requires the full Ubuntu kernel build
toolchain (`kernel-wedge`, `debhelper`, …) — for a Home Assistant host,
installing the pre-built `.deb`s above is the supported path.

## Sources

- Hardware spec: up-community `docs/Hardware_Specification_UP.md`
- Install + HAT permissions: up-community `docs/Ubuntu_20.04.md`
  ("Enable the HAT functionality from userspace", "Install Ubuntu kernel 5.4.0")
- Pin behaviour / I2C / SPI / UART / PWM: `docs/How-to-use-the-peripherals-on-40-Pin-Header.md`
- Package archive: launchpad `~up-division/+archive/ubuntu/5.4-upboard` (PPA `ppa:up-division/5.4-upboard`)
