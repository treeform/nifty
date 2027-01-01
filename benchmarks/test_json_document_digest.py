#!/usr/bin/env python3
"""Check the benchmark digest against scalar bytes and Python JSON values."""
import argparse
import json
import os
from pathlib import Path
import random
import subprocess
import tempfile

import run_json_tree as Oracle

Root = Path(__file__).resolve().parent.parent
Modulus = 1000000007


def quoted(text):
    """Encode a UTF-8 Nifty string using only its supported escapes."""
    for old, new in (("\\", "\\\\"), ('"', '\\"'), ("\n", "\\n"),
                     ("\r", "\\r"), ("\t", "\\t"), ("\0", "\\0")):
        text = text.replace(old, new)
    return '"' + text + '"'


def scalar(data, seed):
    """Use one modulo per byte, including the final zero delimiter."""
    for byte in data + b"\0":
        seed = (seed * 257 + byte) % Modulus
    return seed


def fixtures():
    """Exercise batch boundaries, all byte values, keys, and nesting."""
    state = 17
    data = bytearray(range(256))
    for _ in range(4097):
        state = (state * 1664525 + 1013904223) % 4294967296
        data.append(state // 16777216)
    seeds = [0, 1, 257, Modulus - 2, Modulus - 1]
    expected = [scalar(data[begin:begin + length], seed)
                for seed in seeds for begin in range(5) for length in range(69)]
    expected += [scalar(data[3:4353], seed) for seed in seeds]
    expected += [-1] * 4
    body = ["proc runText() =", "  var bytes: string",
            "  for byte in 0 ..< 256:", "    discard bytes.addByte(byte)",
            "  var state: 0 .. 4294967295 = 17", "  for i in 0 ..< 4097:",
            "    state = (state * 1664525 + 1013904223) % 4294967296",
            "    discard bytes.addByte(state / 16777216)",
            "  var seeds: array[5, 0 .. 1000000006]"]
    body += [f"  seeds[{i}] = {seed}" for i, seed in enumerate(seeds)]
    body += ["  for index in 0 ..< 5:", "    for begin in 0 ..< 5:",
             "      for length in 0 ..< 69:",
             "        echo documentDigestTextBody(bytes, begin, begin + length, seeds[index])",
             "  for index in 0 ..< 5:",
             "    echo documentDigestTextBody(bytes, 3, 4353, seeds[index])",
             "  echo documentDigestTextBody(bytes, -1, 0, 0)",
             "  echo documentDigestTextBody(bytes, 1, 0, 0)",
             "  echo documentDigestTextBody(bytes, 0, -1, 0)",
             "  echo documentDigestTextBody(bytes, 0, 4354, 0)", "",
             "proc inspect(text: string) =", "  var doc: JsonDocument",
             "  var error: JsonError", "  if parseJsonDocument(text, doc, error):",
             "    echo digestDocument(doc)", "  else:", "    echo -1", "",
             "proc runDocuments() ="]
    corpus = ["null", "true", "false", "-0", "9007199254740993", "-12.50e+2",
              "[]", "{}", '""', '{"":[],"":{},"x":[true,false,null]}',
              '{"a\\u0000b":"\\u0000\\u00e9\\uD83D\\uDE03"}',
              '[' * 128 + '"tail"' + ']' * 128]
    corpus += [json.dumps("x" * size) for size in (1, 2, 3, 4, 5, 7, 8, 9, 65, 4097)]
    # Drain several container ends before a sibling, not just at document end.
    for depth in (1, 2, 5, 16, 128):
        corpus += [
            "[" + "[" * depth + '"tail"' + "]" * depth + ',true,[],{},[false]]',
            '{"chain":' + '{"k":' * depth + '[]' + "}" * depth +
            ',"after":[{},[],null]}',
        ]
    rng = random.Random(672)

    def value(depth):
        """Create independent nested values with varied UTF-8 text lengths."""
        choices = [None, False, True, rng.randrange(-100000, 100000),
                   "".join(rng.choice("abé𝄞\0\n") for _ in range(rng.randrange(18)))]
        if depth:
            choices += [[value(depth - 1) for _ in range(rng.randrange(4))],
                        {"key" + str(i): value(depth - 1) for i in range(rng.randrange(4))}]
        return rng.choice(choices)

    corpus += [json.dumps(value(3), ensure_ascii=True, separators=(",", ":"))
               for _ in range(120)]
    for text in corpus:
        parsed = json.loads(text, parse_int=Oracle.Number,
                            parse_float=Oracle.Number, object_pairs_hook=Oracle.Object)
        expected.append(Oracle.digest(parsed))
        body.append("  inspect(" + quoted(text) + ")")
    # The traversal shortcuts must keep rejecting malformed node ranges.
    malformed = [
        ("[]", 0, "after", 0),
        ("[]", 0, "after", 2),
        ("[[]]", 1, "after", 1),
        ("[[]]", 1, "after", 3),
        ('"abc"', 0, "offset", -1),
        ('"abc"', 0, "limit", -1),
        ('"abc"', 0, "limit", 9223372036854775807),
        ('{"key":"value"}', 1, "nameOffset", 9223372036854775807),
        ('{"key":"value"}', 1, "nameLimit", -1),
        ('{"key":"value"}', 1, "nameLimit", 9223372036854775807),
    ]
    body += ["", "proc runMalformedDocuments() ="]
    for text, index, field, replacement in malformed:
        body += ["  block:", "    var doc: JsonDocument", "    var error: JsonError",
                 "    if parseJsonDocument(" + quoted(text) + ", doc, error):",
                 f"      if doc.nodes.len > {index}:",
                 f"        doc.nodes[{index}].{field} = {replacement}",
                 "        echo digestDocument(doc)"]
        expected.append(-1)
    body += ["", "thread main() =", "  runText()", "  runDocuments()",
             "  runMalformedDocuments()", ""]
    return "\n".join(body), expected


def execute(command):
    """Return successful process output or show the complete diagnostic."""
    result = subprocess.run(command, capture_output=True, text=True, timeout=180)
    assert result.returncode == 0, (command, result.stdout, result.stderr)
    return result.stdout


def main():
    """Compile real C/native/interpreter programs and compare every result."""
    parser = argparse.ArgumentParser(description=__doc__)
    suffix = ".exe" if os.name == "nt" else ""
    parser.add_argument("--compiler", type=Path, default=Root / ("nifty" + suffix))
    options = parser.parse_args()
    compiler = str(options.compiler.resolve())
    benchmark = (Root / "benchmarks/json_document.nifty").read_text()
    routines = benchmark[benchmark.index("func feed("):benchmark.index("proc parseAndConsume(")]
    body, expected = fixtures()
    with tempfile.TemporaryDirectory(prefix="nifty-json-digest-") as temporary:
        directory = Path(temporary)
        source = directory / "digest.nifty"
        source.write_text('import "' + (Root / "lib/jsondoc").as_posix() + '"\n\n' + routines + body,
                          encoding="utf-8", newline="\n")
        # The benchmark now enforces the seed range in its function signature.
        for seed in (-1, Modulus):
            invalid = directory / "invalid_seed.nifty"
            invalid.write_text(routines[routines.index("func documentDigestTextBody("):
                                        routines.index("proc digestDocument(")] +
                               f'thread main() =\n  echo documentDigestTextBody("", 0, 0, {seed})\n',
                               encoding="utf-8", newline="\n")
            rejected = subprocess.run([compiler, "interpret", invalid], capture_output=True,
                                      text=True, timeout=60)
            assert rejected.returncode != 0 and "1000000006" in rejected.stderr, rejected
        backends = ["c", Oracle.Ray.hostInfo()["physical_architecture"], "interp"]
        for backend in backends:
            for mode in ("none", "speed"):
                executable = directory / (backend + "-" + mode + suffix)
                if backend == "interp":
                    output = execute([compiler, "interpret", str(source), "--opt:" + mode])
                else:
                    execute([compiler, "build", str(source), "--backend:" + backend,
                             "--opt:" + mode, "-o", str(executable)])
                    output = execute([str(executable)])
                actual = [int(line) for line in output.splitlines()]
                assert actual == expected, (backend, mode, next(
                    ((i, old, new) for i, (old, new) in enumerate(zip(expected, actual))
                     if old != new), (len(expected), len(actual))))
                print(f"JSON digest {backend}/{mode}: {len(expected)} checks passed")


if __name__ == "__main__":
    main()
