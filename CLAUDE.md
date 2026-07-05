# Handoff notes for Claude Code

## Background

Lian Li Uni Fan + Universal Screen (8.8") build. Lighting is synced across all
devices via L-Connect 3, except the Universal Screen's LED ring resets to a
default/independent color every time the PC boots or wakes from sleep. This is
a known, still-actively-patched bug in L-Connect 3 (see version history below).

The user tried upgrading L-Connect 3 (to chase a fix) and then downgraded again
after the upgrade caused other inconsistencies. Downgrading did not restore the
old lighting behavior, because the on-disk profile data in
`C:\ProgramData\Lian-Li\L-Connect 3\` had already been rewritten by the newer
version and isn't cleanly reversible.

**Decision:** keep running the older L-Connect 3 version as-is (don't chase
further updates/reinstalls), and instead build a small, independent workaround
that re-asserts the ring color on boot/wake, without depending on L-Connect 3's
UI or its flaky resync logic at all.

## What's already been figured out

L-Connect 3 has no documented CLI/API. UI Automation was considered but is
fragile: L-Connect 3 is built on CefSharp (Chromium Embedded), and Chromium's
accessibility tree (which UI Automation relies on) is often not exposed by
default, so `System.Windows.Automation` may not see any of the app's controls.

Better approach: talk to the hardware directly over USB, bypassing L-Connect 3
entirely. The Universal Screen 8.8" is actually **two independent USB
devices**:

1. **LED ring** (the lighting problem is here) — VID `0x0416`, PID `0x8050`.
   Simple, unencrypted vendor bulk protocol. Fully reverse-engineered by the
   open-source project [sgtaziz/lian-li-linux](https://github.com/sgtaziz/lian-li-linux)
   (MIT licensed — see `crates/lianli-devices/src/winusb_led.rs`). Protocol:
   fixed 64-byte packets to the bulk OUT endpoint, `byte[0] = 0x11`
   (set-LEDs command), `byte[1]` = LED offset (0/20/40), `byte[4..63]` = up to
   20 LEDs x 3 bytes RGB. 60 LEDs total, sent in 3 chunks.
2. **Screen content** (image/theme/video, not touched by this project) — VID
   `0x1CBE`, PID `0xA088`. WinUSB, but headers are DES-CBC encrypted
   (see `crypto.rs` in the same repo). Out of scope — the reported bug is
   about the ring color, not the on-screen image.

`set_color.py` in this repo implements the ring protocol via `pyusb` and
exposes `python set_color.py R G B` as a CLI. This is the artifact to build on.

## Goal for this project

Get `set_color.py` (or a compiled equivalent) running automatically via
Windows Task Scheduler:

- **Trigger 1:** At startup, with a ~1-2 minute delay (let USB re-enumerate).
- **Trigger 2:** On an event — Log=`System`, Source=`Power-Troubleshooter`,
  Event ID=`1` (fires when Windows resumes from sleep). This is the standard
  wake-from-sleep trigger.
- **Action:** run the script with the target RGB value matching the rest of
  the build's synced lighting color.

## Open items / TODO

1. **Verify device driver binding.** Check Device Manager on the target
   machine for the VID_0416&PID_8050 device. `pyusb` (via libusb) needs
   WinUSB/libusbK/libusb-win32 bound to the interface. If Lian Li ships a
   different (non-WinUSB) driver for this interface, `pyusb` won't be able to
   open it without rebinding via Zadig — and rebinding may break L-Connect 3's
   own ability to see the device. This needs to be checked on the real
   machine before assuming the script "just works."
2. **Handle the conflict with L-Connect 3.** L-Connect 3 (or its background
   service) may hold the USB device open, which could block `pyusb` from
   opening it concurrently. May need the script to stop the L-Connect 3
   service/process first, send the color, then (optionally) restart it. Needs
   testing on the real machine — this was not verified live.
3. **Confirm the exact target color** the user wants (matching whatever the
   rest of the fans/AIO are synced to).
4. **Package for Task Scheduler.** Either ship as a `.py` + a pinned Python
   install, or freeze with PyInstaller into a standalone `.exe` so Task
   Scheduler doesn't depend on a Python environment being present/activated.
5. **Register the Task Scheduler tasks** (the two triggers above) — either via
   the GUI or `schtasks`/`Register-ScheduledTask` in PowerShell. Not done yet.
6. **Test end-to-end**: full shutdown/cold boot, and sleep/wake, and confirm
   the ring settles on the correct color both times.

## Non-goals

- Do not try to reproduce the encrypted screen-content protocol (VID
  0x1CBE/PID 0xA088) — out of scope, higher effort, not the reported problem.
- Do not modify L-Connect 3 itself or its `C:\ProgramData\Lian-Li\L-Connect 3\`
  profile data — the user explicitly decided to leave the installed version
  and its config alone and solve this alongside it instead.
