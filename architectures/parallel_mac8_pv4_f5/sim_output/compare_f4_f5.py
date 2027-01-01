from pathlib import Path

F4 = Path("../parallel_mac8_pv4_f4/sim_output")
F5 = Path("sim_output")

COUNT = 1000

inputs4 = (F4 / "f4_inputs.txt").read_text().split()
inputs5 = (F5 / "f5_inputs.txt").read_text().split()

assert len(inputs4) == 3 * COUNT
assert inputs4 == inputs5, "Input matrices differ"

lut4 = (F4 / "f4_lut.txt").read_text().split()
lut5 = (F5 / "f5_lut.txt").read_text().split()

assert len(lut4) == 258
assert lut4 == lut5, "LUT mismatch"

r4 = (F4 / "f4_results.txt").read_text().splitlines()
r5 = (F5 / "f5_results.txt").read_text().splitlines()

assert len(r4) == COUNT, "Incorrect F4 result count"
assert len(r5) == COUNT, "Incorrect F5 result count"

mismatches = {
    "Overflow": 0,
    "Scores": 0,
    "Scaled scores": 0,
    "Probabilities": 0,
    "Outputs": 0
}

cycles4 = set()
cycles5 = set()

for i, (line4, line5) in enumerate(zip(r4, r5)):

    a = line4.split()
    b = line5.split()

    assert len(a) == len(b) == 7
    assert int(a[0]) == int(b[0]) == i

    cycles4.add(int(a[1]))
    cycles5.add(int(b[1]))

    for j, name in enumerate(mismatches, start=2):

        base = 10 if j == 2 else 16

        if int(a[j], base) != int(b[j], base):
            mismatches[name] += 1

assert cycles4 == {6400}, "Unexpected F4 latency"
assert cycles5 == {2370}, "Unexpected F5 latency"

c4 = next(iter(cycles4))
c5 = next(iter(cycles5))

reduction = 100 * (c4 - c5) / c4
speedup = c4 / c5

print("=" * 55)
print("F4 VS F5 REGRESSION COMPARISON")
print("=" * 55)

print(f"Test cases: {COUNT}")
print("Identical input matrices: PASS")
print("Identical exponential LUT: PASS")

for name, value in mismatches.items():
    print(f"{name:20s}: {value} mismatched cases")

print(f"F4 latency: {c4} cycles")
print(f"F5 latency: {c5} cycles")
print(f"Cycle reduction: {reduction:.2f}%")
print(f"Cycle speedup: {speedup:.3f}x")

print("=" * 55)

if any(mismatches.values()):
    raise SystemExit("BIT-EXACT COMPARISON FAILED")

print("BIT-EXACT COMPARISON PASSED")
print("=" * 55)

