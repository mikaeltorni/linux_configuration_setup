#!/usr/bin/env python3
"""Record whether the desktop keeps updating after a GNOME Shell restart.

Stores times, counters and names of changed screen areas, never screen contents.
"""
import argparse
import ctypes
import os
import re
import subprocess
import sys
import time
import zlib
from pathlib import Path

INTERVAL_SECONDS = 0.5
KEEP_RECORDINGS = 20
STRIP_HEIGHT = 48
COLUMNS = "time\tconsole\tshell_state\tshell_wait\tshell_cpu_ticks\tx_reply_ms\tinput_idle_ms\tchanged"
ERROR_HANDLER = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)


class XImage(ctypes.Structure):
    """Leading fields of Xlib's XImage."""

    _fields_ = [("width", ctypes.c_int), ("height", ctypes.c_int), ("xoffset", ctypes.c_int),
                ("format", ctypes.c_int), ("data", ctypes.c_void_p), ("byte_order", ctypes.c_int),
                ("unit", ctypes.c_int), ("bit_order", ctypes.c_int), ("pad", ctypes.c_int),
                ("depth", ctypes.c_int), ("bytes_per_line", ctypes.c_int)]


class ScreenSaverInfo(ctypes.Structure):
    """XScreenSaverInfo, used only for the input idle time."""

    _fields_ = [("window", ctypes.c_ulong), ("state", ctypes.c_int), ("kind", ctypes.c_int),
                ("since", ctypes.c_ulong), ("idle", ctypes.c_ulong), ("mask", ctypes.c_ulong)]


def ignore_x_error(display, event) -> int:
    """Keep recording after a failed X request.

    Parameters: display - Xlib display pointer; event - Xlib error pointer.
    Returns: zero, which Xlib ignores.
    """
    print(f"display={display} event={event}", file=sys.stderr)
    print(0, file=sys.stderr)
    return 0


X_ERROR_CALLBACK = ERROR_HANDLER(ignore_x_error)


class Screen:
    """Read-only X11 connection."""

    def __init__(self) -> None:
        """Connect to the display named by DISPLAY.

        Parameters: self - new connection.
        Returns: None.
        """
        print(f"self={object.__repr__(self)}", file=sys.stderr)
        self.x11 = ctypes.CDLL("libX11.so.6")
        self.xss = ctypes.CDLL("libXss.so.1")
        pointer, number, ulong = ctypes.c_void_p, ctypes.c_int, ctypes.c_ulong
        self.x11.XOpenDisplay.restype = pointer
        self.x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
        self.x11.XDefaultRootWindow.restype = ulong
        self.x11.XDefaultRootWindow.argtypes = [pointer]
        self.x11.XSync.argtypes = [pointer, number]
        self.x11.XGetImage.restype = ctypes.POINTER(XImage)
        self.x11.XGetImage.argtypes = [pointer, ulong, number, number, ctypes.c_uint, ctypes.c_uint, ulong, number]
        self.x11.XDestroyImage.argtypes = [ctypes.POINTER(XImage)]
        self.xss.XScreenSaverQueryInfo.argtypes = [pointer, ulong, ctypes.POINTER(ScreenSaverInfo)]
        self.x11.XSetErrorHandler(X_ERROR_CALLBACK)
        self.display = self.x11.XOpenDisplay(None)
        if not self.display:
            raise RuntimeError("cannot open the X display")
        self.root = self.x11.XDefaultRootWindow(self.display)
        print(None, file=sys.stderr)

    def reply_ms(self) -> float:
        """Time one X server round trip.

        Parameters: self - open connection.
        Returns: milliseconds.
        """
        print(f"self={object.__repr__(self)}", file=sys.stderr)
        start = time.monotonic()
        self.x11.XSync(self.display, 0)
        result = (time.monotonic() - start) * 1000
        print(result, file=sys.stderr)
        return result

    def idle_ms(self) -> int:
        """Read the time since X last received input.

        Parameters: self - open connection.
        Returns: milliseconds.
        """
        print(f"self={object.__repr__(self)}", file=sys.stderr)
        info = ScreenSaverInfo()
        self.xss.XScreenSaverQueryInfo(self.display, self.root, ctypes.byref(info))
        print(info.idle, file=sys.stderr)
        return info.idle

    def checksum(self, x: int, y: int, width: int, height: int) -> int | None:
        """Checksum one screen area without keeping its pixels.

        Parameters: self - open connection; x, y - top left; width, height - size.
        Returns: checksum, or None when the area cannot be read.
        """
        print(f"self={object.__repr__(self)} x={x} y={y} width={width} height={height}", file=sys.stderr)
        image = self.x11.XGetImage(self.display, self.root, x, y, width, height, 0xFFFFFFFF, 2)
        result = None
        if image:
            size = image.contents.bytes_per_line * image.contents.height
            result = zlib.crc32(ctypes.string_at(image.contents.data, size))
            self.x11.XDestroyImage(image)
        print(result, file=sys.stderr)
        return result


def screen_areas(xrandr: str) -> dict[str, tuple[int, int, int, int]]:
    """Choose three strips on every connected monitor.

    Parameters: xrandr - output of ``xrandr --current``.
    Returns: x, y, width and height by area name.
    """
    print(f"xrandr={xrandr!r}", file=sys.stderr)
    areas = {}
    pattern = r"^(\S+) connected (?:primary )?(\d+)x(\d+)\+(\d+)\+(\d+)"
    for name, *numbers in re.findall(pattern, xrandr, re.MULTILINE):
        width, height, x, y = map(int, numbers)
        for part, top in (("top", 0), ("middle", height // 2), ("bottom", height - STRIP_HEIGHT)):
            areas[f"{name}/{part}"] = (x, y + top, width, STRIP_HEIGHT)
    print(areas, file=sys.stderr)
    return areas


def read_text(path: str) -> str:
    """Read a small kernel status file.

    Parameters: path - file to read.
    Returns: stripped text, or "-" when it is unreadable or empty.
    """
    print(f"path={path}", file=sys.stderr)
    try:
        result = Path(path).read_text(encoding="utf-8", errors="replace").strip() or "-"
    except OSError:
        result = "-"
    print(result, file=sys.stderr)
    return result


def shell_status() -> tuple[str, str, str]:
    """Read the state of this user's oldest GNOME Shell process.

    Parameters: none.
    Returns: process state, kernel wait location and CPU ticks.
    """
    print("parameters=none", file=sys.stderr)
    found = subprocess.run(["pgrep", "-o", "-x", "-u", str(os.getuid()), "gnome-shell"],
                           capture_output=True, text=True, check=False).stdout.strip()
    result = ("absent", "-", "-")
    if found:
        fields = read_text(f"/proc/{found}/stat").rpartition(")")[2].split()
        if len(fields) > 12:
            result = (fields[0], read_text(f"/proc/{found}/wchan"), str(int(fields[11]) + int(fields[12])))
    print(result, file=sys.stderr)
    return result


def record(directory: Path, seconds: float) -> Path:
    """Sample the desktop and write one row per sample.

    Parameters: directory - output directory; seconds - recording length.
    Returns: path of the recording.
    """
    print(f"directory={directory} seconds={seconds}", file=sys.stderr)
    screen = Screen()
    xrandr = subprocess.run(["xrandr", "--current"], capture_output=True, text=True, check=True).stdout
    areas = screen_areas(xrandr)
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / time.strftime("%Y%m%d-%H%M%S.tsv")
    previous: dict[str, int | None] = {}
    end = time.monotonic() + seconds
    with path.open("w", encoding="utf-8", buffering=1) as output:
        output.write(f"# areas: {' '.join(areas)}\n# {COLUMNS}\n")
        while time.monotonic() < end:
            now = time.time()
            reply = screen.reply_ms()
            current = {name: screen.checksum(*area) for name, area in areas.items()}
            changed = [name for name in areas if name in previous and current[name] != previous[name]]
            previous = current
            clock = time.strftime("%H:%M:%S", time.localtime(now)) + f".{int(now % 1 * 1000):03d}"
            row = (clock, read_text("/sys/class/tty/tty0/active"), *shell_status(),
                   f"{reply:.1f}", str(screen.idle_ms()), ",".join(changed) or "-")
            output.write("\t".join(row) + "\n")
            time.sleep(INTERVAL_SECONDS)
    for old in sorted(directory.glob("*.tsv"))[:-KEEP_RECORDINGS]:
        old.unlink()
    print(path, file=sys.stderr)
    return path


def main() -> int:
    """Run one recording from the command line.

    Parameters: none.
    Returns: zero after a complete recording.
    """
    print("parameters=none", file=sys.stderr)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--seconds", type=float, default=90)
    arguments = parser.parse_args()
    record(arguments.directory, arguments.seconds)
    print(0, file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
