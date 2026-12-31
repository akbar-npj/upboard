"""UP (CHT01) 40-pin HAT support for Home Assistant.

Exposes the HAT's GPIO / PWM / LED sysfs interfaces as entities, for the
pinctrl-upboard DKMS driver on Ubuntu 24.04 (kernel 6.8). Home Assistant
core has no host-bus integration for x86, so this is a small userspace
bridge over /sys/class/gpio, /sys/class/pwm and /sys/class/leds.

This is a *userspace* integration: it must run as the ``homeassistant``
user, which the installer adds to the gpio, leds, spi, i2c and dialout
groups. Pin-mux changes (function <-> GPIO) are one-way until reboot.
"""

from __future__ import annotations

from homeassistant.config_entries import ConfigEntry
from homeassistant.const import Platform
from homeassistant.core import HomeAssistant
from homeassistant.helpers import device_registry as dr

DOMAIN = "upboard_hat"

PLATFORMS: tuple[Platform, ...] = (Platform.SWITCH,)


async def async_setup(hass: HomeAssistant, config: dict) -> bool:
    """Set up from configuration.yaml (no config entry required)."""
    hass.data.setdefault(DOMAIN, {})
    await hass.config_entries.async_forward_entry_setups(
        hass.config_entries.async_entries(DOMAIN), PLATFORMS
    )
    return True


async def async_setup_entry(hass: HomeAssistant, entry: ConfigEntry) -> bool:
    """Set up a config entry (created by the UI, or by config flow)."""
    hass.data.setdefault(DOMAIN, {})[entry.entry_id] = entry.data
    await hass.config_entries.async_forward_entry_setups(entry, PLATFORMS)
    return True


async def async_unload_entry(hass: HomeAssistant, entry: ConfigEntry) -> bool:
    unload_ok = await hass.config_entries.async_unload_platforms(entry, PLATFORMS)
    if unload_ok:
        hass.data[DOMAIN].pop(entry.entry_id, None)
    return unload_ok


def _register_device(hass: HomeAssistant, entry: ConfigEntry) -> None:
    """Attach entities to one UP board device."""
    registry = dr.async_get(hass)
    registry.async_get_or_create(
        config_entry_id=entry.entry_id,
        identifiers={(DOMAIN, "UP-CHT01")},
        manufacturer="AAEON",
        model="UP (CHT01)",
        name="UP HAT",
    )
