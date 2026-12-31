"""Switch entities for the UP (CHT01) HAT GPIO / PWM / LED sysfs interfaces.

GPIO uses the legacy /sys/class/gpio export API provided by
pinctrl-upboard. PWM uses /sys/class/pwm/pwmchip0 (exported by the
vendor 99-pwm.rules udev rule). LEDs use /sys/class/leds/upboard:*.
All three are opened as the ``homeassistant`` user via the gpio / leds
groups created by port/homeassistant/install-on-upboard.sh.
"""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path

from homeassistant.components.switch import SwitchEntity
from homeassistant.config_entries import ConfigEntry
from homeassistant.core import HomeAssistant
from homeassistant.helpers.entity import DeviceInfo
from homeassistant.helpers.entity_platform import AddEntitiesCallback
from homeassistant.helpers.typing import ConfigType

from . import DOMAIN

_GPIO_DIR = Path("/sys/class/gpio")
_PWM_DIR = Path("/sys/class/pwm/pwmchip0")
_LEDS_DIR = Path("/sys/class/leds")


@dataclass(frozen=True)
class HatSwitch:
    """One HAT switch: a kind (gpio/pwm/led), an identifier and a label."""

    kind: str
    ident: str
    label: str
    extra: dict = field(default_factory=dict)


# The 40-pin header exposes 17 usable GPIO lines via the pinctrl-upboard
# rpi_mapping (see ../kernel/README.md). Defaults below are a starting
# set; edit to match the HAT you actually fitted.
_DEFAULT_SWITCHES: list[HatSwitch] = [
    HatSwitch("gpio", "17", "HAT GPIO 17"),
    HatSwitch("gpio", "22", "HAT GPIO 22"),
    HatSwitch("gpio", "23", "HAT GPIO 23"),
    HatSwitch("gpio", "24", "HAT GPIO 24"),
    HatSwitch("gpio", "25", "HAT GPIO 25"),
    HatSwitch("gpio", "26", "HAT GPIO 26"),
    HatSwitch("gpio", "27", "HAT GPIO 27"),
    HatSwitch("pwm", "0", "HAT PWM 0"),
    HatSwitch("pwm", "1", "HAT PWM 1"),
    HatSwitch("led", "upboard:green:power", "UP power LED"),
]


def _switches_from_config(entry: ConfigEntry | None, config: ConfigType) -> list[HatSwitch]:
    """Merge entry/config ``switches:`` lists over the defaults."""
    switches: list[HatSwitch] = list(_DEFAULT_SWITCHES)
    raw = ((entry.data or {}).get("switches") if entry else None) or (config or {}).get(DOMAIN, {}).get("switches")
    if isinstance(raw, list):
        parsed: list[HatSwitch] = []
        for item in raw:
            if isinstance(item, dict) and item.get("kind") in ("gpio", "pwm", "led") and item.get("ident"):
                parsed.append(HatSwitch(str(item["kind"]), str(item["ident"]), str(item.get("name") or f'HAT {item["kind"]} {item["ident"]}')))
        if parsed:
            switches = parsed
    return switches


async def async_setup_entry(
    hass: HomeAssistant,
    entry: ConfigEntry,
    async_add_entities: AddEntitiesCallback,
) -> None:
    """Create one switch per configured HAT pin."""
    entities = [
        UpboardHatSwitch(hass, entry, spec) for spec in _switches_from_config(entry, {})
    ]
    async_add_entities(entities)


async def async_setup_platform(
    hass: HomeAssistant,
    config: ConfigType,
    async_add_entities: AddEntitiesCallback,
    discovery_info: dict | None = None,
) -> bool:
    """Create switches from configuration.yaml (YAML setup path)."""
    if not config:
        return True
    async_add_entities(
        [UpboardHatSwitch(hass, None, spec) for spec in _switches_from_config(None, config)]
    )
    return True


class UpboardHatSwitch(SwitchEntity):
    """A GPIO, PWM or LED switch backed by a sysfs file."""

    _attr_has_entity_name = True

    def __init__(self, hass: HomeAssistant, entry: ConfigEntry, spec: HatSwitch) -> None:
        self._hass = hass
        self._entry = entry
        self._spec = spec
        self._attr_unique_id = f"{DOMAIN}_{spec.kind}_{spec.ident}"
        self._attr_name = spec.label
        self._attr_device_info = DeviceInfo(
            identifiers={(DOMAIN, "UP-CHT01")},
            manufacturer="AAEON",
            model="UP (CHT01)",
            name="UP HAT",
        )
        self._state: bool | None = None

    # -- sysfs helpers -----------------------------------------------------

    @staticmethod
    def _write(path: Path, value: str) -> None:
        path.write_text(value)

    def _gpio_path(self) -> Path:
        return _GPIO_DIR / f"gpio{self._spec.ident}"

    def _gpio_export(self) -> None:
        if not self._gpio_path().exists():
            self._write(_GPIO_DIR / "export", self._spec.ident)

    # -- state -------------------------------------------------------------

    async def async_update(self) -> None:
        """Read the current sysfs state (called by HA's polling)."""
        try:
            if self._spec.kind == "gpio":
                self._gpio_export()
                self._state = (self._gpio_path() / "value").read_text().strip() == "1"
            elif self._spec.kind == "pwm":
                chip = _PWM_DIR / f"pwm{self._spec.ident}"
                self._state = (chip / "enable").read_text().strip() == "1"
            elif self._spec.kind == "led":
                self._state = (_LEDS_DIR / self._spec.ident / "brightness").read_text().strip() != "0"
        except OSError:
            self._state = None

    @property
    def is_on(self) -> bool | None:
        return self._state

    @property
    def available(self) -> bool:
        """Available only if the backing sysfs tree exists (driver loaded)."""
        if self._spec.kind == "gpio":
            return _GPIO_DIR.is_dir()
        if self._spec.kind == "pwm":
            return _PWM_DIR.is_dir()
        return _LEDS_DIR.is_dir()

    # -- actions -----------------------------------------------------------

    async def async_turn_on(self, **kwargs) -> None:
        if self._spec.kind == "gpio":
            self._gpio_export()
            self._write(self._gpio_path() / "direction", "out")
            self._write(self._gpio_path() / "value", "1")
        elif self._spec.kind == "pwm":
            chip = _PWM_DIR / f"pwm{self._spec.ident}"
            if not chip.exists():
                self._write(_PWM_DIR / "export", self._spec.ident)
            self._write(chip / "enable", "1")
        elif self._spec.kind == "led":
            led = _LEDS_DIR / self._spec.ident
            max_b = int((led / "max_brightness").read_text().strip() or "1")
            self._write(led / "brightness", str(max_b))
        self._state = True

    async def async_turn_off(self, **kwargs) -> None:
        if self._spec.kind == "gpio":
            self._gpio_export()
            self._write(self._gpio_path() / "direction", "out")
            self._write(self._gpio_path() / "value", "0")
        elif self._spec.kind == "pwm":
            chip = _PWM_DIR / f"pwm{self._spec.ident}"
            if chip.exists():
                self._write(chip / "enable", "0")
        elif self._spec.kind == "led":
            self._write(_LEDS_DIR / self._spec.ident / "brightness", "0")
        self._state = False
