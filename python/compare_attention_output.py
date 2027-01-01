
import numpy as np

SCALE = 65536

# Probabilities captured from the current RTL simulation
P = np.array([
    [29215,  6939, 14690, 14690],
    [ 6939, 29215, 14690, 14690],
    [14690, 14690, 29215,  6939],
    [14690, 14690,  6939, 29215]
], dtype=np.int64)

V = np.array([
    [4, 8, 12, 16, 20, 24, 28, 32],
    [8, 12, 16, 20, 24, 28, 32, 36],
    [12, 16, 20, 24, 28, 32, 36, 40],
    [16, 20, 24, 28, 32, 36, 40, 44]
], dtype=np.int64)

# Hardware-equivalent matrix multiplication
O_q16 = P @ V

# Nearest-integer rounding for these nonnegative values
O_expected = (O_q16 + 32768) // SCALE

# Read the actual Verilog output
O_rtl = np.loadtxt(
    "sim_output/rtl_attention_output.txt",
    dtype=np.int64
).reshape(4, 8)

print("\nExpected Output:")
print(O_expected)

print("\nRTL Output:")
print(O_rtl)

errors = O_rtl - O_expected

print("\nDifference Matrix:")
print(errors)

print("\nMaximum Absolute Error:", np.max(np.abs(errors)))
print("Mean Absolute Error:", np.mean(np.abs(errors)))

if np.array_equal(O_expected, O_rtl):
    print("\nTEST PASSED: All 32 outputs match!")
else:
    print("\nTEST FAILED: Output mismatch!")
    raise SystemExit(1)
