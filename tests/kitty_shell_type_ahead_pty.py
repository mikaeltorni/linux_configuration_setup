#!/usr/bin/env python3
"""Check bare-word styling when ble.sh loads late or .bashrc is sourced again."""
import os
import pty
import re
import select
import signal
import sys
import time

LINE = b"cd /usr && sudo projects"
PATH_STYLED = re.compile(rb"\x1b\[[0-9;]*38;5;33m/usr")
WORD_STYLED = re.compile(rb"\x1b\[[0-9;]*38;5;33mprojects")
COMMAND_STYLED = re.compile(rb"\x1b\[[0-9;]*38;5;81msudo")


def read_until_quiet(terminal, quiet, limit):
    """Read terminal output until it stops changing.

    Parameters: terminal - PTY descriptor; quiet - idle seconds that end the read; limit - maximum seconds.
    Returns: the bytes read.
    """
    print(f"terminal={terminal}, quiet={quiet}, limit={limit}")
    output = b""
    start = last = time.monotonic()
    while time.monotonic() - start < limit and time.monotonic() - last < quiet:
        if select.select([terminal], [], [], 0.1)[0]:
            output += os.read(terminal, 65536)
            last = time.monotonic()
    print(f"output_bytes={len(output)}")
    return output


def check_line(home, name, setup):
    """Type LINE in a new shell and check its styling.

    Parameters: home - isolated home; name - scenario label; setup - command run first, or None to type during startup.
    Returns: None.
    """
    print(f"home={home}, name={name}, setup={setup}")
    pid, terminal = pty.fork()
    if pid == 0:
        os.environ.update(HOME=home, TERM="xterm-256color", KITTY_WINDOW_ID="123")
        os.chdir(home)
        os.execlp("bash", "bash", "--rcfile", os.path.join(home, ".bashrc"), "-i")
    try:
        if setup is not None:
            read_until_quiet(terminal, 2, 15)
            os.write(terminal, setup + b"\r")
            read_until_quiet(terminal, 2, 15)
        os.write(terminal, LINE)
        output = read_until_quiet(terminal, 3, 20)
        assert COMMAND_STYLED.search(output), (name, "command color missing", output)
        assert PATH_STYLED.search(output), (name, "real path lost its color", output)
        assert not WORD_STYLED.search(output), (name, "bare word styled as a path", output)
    finally:
        os.kill(pid, signal.SIGKILL)
        os.waitpid(pid, 0)
        os.close(terminal)
    print(None)


if __name__ == "__main__":
    test_home = os.path.abspath(sys.argv[1])
    os.makedirs(os.path.join(test_home, "projects"), exist_ok=True)
    scenarios = {"type-ahead": None, "re-sourced": b"source ~/.bashrc"}
    for scenario in sys.argv[2:] or scenarios:
        check_line(test_home, scenario, scenarios[scenario])
    print("Bare words stay plain after late loading and re-sourcing")
