# Home Assistant side: UP (CHT01) HAT on Ubuntu 24.04 / kernel 6.8

Home Assistant has **no native local GPIO/I2C/SPI integration** for x86
hosts (ADR-0019 removed host-bus integrations; the core I2C integration is
SBC-only). What works on a full Ubuntu install — where HA runs as a
systemd service with real access to `/dev` and `/sys` — is the standard
Linux userspace surface. This port therefore does the OS plumbing, not a
new HA integration:

1. `install-on-upboard.sh` — DKMS driver (see `../kernel/`), udev rules,
   groups, `homeassistant` user membership.
2. `config/configuration.yaml.snippet` — `uart:` / `serial:` examples
   (UART, `/dev/ttyS5`), an `i2c` sensor example and a `shell_command`
   GPIO/PWM helper.
3. `custom_components/upboard_hat/` — a minimal HA integration that exposes
   the HAT **PWM** and **GPIO** sysfs interfaces as HA entities
   (switch + light-like number), since HA core has nothing for the
   legacy `/sys/class/gpio` and `/sys/class/pwm` APIs.
4. `test/check_config.py` — validates the YAML + integration manifest here,
   without needing a board.

## Install on the board

```sh
cd port/homeassistant
sudo ./install-on-upboard.sh            # DKMS build + udev + groups + HA user
```

Then copy the HA bits into the Home Assistant config directory
(`/home/homeassistant/.homeassistant` for a native install, or
`$CONFIG` for HA Core in Docker on the board — in Docker, bind-mount
`/dev` and `/sys` and pass `--device` for the UART; the host-side
installer must still be run on the host):

```sh
cp -r custom_components/upboard_hat "$CONFIG/custom_components/"
cp config/configuration.yaml.snippet "$CONFIG/configuration.yaml.snippet"   # merge by hand
```

Restart Home Assistant. UART/I2C come up via their normal integrations;
PWM/GPIO appear as `switch.upboard_hat_pwm*` and `switch.upboard_hat_gpio*`.

## What each bus needs

| Bus | Device | HA path | Permission |
|---|---|---|---|
| UART (HAT pins 14/15) | `/dev/ttyS5` | `uart:` / `serial:` (e.g. `modbus`, GPS, `serial` sensor) | `dialout` |
| I2C (pins 3/5, 1/13) | `/dev/i2c-1` (HAT), `/dev/i2c-2` | sensor integration on the bus, or `i2c` in HA YAML | `i2c` |
| SPI (pins 19–26) | `/dev/spi1.0`, `/dev/spi1.1` | no core integration — `upboard_hat` exposes SPI only via the `spi` group for helper scripts; use an ESP32/ESPHome bridge for MCP3008 etc. | `spi` |
| GPIO | `/sys/class/gpio` (via `pinctrl-upboard`) | `upboard_hat` switch entities; `gpio` group | `gpio` |
| PWM | `/sys/class/pwm/pwmchip0` | `upboard_hat` switch entities; `gpio` group | `gpio` |
| LEDs | `/sys/class/leds/upboard:*` | `upboard_hat` switch entities; `leds` group | `leds` |

## Pin-mux warning

Switching a pin between a function (I2C/UART/SPI/PWM) and GPIO is
**one-way until reboot** with this pinctrl driver. Choose the pin function
at boot (by what the driver/ACPI exposes), and do not try to re-mux a pin
from userspace after the bus device has been claimed.

## Verification (this machine, no board)

```sh
python3 port/homeassistant/test/check_config.py
sh -n port/homeassistant/install-on-upboard.sh
```

Both pass on the dev machine. What they cannot check: that the DKMS
modules build against a real 6.8 header tree, that `AANT0F04` binds on
hardware, that `/dev/ttyS5` / `/dev/i2c-1` appear, or that HA can open
them — all need the physical UP board.
