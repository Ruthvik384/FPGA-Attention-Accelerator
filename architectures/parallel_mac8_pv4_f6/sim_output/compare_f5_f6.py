from pathlib import Path

N = 1000

f5 = Path("../parallel_mac8_pv4_f5/sim_output")
f6 = Path("sim_output")


def rows(folder, filename):

    return [
        line.split()
        for line in
        (folder / filename).read_text().splitlines()
    ]


def check(condition, message):

    if not condition:
        raise SystemExit("FAIL: " + message)


# Verify identical input matrices.

inputs5 = rows(f5, "f5_inputs.txt")
inputs6 = rows(f6, "f6_inputs.txt")

check(
    len(inputs5) == len(inputs6) == N,
    "Input count mismatch"
)

check(
    inputs5 == inputs6,
    "Input vector mismatch"
)


# Verify identical exponential LUT.

lut5 = rows(f5, "f5_lut.txt")
lut6 = rows(f6, "f6_lut.txt")

check(
    len(lut5) == len(lut6) == 129,
    "LUT length mismatch"
)

check(
    lut5 == lut6,
    "LUT contents mismatch"
)


# Load regression results.

r5 = rows(f5, "f5_results.txt")
r6 = rows(f6, "f6_results.txt")

check(
    len(r5) == len(r6) == N,
    "Result count mismatch"
)

names = [
    "Overflow",
    "Scores",
    "Scaled scores",
    "Probabilities",
    "Outputs"
]

bad = [0] * 5

for i, (x, y) in enumerate(zip(r5, r6)):

    check(
        len(x) == len(y) == 7,
        f"Record format error at case {i}"
    )

    check(
        int(x[0]) == int(y[0]) == i,
        f"Case index mismatch at {i}"
    )

    check(
        int(x[1]) == 2370,
        f"F5 latency mismatch at {i}"
    )

    check(
        int(y[1]) == 2402,
        f"F6 latency mismatch at {i}"
    )

    check(
        x[2] in ("0", "1") and y[2] in ("0", "1"),
        f"Invalid overflow flag at {i}"
    )

    for j in range(5):

        if int(x[j+2], 16) != int(y[j+2], 16):
            bad[j] += 1


# Final comparison report.

print("=" * 55)
print("F5 VS F6 REGRESSION COMPARISON")
print("=" * 55)

print(f"Test cases: {N}")
print("Identical input matrices: PASS")
print("Identical exponential LUT: PASS")

for name, mismatches in zip(names, bad):

    print(
        f"{name:20s}: "
        f"{mismatches} mismatched cases"
    )

latency_f5 = 2370
latency_f6 = 2402

overhead = (
    (latency_f6 - latency_f5)
    / latency_f5
) * 100

print(f"F5 latency: {latency_f5} cycles")
print(f"F6 latency: {latency_f6} cycles")
print(f"Cycle overhead: {overhead:.2f}%")

print("=" * 55)

check(
    not any(bad),
    "Numerical mismatch detected"
)

print("BIT-EXACT COMPARISON PASSED")
print("=" * 55)