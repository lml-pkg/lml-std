#!/usr/bin/env python3
"""Exercise the test program's standard handle path with binary pipe redirection."""

import os
import subprocess
import sys


def main(command):
    if not command:
        raise SystemExit("usage: check-stdio.py [runner] test-program")
    env = dict(os.environ, LML_TEST_STDIO="1")
    for payload in (b"", b"\r\n\x00\x1a\xff", bytes(range(256)) * 513 + b"tail"):
        p = subprocess.run(command, env=env, input=payload, capture_output=True, timeout=30)
        if p.returncode or p.stdout != payload or p.stderr != b"S\x00E\n":
            raise SystemExit(f"standard stream check failed for {len(payload)} bytes, "
                             f"exit {p.returncode}, stdout {len(p.stdout)} bytes, stderr {p.stderr[:120]!r}")
    print("PASS binary input, output, separate diagnostics and EOF")


if __name__ == "__main__":
    main(sys.argv[1:])
