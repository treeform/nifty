#!/usr/bin/env python3
"""Check assembly routing, frozen provenance, and exact coverage validation."""
from contextlib import redirect_stderr, redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import shutil
import struct
import tempfile
from types import SimpleNamespace
from unittest.mock import patch

import run_path_fill as Run


def rejects(action, exception=Run.Bench.BenchmarkError):
    """Require invalid hosts, artifacts, and coverage to fail explicitly."""
    try:
        action()
    except exception:
        return
    raise AssertionError("Invalid benchmark data was accepted")


def nativeImage(architecture):
    """Supply a minimal Mach-O header for artifact dispatch tests."""
    machine = {"arm64": 0x0100000c, "amd64": 0x01000007}[architecture]
    return b"\xcf\xfa\xed\xfe" + struct.pack("<I", machine)


def protocol(size, repeat, masks, checksums):
    """Construct a complete oracle-matching timed protocol response."""
    lines = ["NIFTY_PATH_FILL_V1", f"size {size}", f"repeat {repeat}",
             "start_sec 1", "start_nsec 0", "end_sec 1", "end_nsec 1000",
             "clock_status 0 0"]
    lines += [f"fill_checksum {index} {checksums[index % 16]}"
              for index in range(repeat)]
    lines += [f"coverage {phase} " + "".join(chr(value + 97) for value in mask)
              for phase, mask in enumerate(masks)]
    return ("\n".join(lines) + "\n").encode()


def testBuild():
    """Freeze assembly and its provenance and reject the wrong CPU."""
    host = {"system": "Darwin", "physical_architecture": "arm64"}
    with tempfile.TemporaryDirectory() as temporary:
        directory = Path(temporary).resolve()
        assembly = b"// Frozen assembly.\n"
        manifest = b'{"origin":"test compiler"}'
        options = SimpleNamespace(output=directory, size=16, repeat=2,
                                  compiler=directory / "missing", opt="speed",
                                  cc="cc", timeout=1, hand_asm_bytes=assembly,
                                  hand_asm_manifest_bytes=manifest)
        commands = []
        artifact = nativeImage("arm64")

        def compileArtifact(command, timeout, env):
            """Capture the exact command and provide a bounded fake artifact."""
            commands.append(command)
            Path(command[command.index("-o") + 1]).write_bytes(artifact)
            return SimpleNamespace(stdout=b"", stderr=b""), 10

        with patch.object(Run.Bench, "runCommand", side_effect=compileArtifact), \
             redirect_stdout(io.StringIO()):
            result = Run.build("hand-asm", options, host, {})
            assert "-DPATH_FILL_HAND_ASM" in commands[-1]
            assert commands[-1][commands[-1].index("-arch") + 1] == "arm64"
            assert Path(result["assembly"]).read_bytes() == assembly
            assert Path(result["assembly_provenance"]).read_bytes() == manifest
            assert result["assembly_sha256"] == hashlib.sha256(assembly).hexdigest()
            assert result["provenance_sha256"] == hashlib.sha256(manifest).hexdigest()
            assert result["provenance"] == json.loads(manifest)
            assert result["execution_architecture"] == "arm64"
            assert len(result["execution_command"]) == 1
            artifact = nativeImage("amd64")
            rejects(lambda: Run.build("hand-asm", options, host, {}))
            artifact = b"not an executable"
            rejects(lambda: Run.build("hand-asm", options, host, {}))


def testHosts():
    """Reject unsupported and translated hosts before invoking a build."""
    native = dict(system="Darwin", physical_architecture="arm64",
                  process_architecture="arm64", runner_translated=False,
                  rosetta_available=True)
    assert Run.handAsmSupported(native)
    with tempfile.TemporaryDirectory() as temporary:
        arguments = ["--backend", "hand-asm", "--size", "16",
                     "--output", str(Path(temporary) / "unused")]
        for changes in (dict(system="Linux"), dict(system="Windows"),
                        dict(physical_architecture="amd64"),
                        dict(process_architecture="amd64"),
                        dict(runner_translated=True)):
            host = dict(native, **changes)
            assert not Run.handAsmSupported(host)
            with patch.object(Run.Bench, "hostInfo", return_value=host), \
                 patch.object(Run.shutil, "which", return_value="cc"), \
                 patch.object(Run, "build", side_effect=AssertionError("Unexpected build")), \
                 redirect_stderr(io.StringIO()):
                rejects(lambda: Run.main(arguments), SystemExit)


def testReports():
    """Reject corrupt warmups and preserve frozen inputs in successful reports."""
    size, repeat = 16, 2
    masks = Run.reference(size)
    checksums = [sum(value * (index + 1) for index, value in enumerate(mask))
                 for mask in masks]
    valid = protocol(size, repeat, masks, checksums)
    host = dict(system="Darwin", physical_architecture="arm64",
                process_architecture="arm64", runner_translated=False,
                rosetta_available=True)
    with tempfile.TemporaryDirectory() as temporary:
        directory = Path(temporary).resolve()
        assembly = directory / "custom.S"
        manifest = directory / "path_fill_manifest.json"
        assembly.write_bytes(b"// Test assembly.\n")
        manifest.write_text('{"origin":"test"}')
        output = directory / "output"
        arguments = ["--backend", "hand-asm,hand-c", "--size", str(size),
                     "--repeat", str(repeat), "--samples", "1", "--warmups", "1",
                     "--compiler", str(directory / "missing-nifty"),
                     "--hand-asm-source", str(assembly), "--output", str(output)]
        emitted = valid
        executed = []

        def execute(command, timeout, env):
            """Separate fake compilation from deterministic workload execution."""
            if "-o" in command:
                Path(command[command.index("-o") + 1]).write_bytes(nativeImage("arm64"))
                return SimpleNamespace(stdout=b"", stderr=b""), 100
            executed.append(command)
            return SimpleNamespace(stdout=emitted, stderr=b""), 2000

        with patch.object(Run.Bench, "hostInfo", return_value=host), \
             patch.object(Run.shutil, "which", return_value="cc"), \
             patch.object(Run.Bench, "runCommand", side_effect=execute), \
             patch.object(Run.Bench, "optionalCommand", return_value="test cc"), \
             redirect_stdout(io.StringIO()):
            report = Run.main(arguments)
            assert len(executed) == 4
            assert report["sample_order"] == [["hand-asm", "hand-c"], ["hand-c", "hand-asm"]]
            assert str(assembly) in report["source_sha256"]
            assert str(manifest) in report["source_sha256"]
            assert not any("missing-nifty" in name for name in report["source_sha256"])
            assert json.loads((output / "results.json").read_text()) == report
            assert "Hand ASM (ARM64)" in (output / "results.md").read_text()
            assert (output / "path_fill.png").is_file()
            for corrupted in (valid.replace(b"clock_status 0 0", b"clock_status 0 1"),
                              valid.replace(b"fill_checksum 0 ", b"fill_checksum 0 9", 1),
                              valid.replace(b"coverage 15 a", b"coverage 15 b", 1)):
                assert corrupted != valid
                emitted = corrupted
                rejects(lambda: Run.main(arguments))
                assert not (output / "results.json").exists()
                assert not (output / "results.md").exists()
                assert not (output / "path_fill.png").exists()
            emitted = valid
            # A native macOS default starts with Hand ASM.
            compiler = directory / "nifty"
            compiler.write_bytes(nativeImage("arm64"))
            defaults = ["--size", "16", "--repeat", "2", "--samples", "1", "--warmups", "0",
                        "--compiler", str(compiler), "--hand-asm-source", str(assembly),
                        "--output", str(output)]
            report = Run.main(defaults)
            assert [row["backend"] for row in report["results"]] == ["hand-asm", "hand-c", "c", "arm64"]


def testStandalone():
    """Check complete C and ASM masks at an odd size without a Nifty compiler."""
    host = Run.Bench.hostInfo()
    cc = shutil.which("gcc" if host["system"] == "Windows" else "cc")
    assembly = Run.Bench.defaultHandAsmSource("path_fill", host)
    if not Run.handAsmSupported(host) or not cc or not assembly.is_file():
        print("SKIP real path assembly: supported native toolchain unavailable")
        return
    with tempfile.TemporaryDirectory(prefix="nifty-path-runner-") as temporary:
        report = Run.main(["--backend", "hand-asm,hand-c", "--size", "17",
                           "--repeat", "2", "--samples", "1", "--warmups", "0",
                           "--compiler", str(Path(temporary) / "missing"),
                           "--cc", cc, "--output", temporary])
        assert len(report["results"]) == 2
        assert all(result["execution_architecture"] == host["physical_architecture"] for result in report["results"])
        assert len(report["coverage_sha256"]) == 16


if __name__ == "__main__":
    testBuild()
    testHosts()
    testReports()
    testStandalone()
    print("Path-fill assembly routing, provenance, artifacts and coverage passed")
