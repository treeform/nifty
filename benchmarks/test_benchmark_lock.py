#!/usr/bin/env python3
"""Check real process exclusion, ownership, cleanup, and timing boundaries."""
from contextlib import redirect_stderr
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

import benchmark_lock as locks
import run as bench


class BenchmarkLockTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "benchmark"
        self.env = dict(os.environ, NIFTY_BENCHMARK_LOCK=str(self.path))

    def cli(self, code, *options):
        return [sys.executable, str(Path(locks.__file__)), "--lock-path", str(self.path),
                *options, "--", sys.executable, "-c", code]

    def test_metadata_and_exception_cleanup(self):
        with self.assertRaisesRegex(ValueError, "body failed"):
            with locks.benchmark_lock("test-command", path=self.path):
                owner = json.loads((self.path / "owner.json").read_text())
                self.assertEqual(owner["pid"], os.getpid())
                self.assertEqual(owner["command"], "test-command")
                self.assertTrue(owner["token"])
                raise ValueError("body failed")
        self.assertFalse(self.path.exists())

    def test_existing_unmarked_directory_is_not_stolen(self):
        self.path.mkdir()
        with redirect_stderr(io.StringIO()), self.assertRaises(locks.LockError):
            with locks.benchmark_lock(path=self.path, wait_timeout=0.03):
                self.fail("Acquired somebody else's directory")
        self.assertTrue(self.path.is_dir())
        self.assertEqual(list(self.path.iterdir()), [])

    def test_changed_owner_is_not_removed(self):
        with self.assertRaisesRegex(locks.LockError, "ownership changed"):
            with locks.benchmark_lock(path=self.path):
                (self.path / "owner.json").write_text('{"token":"another-owner"}')
        self.assertTrue(self.path.is_dir())
        self.assertEqual(json.loads((self.path / "owner.json").read_text())["token"], "another-owner")

    def test_waiting_process_starts_only_after_release(self):
        entered = Path(self.temp.name) / "entered"
        code = "from pathlib import Path; Path(" + repr(str(entered)) + ").write_text('started')"
        with locks.benchmark_lock(path=self.path):
            contender = subprocess.Popen(self.cli(code, "--wait-timeout", "5"),
                                         stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.addCleanup(lambda: contender.kill() if contender.poll() is None else None)
            # Receiving the notice proves the child has attempted acquisition.
            notice = contender.stderr.readline().decode()
            self.assertIn("Waiting for benchmark lock", notice)
            self.assertFalse(entered.exists())
            self.assertIsNone(contender.poll())
        stdout, stderr = contender.communicate(timeout=5)
        self.assertEqual(contender.returncode, 0, stderr)
        self.assertTrue(entered.exists())
        self.assertFalse(self.path.exists())

    def test_competing_processes_never_overlap(self):
        # A second exclusive-create marker detects overlap independently of
        # the implementation's lock ownership metadata.
        guard = Path(self.temp.name) / "inside"
        code = ("import os,time; p=" + repr(str(guard)) +
                "; fd=os.open(p,os.O_CREAT|os.O_EXCL|os.O_WRONLY); "
                "time.sleep(0.04); os.close(fd); os.unlink(p)")
        children = [subprocess.Popen(self.cli(code, "--wait-timeout", "5"),
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE) for _ in range(5)]
        try:
            for child in children:
                _, stderr = child.communicate(timeout=8)
                self.assertEqual(child.returncode, 0, stderr)
        finally:
            for child in children:
                if child.poll() is None:
                    child.kill()
                    child.wait()
        self.assertFalse(self.path.exists())
        self.assertFalse(guard.exists())

    def test_launcher_releases_after_failure_and_timeout(self):
        with self.assertRaises(bench.BenchmarkError):
            bench.runCommand([sys.executable, "-c", "raise SystemExit(7)"], 5, self.env)
        self.assertFalse(self.path.exists())
        late_file = Path(self.temp.name) / "still-running"
        code = ("import time; from pathlib import Path; time.sleep(0.3); Path(" +
                repr(str(late_file)) + ").write_text('bad')")
        with self.assertRaises(bench.BenchmarkError):
            bench.runCommand([sys.executable, "-c", code], 0.1, self.env)
        self.assertFalse(self.path.exists())
        time.sleep(0.35)
        self.assertFalse(late_file.exists())
        # The next invocation must be able to acquire the same path.
        result, wall = bench.runCommand([sys.executable, "-c", "print('ok')"], 5, self.env)
        self.assertEqual(result.stdout.strip(), b"ok")
        self.assertGreater(wall, 0)

    def test_timeout_stops_descendants_before_unlocking(self):
        ready = Path(self.temp.name) / "child-started"
        late = Path(self.temp.name) / "child-survived"
        child = ("import time; from pathlib import Path; Path(" + repr(str(ready)) +
                 ").write_text('ready'); time.sleep(2); Path(" + repr(str(late)) +
                 ").write_text('bad')")
        parent = ("import subprocess,sys,time; subprocess.Popen([sys.executable, '-c', " +
                  repr(child) + "]); time.sleep(10)")
        with self.assertRaises(bench.BenchmarkError):
            bench.runCommand([sys.executable, "-c", parent], 1, self.env)
        self.assertTrue(ready.exists(), "Child must start before timeout to exercise tree cleanup")
        self.assertFalse(self.path.exists())
        time.sleep(1.2)
        self.assertFalse(late.exists())

    @unittest.skipUnless(os.name == "nt", "Windows job fallback")
    def test_timeout_without_nested_job_support(self):
        with patch.object(locks, "process_job", return_value=None), \
                patch.object(locks.subprocess, "run", wraps=subprocess.run) as fallback:
            with self.assertRaises(subprocess.TimeoutExpired):
                locks.run_process([sys.executable, "-c", "import time; time.sleep(10)"],
                                  timeout=0.1, env=self.env)
        command = fallback.call_args.args[0]
        self.assertEqual(command[0], "taskkill")
        self.assertIn("/T", command)

    def test_command_wall_time_excludes_acquisition_and_handoff(self):
        # Fake clock reads assert placement, without fragile elapsed-time limits.
        active = []
        def clock():
            self.assertTrue(self.path.is_dir())
            active.append(True)
            return 10 if len(active) == 1 else 25
        with patch.object(bench.time, "perf_counter_ns", side_effect=clock):
            result, wall = bench.runCommand([sys.executable, "-c", "pass"], 5, self.env)
        self.assertEqual(wall, 15)
        self.assertEqual(len(active), 2)
        self.assertFalse(self.path.exists())


if __name__ == "__main__":
    unittest.main()
