#!/usr/bin/env python3
"""Compare the Nifty span implementation with the unchanged C rasterizer."""
import argparse
from contextlib import ExitStack
import ctypes
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

import run_path_fill as Bench

Root = Path(__file__).resolve().parent.parent

Driver = r'''
proc run() =
  var pixels: array[PixelCount, uint8]
  var encoded: string
  for fixture in 0 ..< FixtureCount:
    var edges: array[EdgeCount, Edge]
    if fixture == 0:
      edges = glyph()
    else:
      for i in 0 ..< EdgeCount:
        let x0 = (fixture * 17 + i * 13) % 65
        let y0 = (fixture * 29 + i * 7) % 65
        let x1 = (fixture * 31 + i * 19) % 65
        let y1 = (fixture * 43 + i * 23) % 65
        edges[i] = edge(x0, y0, x1, y1)
    for phase in 0 ..< 16:
      let ok = fill(pixels, edges, phase)
      echo "case ", fixture, " ", phase, " ", ok, " ", digest(pixels)
      encoded.clear()
      for i in 0 ..< PixelCount:
        let coverage = pixels[i]
        if coverage <= 16:
          if not encoded.addByte(97 + coverage):
            echo "encoding failed"
            return
        else:
          echo "invalid coverage"
          return
      echo encoded

thread main() =
  run()
'''


class Edge(ctypes.Structure):
  """Match the original C rasterizer's public edge layout."""
  _fields_ = [(name, ctypes.c_int64) for name in ("x", "y", "dx", "dy")]


def fixtureEdges(index, size):
  """Exercise clipped and invalid spans using deterministic bounded edges."""
  if index == 0:
    points = [(25, 4, 4, 60), (25, 4, 39, 4), (39, 4, 60, 60),
              (60, 60, 47, 60), (42, 46, 47, 60), (42, 46, 22, 46),
              (22, 46, 17, 60), (17, 60, 4, 60), (32, 17, 26, 35),
              (32, 17, 38, 35), (38, 35, 26, 35)]
  else:
    points = [((index * 17 + i * 13) % 65,
               (index * 29 + i * 7) % 65,
               (index * 31 + i * 19) % 65,
               (index * 43 + i * 23) % 65) for i in range(11)]
  return (Edge * 11)(*[Edge(x0 * size, y0 * size,
                           (x1 - x0) * size, (y1 - y0) * size)
                       for x0, y0, x1, y1 in points])


def execute(command):
  """Stop at the first compile error, runtime failure, or diagnostic."""
  result = subprocess.run(command, capture_output=True,
                          timeout=120)
  if result.returncode or result.stderr:
    raise AssertionError((command, result.returncode, result.stderr.decode("utf-8", "replace")))
  return result.stdout


def main():
  """Check exact pixels and failure state across source sizes and targets."""
  parser = argparse.ArgumentParser(description=__doc__)
  suffix = ".exe" if os.name == "nt" else ""
  parser.add_argument("--compiler", type=Path, default=Root / ("nifty" + suffix))
  parser.add_argument("--backend")
  options = parser.parse_args()
  cc = shutil.which(os.environ.get("CC", "gcc" if os.name == "nt" else "cc"))
  if not cc or not options.compiler.is_file():
    parser.error("A C compiler and a built Nifty compiler are required")
  host = Bench.Bench.hostInfo()
  backends = options.backend.split(",") if options.backend else ["c", host["physical_architecture"]]
  if any(backend not in ("c", host["physical_architecture"]) for backend in backends):
    parser.error("Select C and/or the physical native backend")
  text = (Root / "benchmarks/path_fill.nifty").read_text()
  text = text[:text.index("proc run() =")]
  cases = 0
  failures = 0
  with tempfile.TemporaryDirectory(prefix="nifty-path-equivalence-") as temporary, ExitStack() as cleanup:
    directory = Path(temporary)
    extension = {"Windows": ".dll", "Darwin": ".dylib"}.get(host["system"], ".so")
    library = directory / ("reference" + extension)
    execute([cc, "-O2", "-shared", "-fPIC", "-DPATH_FILL_NO_MAIN",
             str(Root / "benchmarks/path_fill_hand.c"), "-o", str(library)])
    reference = ctypes.CDLL(str(library))
    if os.name == "nt":
      # Release the reference DLL before removing the temporary directory.
      import _ctypes
      cleanup.callback(_ctypes.FreeLibrary, reference._handle)
    reference.pathFill.argtypes = [ctypes.POINTER(ctypes.c_uint8),
                                    ctypes.POINTER(Edge), ctypes.c_int,
                                    ctypes.c_int]
    reference.pathFill.restype = ctypes.c_int
    reference.pathDigest.argtypes = [ctypes.POINTER(ctypes.c_uint8), ctypes.c_int]
    reference.pathDigest.restype = ctypes.c_int64
    for size in (16, 17, 31, 64, 128, 255, 512):
      count = 32 if size <= 128 else 4
      expected = []
      masks = Bench.reference(size) if size <= 31 else None
      for fixture in range(count):
        edges = fixtureEdges(fixture, size)
        for phase in range(16):
          pixels = (ctypes.c_uint8 * (size * size))()
          ok = bool(reference.pathFill(pixels, edges, phase, size))
          if not ok:
            failures += 1
          digest = reference.pathDigest(pixels, size)
          if fixture == 0 and masks is not None:
            assert bytes(pixels) == masks[phase]
          expected.append(f"case {fixture} {phase} {str(ok).lower()} {digest}".encode())
          expected.append(bytes(value + 97 for value in pixels))
      source = directory / f"size{size}.nifty"
      configured = Bench.configuredSource(text, size, 1, host["system"], host["physical_architecture"])
      # The equivalence driver has no timer. Omit the platform clock helper.
      configured = configured[:configured.index("object Timespec")] + configured[configured.index("func edge("):]
      source.write_text(configured + f"const FixtureCount = {count}\n" + Driver,
                        encoding="utf-8", newline="\n")
      for backend in backends:
        for optimization in ("none", "speed"):
          executable = directory / f"size{size}-{backend}-{optimization}{suffix}"
          execute([str(options.compiler), "build", str(source),
                   "--backend:" + backend, "--opt:" + optimization,
                   "-o", str(executable)])
          actual = execute([str(executable)]).splitlines()
          assert actual == expected, (size, backend, optimization)
          cases += count * 16
  assert failures > 0, "The fixtures must exercise early-failure buffers"
  print(f"Path fill matched C exactly in {cases} cases, both optimization modes")


if __name__ == "__main__":
  main()
