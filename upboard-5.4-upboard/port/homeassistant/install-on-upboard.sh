#!/bin/sh
# Run ON the UP board itself (x86-64, Ubuntu 24.04 / kernel 6.8), NOT on the
# dev machine. Enables the 40-pin HAT header for Home Assistant by:
#   1. building/installing the DKMS pinctrl-upboard v1.2.0 driver (CHT01 patch)
#   2. installing the upboard-extras udev rules (copied from src/, verbatim)
#      plus the vendor 99-pwm.rules
#   3. creating gpio/leds/spi/i2c groups and adding the HA service user
#      (homeassistant) and $SUDO_USER to gpio,leds,spi,i2c,dialout
# Usage (copy the whole upboard-5.4-upboard/ tree to the board first):
#   sudo ./port/homeassistant/install-on-upboard.sh [--no-reboot]
set -eu

DO_REBOOT=1
for a in "$@"; do case "$a" in
  --no-reboot) DO_REBOOT=0;;
  *) echo "unknown arg: $a" >&2; exit 2;; esac; done

[ "$(id -u)" = 0 ] || { echo "run with sudo / as root" >&2; exit 1; }
case "$(uname -m)" in x86_64|amd64) ;; *) echo "WRONG HOST: this is $(uname -m), UP board is x86_64" >&2; exit 1;; esac
grep -qi 'ubuntu' /etc/os-release || { echo "expected Ubuntu 24.04; continuing anyway" >&2; }

HERE=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
KERNEL_DIR="$HERE/port/kernel/pinctrl-upboard"
PATCH="$HERE/port/kernel/patches/0001-cht01-dmi-match.patch"
TARGET_USER="${SUDO_USER:-$(whoami)}"
HA_USER="homeassistant"

# Sanity: CHT01 is the only board this port targets.
if [ -f /sys/class/dmi/id/board_name ]; then
  BOARD=$(cat /sys/class/dmi/id/board_name)
  [ "$BOARD" = "UP-CHT01" ] || echo "WARN: DMI board_name is '$BOARD' (expected UP-CHT01); CHT01 patch may not match" >&2
fi

echo "== 1/4 kernel headers + DKMS =="
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y dkms linux-headers-generic build-essential dh-dkms debhelper devscripts

echo "== 2/4 pinctrl-upboard v1.2.0 (DKMS, with CHT01 DMI patch) =="
[ -d "$KERNEL_DIR/.git" ] || { echo "missing $KERNEL_DIR (.git clone of up-division/pinctrl-upboard)" >&2; exit 1; }
# The patch is a generated artifact: regenerate it (creating patches/)
# if a fresh copy of the tree does not already have it.
if [ ! -f "$PATCH" ]; then
  command -v python3 >/dev/null || { echo "python3 needed to generate $PATCH" >&2; exit 1; }
  python3 "$HERE/port/kernel/make_cht01_patch.py"
fi
[ -f "$PATCH" ] || { echo "missing $PATCH" >&2; exit 1; }
# Apply the patch only if it is not already applied (idempotent re-runs).
if git -C "$KERNEL_DIR" apply --check "$PATCH" 2>/dev/null; then
  git -C "$KERNEL_DIR" apply "$PATCH"
  echo "applied $PATCH"
elif grep -q 'UP-CHT01' "$KERNEL_DIR/files/pinctrl-upboard.c"; then
  echo "CHT01 patch already applied"
else
  echo "ERROR: CHT01 patch neither applies nor is present" >&2; exit 1
fi
cd "$KERNEL_DIR"
debuild -i -us -uc
cd ..
# debuild drops the .deb in the parent dir of the source tree.
DEB=$(ls -t "$HERE"/port/kernel/pinctrl-upboard_*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "debuild did not produce a .deb" >&2; exit 1; }
dpkg -i "$DEB"

echo "== 3/4 udev rules (upboard-extras, verbatim) + 99-pwm.rules =="
mkdir -p /lib/udev/rules.d /etc/modules-load.d
for r in 99-gpio 99-i2c 99-leds 99-spi 99-ttyAMA0; do
  install -m 0644 "$HERE/src/upboard-extras/lib/udev/rules.d/$r.rules" "/lib/udev/rules.d/$r.rules"
done
install -m 0644 "$HERE/scripts/99-pwm.rules" /lib/udev/rules.d/99-pwm.rules
printf 'i2c-dev\n' > /etc/modules-load.d/i2c-dev.conf

echo "== 4/4 groups =="
for g in gpio leds spi i2c; do
  getent group "$g" >/dev/null || addgroup --system "$g"
done
for u in "$TARGET_USER" "$HA_USER"; do
  id "$u" >/dev/null 2>&1 || { echo "skip unknown user $u"; continue; }
  usermod -a -G gpio,leds,spi,i2c,dialout "$u" && echo "  $u -> gpio,leds,spi,i2c,dialout"
done
udevadm control --reload-rules || true

echo "== done =="
echo "Reboot, then check: uname -a (expect 6.8*), lsmod | grep upboard,"
echo "dmesg | grep 'compatible upboard id' (expect 0), and"
echo "sudo ./scripts/verify-hat.sh"
[ "$DO_REBOOT" = 1 ] && { echo "rebooting in 5s (Ctrl+C to stop)"; sleep 5; reboot; }
