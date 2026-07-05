# -*- mode: python ; coding: utf-8 -*-
# PyInstaller spec for set_color.py
#
# Build with:
#   pip install pyinstaller
#   pyinstaller set_color.spec
#
# Output: dist\set_color.exe  (single-file, no separate Python install needed)
#
# NOTE on libusb:
#   pyusb needs a libusb backend DLL. Resolution order (matches
#   _find_backend() in set_color.py):
#     1. libusb-1.0.dll sitting next to this .spec (manual / Zadig install)
#     2. the DLL bundled by the `libusb` PyPI package (installed via
#        requirements.txt / the uv venv) -- this is the default path, no
#        manual download needed.
#
# Confirm a backend resolves before freezing:
#   .venv\Scripts\python -c "import set_color; print(set_color._find_backend())"

import os

_libusb_dll = os.path.join(os.path.dirname(SPECPATH), 'libusb-1.0.dll')
if not os.path.isfile(_libusb_dll):
    try:
        import libusb
        _libusb_dll = libusb.dll._name
    except ImportError:
        _libusb_dll = None

_binaries = [(_libusb_dll, '.')] if _libusb_dll and os.path.isfile(_libusb_dll) else []

a = Analysis(
    ['set_color.py'],
    pathex=[],
    binaries=_binaries,
    datas=[],
    hiddenimports=[
        'usb.backend.libusb1',
        'usb.backend.libusb0',
        'usb.backend.openusb',
    ],
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=[],
    noarchive=False,
)

pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    a.binaries,
    a.datas,
    [],
    name='set_color',
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,       # UPX can cause false-positive AV hits; disable for safety
    console=True,    # keep console so Task Scheduler can capture stdout/stderr
    disable_windowed_traceback=False,
    argv_emulation=False,
    target_arch=None,
    codesign_identity=None,
    entitlements_file=None,
)
