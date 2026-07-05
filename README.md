# Universal Screen Lighting Fix

Workaround for a Lian Li L-Connect 3 bug: the Universal Screen 8.8" LED ring
resets to a default color on every boot/wake, even though the rest of the
build's lighting stays synced. Rather than fight L-Connect 3's UI or chase
version updates, this talks to the ring's USB device directly.

See `CLAUDE.md` for full background, the reverse-engineered protocol details,
and the outstanding TODOs. Short version:

- `set_color.py` sends a raw USB command to the Universal Screen's LED ring
  (VID `0x0416` / PID `0x8050`) to set a static RGB color, bypassing
  L-Connect 3 entirely. Protocol credit: the open-source
  [sgtaziz/lian-li-linux](https://github.com/sgtaziz/lian-li-linux) project.
- Intended to be run from Task Scheduler on startup (delayed) and on
  wake-from-sleep, so the ring is re-asserted automatically without needing
  L-Connect 3's own (unreliable) resync.

## Usage

```
pip install -r requirements.txt
python set_color.py 255 180 80
```

## Status

Protocol and script drafted; not yet tested against the real hardware, and
Task Scheduler registration isn't set up yet. See `CLAUDE.md` for the TODO
list before this is considered done.
