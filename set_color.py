"""
Directly set the RGB color of the Lian Li Universal Screen 8.8" LED ring,
bypassing L-Connect 3 entirely.

Protocol reverse-engineered by the sgtaziz/lian-li-linux project (MIT license):
https://github.com/sgtaziz/lian-li-linux
See crates/lianli-devices/src/winusb_led.rs and universal_screen.rs.

Device: Universal Screen 8.8" LED ring
  VID = 0x0416, PID = 0x8050
  60 LEDs, sent as fixed 64-byte bulk-OUT packets:
    byte[0]     = 0x11 (CMD_SET_LEDS)
    byte[1]     = LED offset within the ring (0, 20, 40, ...)
    byte[4..63] = up to 20 LEDs x 3 bytes RGB

NOTE: the screen's on-screen image/theme content is a SEPARATE USB device
(VID 0x1CBE / PID 0xA088) that uses an encrypted (DES-CBC) protocol. This
script does not touch that device -- it only fixes the ring lighting color,
which is what resets after boot/sleep.
"""

import argparse
import os
import sys

import usb.backend.libusb1
import usb.core
import usb.util

VID = 0x0416
PID = 0x8050
LED_COUNT = 60
LEDS_PER_CHUNK = 20
PACKET_SIZE = 64
CMD_SET_LEDS = 0x11


def _find_backend():
    """Locate a libusb-1.0 backend.

    Tries the system-wide lookup first (covers machines with libusb already
    installed, e.g. via Zadig). Falls back to a libusb-1.0.dll placed next to
    this script/frozen exe, then to the DLL bundled by the `libusb` PyPI
    package (installed via requirements.txt / the uv venv), so this works
    out of the box without a manual driver-binary download.
    """
    backend = usb.backend.libusb1.get_backend()
    if backend is not None:
        return backend

    base_dir = getattr(sys, "_MEIPASS", os.path.dirname(os.path.abspath(__file__)))
    candidates = [os.path.join(base_dir, "libusb-1.0.dll")]
    try:
        import libusb

        candidates.append(libusb.dll._name)
    except ImportError:
        pass

    for path in candidates:
        if path and os.path.isfile(path):
            backend = usb.backend.libusb1.get_backend(find_library=lambda x: path)
            if backend is not None:
                return backend
    return None


def set_color(r: int, g: int, b: int) -> None:
    backend = _find_backend()
    if backend is None:
        raise RuntimeError(
            "No libusb backend found. `uv pip install libusb` (dev) or place "
            "libusb-1.0.dll next to this script/exe."
        )

    dev = usb.core.find(idVendor=VID, idProduct=PID, backend=backend)
    if dev is None:
        raise RuntimeError(
            f"Universal Screen LED ring not found (VID {VID:#06x} / PID {PID:#06x}). "
            "Is it plugged in? Is another process (L-Connect 3) holding it open?"
        )

    dev.set_configuration()
    cfg = dev.get_active_configuration()
    intf = cfg[(0, 0)]
    ep_out = usb.util.find_descriptor(
        intf,
        custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress)
        == usb.util.ENDPOINT_OUT,
    )
    if ep_out is None:
        raise RuntimeError("Could not find an OUT endpoint on the device.")

    chunks = -(-LED_COUNT // LEDS_PER_CHUNK)  # ceil division
    for c in range(chunks):
        packet = bytearray(PACKET_SIZE)
        packet[0] = CMD_SET_LEDS
        packet[1] = c * LEDS_PER_CHUNK
        start, end = c * LEDS_PER_CHUNK, min((c + 1) * LEDS_PER_CHUNK, LED_COUNT)
        for i in range(end - start):
            off = 4 + i * 3
            packet[off], packet[off + 1], packet[off + 2] = r, g, b
        ep_out.write(bytes(packet))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("r", type=int, help="Red 0-255")
    parser.add_argument("g", type=int, help="Green 0-255")
    parser.add_argument("b", type=int, help="Blue 0-255")
    args = parser.parse_args()

    try:
        set_color(args.r, args.g, args.b)
    except Exception as exc:  # noqa: BLE001 - surface any failure to the caller/log
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(f"OK: ring set to ({args.r}, {args.g}, {args.b})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
