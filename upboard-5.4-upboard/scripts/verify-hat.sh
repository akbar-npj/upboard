#!/bin/sh
# Run ON the UP board after install-on-upboard.sh + reboot. Read-only checks.
echo "kernel: $(uname -a)"
grep -qi '5.4.0-1-generic.*upboard' "$(uname -v)" 2>/dev/null && echo "OK: vendor 5.4 kernel" || echo "WARN: not the vendor 5.4.0-1 kernel (uname -v: $(uname -v))"
echo
echo "udev rules:"; ls -l /lib/udev/rules.d/99-{gpio,i2c,leds,spi,pwm,ttyAMA0}.rules 2>&1
echo "groups: $(id -nG)"
echo
echo "I2C: $(ls -d /dev/i2c-* 2>/dev/null | tr '\n' ' ')"
command -v i2cdetect >/dev/null && { echo "i2cdetect -y 1 (HAT pins 3/5):"; i2cdetect -y 1 2>&1 | head -8; }
echo "SPI: $(ls /dev/spi* 2>/dev/null | tr '\n' ' ')"
echo "UART: /dev/ttyS5 (HAT) -> $(ls -l /dev/ttyS5 2>&1)"
echo "PWM: $(ls -d /sys/class/pwm/pwmchip* 2>/dev/null | tr '\n' ' ')  (BIOS: CRB Setup > OS Selection = Intel Linux)"
echo "GPIO: export node -> $(ls -l /sys/class/gpio/export 2>&1)   chips: $(ls -d /sys/class/gpio/gpiochip* 2>/dev/null | tr '\n' ' ')"
echo "LEDs: $(ls -d /sys/class/leds/upboard* 2>/dev/null | tr '\n' ' ')"
echo
echo "pinctrl driver:"; lsmod | grep -E 'pinctrl_cherryview|pinctrl_baytrail|spi_pxa2xx|i2c_designware|8250_dw' || echo "  (check: dmesg | grep -i pinctrl)"
