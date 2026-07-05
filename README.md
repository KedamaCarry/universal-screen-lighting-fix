# Universal Screen Lighting Fix

Workaround for a Lian Li L-Connect 3 bug: the Universal Screen 8.8" LED ring
resets to a default/independent color on every boot and wake-from-sleep, even
though the rest of the build's lighting (fans, AIO, etc.) stays synced via
L-Connect 3. This is a known, still-actively-patched bug in L-Connect 3.

Rather than fight L-Connect 3's UI or chase further version updates, this
project talks to the ring's USB device directly and re-asserts the correct
color automatically via Windows Task Scheduler.

## Background

L-Connect 3 has no documented CLI/API, and UI Automation isn't a viable
workaround either: L-Connect 3 is built on CefSharp (Chromium Embedded), and
Chromium's accessibility tree (which UI Automation relies on) usually isn't
exposed, so `System.Windows.Automation` can't see the app's controls.

Instead, this bypasses L-Connect 3 entirely and talks to the hardware over
USB. The Universal Screen 8.8" is actually **two independent USB devices**:

1. **LED ring** (the lighting bug is here) — VID `0x0416`, PID `0x8050`.
   Simple, unencrypted vendor bulk protocol. Reverse-engineered by the
   open-source project [sgtaziz/lian-li-linux](https://github.com/sgtaziz/lian-li-linux)
   (MIT licensed — see `crates/lianli-devices/src/winusb_led.rs`). Protocol:
   fixed 64-byte packets to the bulk OUT endpoint, `byte[0] = 0x11`
   (set-LEDs command), `byte[1]` = LED offset (0/20/40), `byte[4..63]` = up to
   20 LEDs x 3 bytes RGB. 60 LEDs total, sent in 3 chunks.
2. **Screen content** (image/theme/video) — VID `0x1CBE`, PID `0xA088`.
   WinUSB, but headers are DES-CBC encrypted. **Out of scope** for this
   project — the bug being fixed is the ring color, not the on-screen image,
   and this repo does not touch that device or its protocol.

`set_color.py` implements the ring protocol via `pyusb` and exposes
`set_color.py R G B` as a CLI. `run_fix.ps1` and `register_tasks.ps1` wrap it
so it runs automatically.

## How it works

- **`set_color.py`** — sends the raw USB command to set a static RGB color on
  the ring, bypassing L-Connect 3. Resolves a libusb backend automatically
  (system-wide install, a `libusb-1.0.dll` next to the script/exe, or the
  bundled `libusb` PyPI package), so no manual Zadig driver rebind is needed
  on a machine where the device is already WinUSB-bound.
- **`run_fix.ps1`** — stops L-Connect 3's background services (see below),
  runs `set_color.py` (or the compiled `set_color.exe`) with the target
  color, then restarts the services. Logs to
  `%TEMP%\universal_screen_ring_fix.log`.
- **`register_tasks.ps1`** — registers two Task Scheduler tasks (run as
  Administrator once) under a `\UniversalScreenRingFix\` folder:
  1. **Boot trigger**, delayed 90 seconds so USB has time to re-enumerate.
  2. **Wake-from-sleep trigger** — `System` log, `Power-Troubleshooter`
     source, Event ID `1` (the standard Windows resume-from-sleep event).
- **`set_color.spec`** — PyInstaller spec to freeze `set_color.py` into a
  standalone `dist\set_color.exe`, so Task Scheduler doesn't depend on a
  Python install being present. Bundles a libusb DLL automatically (from the
  `libusb` pip package, or a manually-placed `libusb-1.0.dll`).

### The L-Connect 3 conflict

L-Connect 3 runs as two Windows services, not just a UI process — the UI can
be closed while these keep running and holding the USB device open:

- `LConnectService` ("L-Connect Service") — owns the USB device.
- `LConnectServiceWatcher` ("L-Connect Service Watcher") — restarts the above
  if it stops.

`run_fix.ps1` stops the watcher first (otherwise it just relaunches the
service mid-operation), then the service, sends the color, and restarts both
in reverse order. Both tasks run as `SYSTEM` with highest privileges, which is
required to control these services and to reliably open the USB device.

Confirmed on real hardware: the device is bound to the `WINUSB` driver
already (no Zadig rebind needed), and attempting to open it while
`LConnectService` is running fails with an access-denied error from libusb —
stopping the service first resolves it.

## Setup

Requires [uv](https://github.com/astral-sh/uv) (keeps the Python environment
self-contained, without touching any system-wide Python install):

```powershell
uv venv --python 3.12
uv pip install -r requirements.txt
```

Test manually (as Administrator, so the script can control the L-Connect 3
services):

```powershell
powershell -ExecutionPolicy Bypass -File .\run_fix.ps1
```

Edit the `$R`/`$G`/`$B` values at the top of `run_fix.ps1` to match your
build's synced lighting color.

Build a standalone exe (optional, but recommended so Task Scheduler doesn't
depend on the venv/Python install being present):

```powershell
uv run pyinstaller set_color.spec
```

`run_fix.ps1` automatically prefers `dist\set_color.exe` over `set_color.py`
if present.

Register the scheduled tasks (Administrator, once):

```powershell
powershell -ExecutionPolicy Bypass -File .\register_tasks.ps1
```

This creates two tasks under `\UniversalScreenRingFix\`: `Universal Screen
Ring Fix - Boot` and `Universal Screen Ring Fix - Wake`. Re-running the
script overwrites both (safe to re-run after editing `run_fix.ps1`, e.g. to
change the color).

### Verifying the scheduled tasks

Confirm both tasks exist and are enabled:

```powershell
Get-ScheduledTask -TaskPath '\UniversalScreenRingFix\'
```

Check run history/last result (`LastTaskResult` `0` = success) without
waiting for a real boot or sleep cycle:

```powershell
Get-ScheduledTask -TaskPath '\UniversalScreenRingFix\' | Get-ScheduledTaskInfo
```

You can also trigger a task on demand to test it immediately:

```powershell
Start-ScheduledTask -TaskPath '\UniversalScreenRingFix\' -TaskName 'Universal Screen Ring Fix - Boot'
```

Either way, check the log for what actually happened during that run:

```powershell
Get-Content "$env:TEMP\universal_screen_ring_fix.log" -Tail 20
```

To fully validate the triggers themselves, do a real cold shutdown/boot and
a real sleep/wake, and confirm the ring settles on the correct color both
times (see Status below).

## Status

Tested end-to-end on real hardware: manual run, the compiled exe, cold
boot, and sleep/wake-from-sleep all correctly re-assert the ring color.

## Limitations

This only re-applies a single static RGB color — it does not replicate
dynamic effects (rainbow cycle, breathing, music sync, etc.). That's enough
to fix the reported bug because the rest of this build is itself synced to a
static color in L-Connect 3; if your build uses a dynamic effect instead,
this tool won't reproduce it after boot/wake.

## Non-goals

- Reproducing the encrypted screen-content protocol (VID `0x1CBE` / PID
  `0xA088`) — out of scope, higher effort, and not the reported problem.
- Modifying L-Connect 3 itself or its `C:\ProgramData\Lian-Li\L-Connect 3\`
  profile data — this project is designed to run alongside the existing
  L-Connect 3 install without touching it.
- Reading the target color back out of L-Connect 3's saved profile data
  (`C:\ProgramData\Lian-Li\L-Connect 3\`) instead of hardcoding it in
  `run_fix.ps1` — that data format is undocumented, and unlike the USB
  protocol (already reverse-engineered by sgtaziz/lian-li-linux), there's no
  existing groundwork for it. It's also known to change between L-Connect 3
  versions: an earlier attempt to upgrade then downgrade L-Connect 3 left
  this profile data rewritten in a way that didn't cleanly revert, which is
  part of why this project stopped trusting L-Connect 3's own data/resync
  logic in the first place. A parser for it would be an ongoing maintenance
  burden working against that goal.

## License

See [LICENSE](LICENSE) for this project's own code. The ring protocol
implemented in `set_color.py` is an independent Python implementation based
on protocol details documented by the MIT-licensed
[sgtaziz/lian-li-linux](https://github.com/sgtaziz/lian-li-linux) project
(credited above and in `set_color.py`); no code from that project is copied
here.
