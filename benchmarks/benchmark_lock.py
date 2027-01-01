#!/usr/bin/env python3
"""Cooperative machine-wide lock for short, foreground benchmark commands."""
import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import time
import uuid

if os.name == "nt":
    from ctypes import WinDLL, wintypes

    kernel = WinDLL("kernel32")
    kernel.CreateJobObjectW.argtypes = (wintypes.LPVOID, wintypes.LPCWSTR)
    kernel.CreateJobObjectW.restype = wintypes.HANDLE
    kernel.AssignProcessToJobObject.argtypes = (wintypes.HANDLE, wintypes.HANDLE)
    kernel.AssignProcessToJobObject.restype = wintypes.BOOL
    kernel.TerminateJobObject.argtypes = (wintypes.HANDLE, wintypes.UINT)
    kernel.TerminateJobObject.restype = wintypes.BOOL
    kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
    kernel.CloseHandle.restype = wintypes.BOOL

    def process_job(process):
        """Group the command and its children for immediate timeout cleanup."""
        job = kernel.CreateJobObjectW(None, None)
        if job:
            # Use the original process handle so a short-lived command's PID
            # cannot be confused with a different process. Some outer jobs
            # disallow nesting, in which case we retain the taskkill fallback.
            if kernel.AssignProcessToJobObject(job, process._handle):
                return job
            kernel.CloseHandle(job)
        return None


class LockError(RuntimeError):
    """The lock could not be acquired or safely released."""


def lock_path(env=None):
    env = os.environ if env is None else env
    configured = env.get("NIFTY_BENCHMARK_LOCK")
    if configured:
        return Path(configured).resolve()
    workspace = Path("C:/p") if os.name == "nt" and Path("C:/p").is_dir() else Path(__file__).resolve().parents[2]
    return workspace / "benchmark"


@contextmanager
def benchmark_lock(command="benchmark", *, path=None, env=None, wait_timeout=None):
    """Acquire by atomic mkdir; never steal an existing or stale-looking lock."""
    directory = lock_path(env) if path is None else Path(path).resolve()
    token = uuid.uuid4().hex
    owner_file = directory / "owner.json"
    began = time.monotonic()
    announced = False
    while True:
        try:
            directory.mkdir()  # No exist_ok: exactly one contender succeeds.
            break
        except FileExistsError:
            if not announced:
                print(f"Waiting for benchmark lock: {directory}", file=sys.stderr, flush=True)
                announced = True
            if wait_timeout is not None and time.monotonic() - began >= wait_timeout:
                raise LockError(f"Timed out waiting for {directory}; lock left untouched")
            time.sleep(0.025)
        except OSError as error:
            raise LockError(f"Cannot create benchmark lock {directory}: {error}") from error
    owner = dict(token=token, pid=os.getpid(), host=socket.gethostname(),
                 started_utc=datetime.now(timezone.utc).isoformat(),
                 cwd=os.getcwd(), command=str(command))
    try:
        # Only our successful mkdir permits creating this metadata.
        with owner_file.open("x", encoding="utf-8") as stream:
            json.dump(owner, stream, indent=2)
            stream.write("\n")
    except BaseException:
        # A partially written marker is ours; preserve any unexpected files.
        try:
            if owner_file.exists():
                saved = json.loads(owner_file.read_text(encoding="utf-8"))
                if saved.get("token") == token:
                    owner_file.unlink()
            directory.rmdir()
        except (OSError, ValueError):
            pass
        raise
    try:
        yield directory
    finally:
        try:
            saved = json.loads(owner_file.read_text(encoding="utf-8"))
            if saved.get("token") != token:
                raise LockError(f"Benchmark lock ownership changed: {directory}; left untouched")
            owner_file.unlink()
            directory.rmdir()  # Never recursively delete somebody else's files.
        except (OSError, ValueError) as error:
            raise LockError(f"Cannot safely release benchmark lock {directory}: {error}") from error
        # Yield between commands so a waiting runner can acquire the directory.
        # This delay and acquisition waits are outside measured command time.
        time.sleep(0.030)


def run_process(command, *, timeout=None, env=None, capture_output=True):
    """Wait for a foreground command; stop its process tree before unlocking."""
    options = dict(env=env)
    if capture_output:
        options.update(stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if os.name == "nt":
        options["creationflags"] = subprocess.CREATE_NEW_PROCESS_GROUP
    else:
        options["start_new_session"] = True
    process = subprocess.Popen(command, **options)
    job = None
    try:
        if os.name == "nt":
            job = process_job(process)
        stdout, stderr = process.communicate(timeout=timeout)
    except BaseException:
        if os.name == "nt":
            # Starting taskkill can take longer than the timeout itself.
            if not job or not kernel.TerminateJobObject(job, 1):
                try:
                    subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"],
                                   capture_output=True, timeout=10, check=False)
                except (OSError, subprocess.TimeoutExpired):
                    pass
        else:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        if process.poll() is None:
            process.kill()
        process.communicate()
        raise
    finally:
        if job:
            kernel.CloseHandle(job)
    return subprocess.CompletedProcess(command, process.returncode, stdout, stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lock-path", type=Path)
    parser.add_argument("--wait-timeout", type=float, help="Seconds to wait; default waits until released")
    parser.add_argument("--timeout", type=float, help="Maximum command duration in seconds")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    options = parser.parse_args()
    command = options.command
    if command and command[0] == "--":
        command = command[1:]
    if not command:
        parser.error("Supply a command after --")
    for name in ("wait_timeout", "timeout"):
        value = getattr(options, name)
        if value is not None and not 0 < value < float("inf"):
            parser.error(f"--{name.replace('_', '-')} must be positive and finite")
    try:
        with benchmark_lock(command[0], path=options.lock_path, wait_timeout=options.wait_timeout):
            return run_process(command, timeout=options.timeout, capture_output=False).returncode
    except (LockError, OSError, subprocess.TimeoutExpired) as error:
        print(error, file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
