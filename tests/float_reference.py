"""Check float_corpus.txt independently, or emit a larger pair of fixtures.

Run with Python 3.9+ and no dependencies. Nifty's normal test runners need
only the checked-in golden file. An optional fresh output directory gets a
second seed with 1,025 iterations for a longer differential test.
"""

import math
import struct
import sys
from fractions import Fraction
from pathlib import Path


def rounded(value, width, *, root=False):
    """Round an exact rational (or its square root) to IEEE nearest-even."""
    if isinstance(value, float) and not math.isfinite(value):
        return value
    if not value:
        return float(value)
    fraction_bits, bias = (23, 127) if width == 32 else (52, 1023)
    x = abs(Fraction(value))
    exponent = x.numerator.bit_length() - x.denominator.bit_length()
    if x < Fraction(2) ** exponent:
        exponent -= 1
    if root:
        exponent //= 2
    # Subnormals have a fixed unit. For sqrt, compare the input with
    # the squared midpoint instead of approximating a root in host math.
    unit = Fraction(2) ** (max(1 - bias, exponent) - fraction_bits)
    power = 2 if root else 1
    scaled = x / unit**power
    lower = math.isqrt(int(scaled)) if root else int(scaled)
    midpoint = Fraction(2 * lower + 1, 2) ** power
    if scaled > midpoint or (scaled == midpoint and lower % 2):
        lower += 1
    exact = lower * unit
    # Only convert to host double once the value is representable.
    result = math.inf if exact >= 2 ** (bias + 1) else float(exact)
    return -result if value < 0 else result


def rational(x):
    return Fraction(x) if math.isfinite(x) else x


def word(value, width):
    if math.isnan(value):
        return bytes.fromhex("0000c07f" if width == 32 else "000000000000f87f")
    return struct.pack("<f" if width == 32 else "<d", value)


def integer(value):
    return struct.pack("<q", max(-(2**63), min(2**63 - 1, int(value))))


def pair(a, b, width):
    # Neither seed has a zero operand. Signs of underflowed results matter.
    assert a != 0 and b != 0
    a, b = rational(a), rational(b)
    total = rounded(a + b, width)
    product = rounded(a * b, width)
    values = (
        total, rounded(a - b, width), product, rounded(a / b, width),
        rounded(rational(total) - a, width),
        rounded(rational(product) + a, width),
        rounded(abs(a), width, root=True), rounded(-b, width),
    )
    return b"".join(word(x, width) for x in values).hex()


def records(state, count):
    for magnitude in (
        16777217, 16777219, 9007199254740993, 9007199254740995,
        4611686293305294847, 4611686293305294848, 4611686293305294849,
        9223372036854775807,
    ):
        for n in (magnitude, -magnitude):
            single, wide = rounded(n, 32), rounded(n, 64)
            yield (word(single, 32) + word(wide, 64) + word(rounded(wide, 32), 32)
                   + integer(single) + integer(wide)).hex()
    for _ in range(count):
        data = bytearray()
        for _ in range(6):
            state = (state * 1664525 + 1013904223) & 0xFFFFFFFF
            data.extend(struct.pack("<I", state))
        a, b, x, y = struct.unpack("<ffdd", data)
        yield pair(a, b, 32)
        yield pair(x, y, 64)
    for width, exponent in ((32, -149), (64, -1074)):
        for n in (1, -3):
            yield pair(n * 2.0**exponent, 2, width)


def golden(seed, count):
    return ("\n".join(records(seed, count)) + "\n").encode("ascii")


if __name__ == "__main__":
    fixture = Path(__file__).parent / "scripts" / "float_corpus.nifty"
    if len(sys.argv) > 2:
        sys.exit("Usage: python tests/float_reference.py [OUTPUT_DIR]")
    if fixture.with_suffix(".txt").read_bytes() != golden(0x53454544, 33):
        sys.exit("float_corpus.txt differs from the exact reference")
    print("Exact float corpus verified")
    if len(sys.argv) == 2:
        source = fixture.read_bytes()
        output = Path(sys.argv[1]) / "stress.nifty"
        with output.open("xb") as file:
            file.write(source.replace(b"0 ..< 33:", b"0 ..< 1025:")
                       .replace(b"0x53454544", b"0x123abcde"))
        with output.with_suffix(".txt").open("xb") as file:
            file.write(golden(0x123ABCDE, 1025))
        print(output)
