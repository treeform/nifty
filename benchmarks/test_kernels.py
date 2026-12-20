#!/usr/bin/env python3
"""Protocol rejection, independent oracles, and real C/assembly boundary tests."""
import ctypes
from array import array
import os
from pathlib import Path
import random
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch

import run_kernels as K

Integration = "--integration" in sys.argv


def response(workload, size, repeat):
    rows = K.reference(workload, size, repeat)
    text = (f"NIFTY_KERNELS_V1\nworkload {K.Workloads.index(workload)}\nsize {size}\nrepeat {repeat}\n"
            "start_sec 10\nstart_nsec 999999999\nend_sec 11\nend_nsec 10\nclock_status 0 0\n")
    text += "".join(f"result {r} {i} {value}\n" for r, row in enumerate(rows) for i, value in enumerate(row))
    return text.encode()


class ProtocolTests(unittest.TestCase):
    def test_exact_output_and_clock(self):
        for workload in K.Workloads:
            output = response(workload, 17, 3)
            expected = K.reference(workload, 17, 3)
            self.assertEqual(K.parse_output(output, workload, 17, 3, expected)["elapsed_ns"], 11)
            self.assertEqual(K.parse_output(output.replace(b"\n", b"\r\n"), workload, 17, 3, expected)["elapsed_ns"], 11)
            for broken in (output[:-1], output + b"extra\n", output.replace(b"size 17", b"size 18"),
                           output.replace(b"clock_status 0 0", b"clock_status 0 1"),
                           output.replace(b"end_sec 11", b"end_sec 9"),
                           output.replace(b"end_nsec 10", b"end_nsec 1000000000"),
                           output.replace(b"result 0 0 ", b"result 0 1 "),
                           output.replace(b"result 1 0 ", b"result 1 0 9")):
                with self.assertRaises(K.Bench.BenchmarkError):
                    K.parse_output(broken, workload, 17, 3, expected)

    def test_known_answers(self):
        self.assertEqual(K.reference("dot", 1, 3), [[620], [600], [580]])
        self.assertEqual(K.reference("chase", 1, 3), [[0], [0], [0]])
        rows = K.reference("histogram", 1, 257)
        for r, row in enumerate(rows):
            self.assertEqual(sum(row), 1)
            self.assertEqual(row[r % 256], 1)

    def test_failed_sample_removes_stale_reports(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp)
            for name in ("results.json", "results.md"):
                (output / name).write_text("stale")
            fake = dict(workload="dot", backend="hand-c", execution_command=["fake"], samples=[])
            with patch.object(K, "build", return_value=fake), patch.object(K.Bench, "runCommand") as run:
                run.return_value = (type("Response", (), {"stdout": b"bad\n", "stderr": b""})(), 1)
                with self.assertRaises(K.Bench.BenchmarkError):
                    K.main(["--backend", "hand-c", "--workload", "dot", "--size", "17",
                            "--repeat", "3", "--samples", "1", "--output", temp])
            self.assertFalse((output / "results.json").exists())
            self.assertFalse((output / "results.md").exists())

    def test_rotation_and_changed_input(self):
        with tempfile.TemporaryDirectory() as temp:
            def built(w, b, *args):
                return dict(workload=w, backend=b, execution_command=[b], samples=[])
            def executed(*args):
                return type("Response", (), {"stdout": response("dot", 17, 3), "stderr": b""})(), 12
            args = ["--backend", "hand-c,c", "--workload", "dot", "--size", "17", "--repeat", "3",
                    "--samples", "3", "--warmups", "1", "--output", temp, "--compiler", __file__]
            with patch.object(K, "build", side_effect=built), patch.object(K.Bench, "runCommand", side_effect=executed):
                report = K.main(args)
            self.assertEqual([r["backends"] for r in report["sample_order"]],
                             [["hand-c", "c"], ["c", "hand-c"], ["hand-c", "c"], ["c", "hand-c"]])
            self.assertTrue(all(len(r["samples"]) == 3 for r in report["results"]))
            calls = {}
            def changed(path):
                key = str(path)
                calls[key] = calls.get(key, 0) + 1
                return "before" if calls[key] == 1 else "after"
            with patch.object(K, "build", side_effect=built), patch.object(K.Bench, "runCommand", side_effect=executed), patch.object(K, "digest", side_effect=changed):
                with self.assertRaises(K.Bench.BenchmarkError):
                    K.main(args)
            self.assertFalse((Path(temp) / "results.json").exists())


@unittest.skipUnless(K.assembly_supported(K.Bench.hostInfo()), "AMD64 assembly needs a native AMD64 host")
class NativeKernels(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.libs = []
        cc = shutil.which(os.environ.get("CC", "gcc" if os.name == "nt" else "cc"))
        if not cc:
            raise unittest.SkipTest("C compiler required")
        for name, source in (("c", "kernels_hand.c"), ("asm", "amd64/kernels_hand.S")):
            binary = Path(cls.temp.name) / (name + (".dll" if os.name == "nt" else ".so"))
            K.Bench.runCommand([cc, "-shared", "-fPIC", "-O2", str(K.Root / "benchmarks" / source), "-o", str(binary)], 60)
            lib = ctypes.CDLL(str(binary))
            lib.kernel_dot.argtypes = [ctypes.POINTER(ctypes.c_int16), ctypes.POINTER(ctypes.c_int16), ctypes.c_size_t]
            lib.kernel_dot.restype = ctypes.c_int64
            lib.kernel_histogram.argtypes = [ctypes.POINTER(ctypes.c_uint8), ctypes.POINTER(ctypes.c_int64), ctypes.c_size_t]
            lib.kernel_histogram.restype = None
            lib.kernel_chase.argtypes = [ctypes.POINTER(ctypes.c_uint32), ctypes.c_size_t, ctypes.c_size_t]
            lib.kernel_chase.restype = ctypes.c_int64
            cls.libs.append(lib)

    @classmethod
    def tearDownClass(cls):
        # Windows holds loaded DLLs open until explicitly unloaded.
        if os.name == "nt":
            import _ctypes
            for lib in cls.libs:
                _ctypes.FreeLibrary(lib._handle)
        cls.libs.clear()
        cls.temp.cleanup()

    def test_boundaries_and_skew(self):
        rng = random.Random(42)
        for n in list(range(1, 34)) + [63, 64, 65, 255, 256, 257, 4097]:
            av = [rng.randrange(-31, 32) for _ in range(n)]
            bv = [rng.randrange(-31, 32) for _ in range(n)]
            a = (ctypes.c_int16 * n)(*av)
            b = (ctypes.c_int16 * n)(*bv)
            for lib in self.libs:
                self.assertEqual(lib.kernel_dot(a, b, n), sum(x*y for x, y in zip(av, bv)))
            self.assertEqual(list(a), av)
            self.assertEqual(list(b), bv)
            for data in ([0] * n, [255] * n, [rng.randrange(256) for _ in range(n)]):
                values = (ctypes.c_uint8 * n)(*data)
                for lib in self.libs:
                    guard = (ctypes.c_int64 * 258)(*([-1234567] * 258))
                    bins = ctypes.cast(ctypes.byref(guard, 8), ctypes.POINTER(ctypes.c_int64))
                    lib.kernel_histogram(values, bins, n)
                    self.assertEqual(list(guard)[1:-1], [data.count(i) for i in range(256)])
                    self.assertEqual((guard[0], guard[257]), (-1234567, -1234567))
                self.assertEqual(list(values), data)
            order = list(range(n))
            rng.shuffle(order)
            links = (ctypes.c_uint32 * n)()
            for i, current in enumerate(order):
                links[current] = order[(i+1) % n]
            for start in range(min(n, 8)):
                expected = order[(order.index(start) + 17) % n]
                for lib in self.libs:
                    self.assertEqual(lib.kernel_chase(links, start, n), expected)
            links[0] = n
            for lib in self.libs:
                self.assertEqual(lib.kernel_chase(links, 0, n), -1)

    def test_largest_dot_accumulator(self):
        # Cover chunk transitions, scalar tails, and totals exceeding int32.
        for n in (1048575, 1048576, 1048577, 8388609, K.MaximumSizes["dot"]):
            a_data = array("h", [31]) * n
            a = (ctypes.c_int16 * n).from_buffer(a_data)
            for sign in (-1, 1):
                b_data = array("h", [31 * sign]) * n
                b = (ctypes.c_int16 * n).from_buffer(b_data)
                for lib in self.libs:
                    self.assertEqual(lib.kernel_dot(a, b, n), n * 961 * sign)


@unittest.skipUnless(Integration, "Pass --integration to compile and run every host backend")
class BackendIntegration(unittest.TestCase):
    def test_small_sizes_and_vector_tails(self):
        for size in (1, 7, 8, 9, 257):
            with self.subTest(size=size):
                K.main(["--size", str(size), "--repeat", "257", "--samples", "1", "--warmups", "0",
                        "--output", str(K.Root / "benchmarks/output/kernels-validation" / str(size))])


if __name__ == "__main__":
    unittest.main(argv=[arg for arg in sys.argv if arg != "--integration"])
