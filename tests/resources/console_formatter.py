"""
Robot Framework console listener — minimal decoration.

Adds to Robot's standard verbose console output:
* A single-line coloured banner before each suite.
* A coloured bullet ``▸`` with the test name before each test.
* A coloured ``✓ PASS`` / ``✗ FAIL`` line after each test, with timing.
* A blank line between tests.

Robot's own verbose output (``==========`` separators, ``| PASS |`` markers,
keyword logs, etc.) is preserved untouched. This listener simply layers
visual structure on top of it without filtering or hiding anything.

Usage
-----
::

    robot --listener tests/resources/console_formatter.py tests/your_suite.robot

(Note: do NOT pass ``--console quiet`` -- this listener intentionally
keeps Robot's default verbose console output.)

Robot output files (``output.xml``, ``log.html``, ``report.html``) are
not affected.

Honours ``NO_COLOR=1`` and auto-disables colour when stdout is not a TTY.
Compatible with Robot Framework listener API v3.
"""

from __future__ import annotations

import os
import sys
import time
from typing import Any


def _supports_colour() -> bool:
    if os.environ.get("NO_COLOR") == "1":
        return False
    return sys.stdout.isatty()


if _supports_colour():
    BOLD = "\033[1m"
    DIM = "\033[2m"
    RED = "\033[31m"
    GREEN = "\033[32m"
    YELLOW = "\033[33m"
    CYAN = "\033[36m"
    MAGENTA = "\033[35m"
    RESET = "\033[0m"
else:
    BOLD = DIM = RED = GREEN = YELLOW = CYAN = MAGENTA = RESET = ""


class console_formatter:  # noqa: N801 - module-name lookup by Robot
    ROBOT_LISTENER_API_VERSION = 3

    def __init__(self) -> None:
        self._test_start_ts: float | None = None

    def start_suite(self, data: Any, result: Any) -> None:
        # Only print a banner for suites that actually contain tests
        # (skip parent directory suites).
        if not data.tests:
            return
        print()
        print(f"{CYAN}{BOLD}━━━ {data.name} ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━{RESET}")
        print()

    def start_test(self, data: Any, result: Any) -> None:
        self._test_start_ts = time.monotonic()
        print(f"  {MAGENTA}{BOLD}▸{RESET} {data.name}")

    def end_test(self, data: Any, result: Any) -> None:
        elapsed = (
            time.monotonic() - self._test_start_ts
            if self._test_start_ts is not None
            else 0.0
        )
        self._test_start_ts = None

        status = result.status
        if status == "PASS":
            mark, colour = "✓", GREEN
        elif status == "FAIL":
            mark, colour = "✗", RED
        else:
            mark, colour = "⊘", YELLOW

        print(f"  {colour}{BOLD}{mark} {status}{RESET} "
              f"{DIM}({elapsed:.2f}s){RESET}")

        # On failure, surface the message so the operator sees why.
        if status == "FAIL" and result.message:
            for raw in result.message.splitlines():
                print(f"    {RED}│{RESET} {raw}")

        print()