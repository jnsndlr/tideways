"""Run one CI process tree under a wall-clock deadline, preserving its output."""

import os
import signal
import subprocess
import sys


def main(phase, command):
    # The longest observed hosted fast phase took 265 seconds on 2026-11-30.
    seconds = int(os.environ.get("TIDEWAYS_CI_PHASE_SECONDS", "600"))
    if seconds < 1:
        raise ValueError("TIDEWAYS_CI_PHASE_SECONDS must be positive")

    def terminate(signum, _frame):
        raise SystemExit(128 + signum)

    signal.signal(signal.SIGTERM, terminate)
    process = subprocess.Popen(command, start_new_session=True)
    try:
        status = process.wait(timeout=seconds)
        return status if status >= 0 else 128 - status
    except subprocess.TimeoutExpired:
        print(f"{phase} timed out after {seconds}s", file=sys.stderr, flush=True)
        return 124
    finally:
        # A helper may still own the log pipe after its parent has exited.
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2:]))
