#!/bin/sh
# Run ON the UP board itself (x86-64, Ubuntu 20.04), NOT on the dev machine.
# Enables the 40-pin HAT header (GPIO / I2C / SPI / UART / PWM / LEDs) by
# installing AAEON's pre-built 5.4.0-1.0~upboard5 kernel + upboard-extras.
# No driver porting is needed: Cherryview pinctrl, pxa2xx SPI, DesignWare
# I2C and 8250_dw UART are already in that kernel (see README.md).
#
# Usage (copy this whole folder to the board, e.g. USB stick):
#   sudo ./scripts/install-on-upboard.sh [--offline] [--no-reboot] [--with-dw-dmac-blacklist]
#   --offline   use ../debs/*.deb instead of the PPA (no internet needed)
#   --no-reboot do not reboot at the end
set -eu

OFFLINE=0; DO_REBOOT=1; BLACKLIST_DW_DMAC=0
for a in "$@"; do case "$a" in
  --offline) OFFLINE=1;; --no-reboot) DO_REBOOT=0;;
  --with-dw-dmac-blacklist) BLACKLIST_DW_DMAC=1;;
  *) echo "unknown arg: $a" >&2; exit 2;; esac; done

[ "$(id -u)" = 0 ] || { echo "run with sudo / as root" >&2; exit 1; }
case "$(uname -m)" in x86_64|amd64) ;; *) echo "WRONG HOST: this is $(uname -m), UP board is x86_64" >&2; exit 1;; esac
grep -qi 'ubuntu' /etc/os-release || { echo "expected Ubuntu (tested 20.04/focal); continuing anyway" >&2; }

HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DEBDIR="$HERE/debs"
TARGET_USER="${SUDO_USER:-$(whoami)}"
HA_USER="homeassistant"   # user Home Assistant runs as (systemd service)

echo "== 1/5 kernel 5.4.0-1.0~upboard5 =="
if [ "$OFFLINE" = 1 ]; then
  ls "$DEBDIR"/linux-{image-unsigned-5.4.0-1-generic,modules-5.4.0-1-generic,modules-extra-5.4.0-1-generic,hwe-5.4-headers-5.4.0-1,headers-5.4.0-1-generic}_*_amd64.deb "$DEBDIR"/linux-hwe-5.4-headers-5.4.0-1_*_all.deb >/dev/null \
    || { echo "offline .debs missing in $DEBDIR" >&2; exit 1; }
  dpkg -i "$DEBDIR"/linux-hwe-5.4-headers-5.4.0-1_*_all.deb \
          "$DEBDIR"/linux-headers-5.4.0-1-generic_*_amd64.deb \
          "$DEBDIR"/linux-modules-5.4.0-1-generic_*_amd64.deb \
          "$DEBDIR"/linux-modules-extra-5.4.0-1-generic_*_amd64.deb \
          "$DEBDIR"/linux-image-unsigned-5.4.0-1-generic_*_amd64.deb
else
  add-apt-repository -y ppa:up-division/5.4-upboard
  apt-get update
  # answer "No" (do not abort) if prompted to remove generic kernels
  DEBIAN_FRONTEND=noninteractive apt-get install -y \
    linux-generic-hwe-18.04-5.4-upboard upboard-extras
  apt-get autoremove --purge -y 'linux-.*generic' || true
  apt-get dist-upgrade -y || true
fi

echo "== 2/5 upboard-extras (udev rules: gpio/i2c/leds/spi/ttyS) =="
if [ "$OFFLINE" = 1 ]; then dpkg -i "$DEBDIR"/upboard-extras_0.1-3_all.deb; fi
# 99-pwm.rules is NOT shipped in upboard-extras; add the vendor rule.
install -m 0644 "$HERE/scripts/99-pwm.rules" /lib/udev/rules.d/99-pwm.rules
# load i2c-dev so /dev/i2c-* appear (also done by upboard-extras)
printf 'i2c-dev\n' > /etc/modules-load.d/i2c-dev.conf
if [ "$BLACKLIST_DW_DMAC" = 1 ]; then
  # only for UP Board hang-on-reboot with HSUART DMA (Ubuntu_20.04.md)
  printf 'blacklist dw_dmac_core\ninstall dw_dmac /bin/true\ninstall dw_dmac_core /bin/true\n' \
    > /etc/modprobe.d/blacklist-dw-dmac.conf
  update-initramfs -u || true
fi

echo "== 3/5 groups =="
for g in gpio leds spi i2c; do
  getent group "$g" >/dev/null || addgroup --system "$g"
done
for u in "$TARGET_USER" "$HA_USER"; do
  id "$u" >/dev/null 2>&1 || { echo "skip unknown user $u"; continue; }
  usermod -a -G gpio,leds,spi,i2c,dialout "$u" && echo "  $u -> gpio,leds,spi,i2c,dialout"
done

echo "== 4/5 grub =="
update-grub

echo "== 5/5 done =="
echo "Reboot, then: uname -a   (expect 5.4.0-1-generic ...~upboard5)"
echo "             ./scripts/verify-hat.sh"
[ "$DO_REBOOT" = 1 ] && { echo "rebooting in 5s (Ctrl+C to stop)"; sleep 5; reboot; }
