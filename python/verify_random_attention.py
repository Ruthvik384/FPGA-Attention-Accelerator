
import numpy as np
from pathlib import Path

ROOT = Path("sim_output/random_tests")
NUM_TESTS = 10
Q16 = 65536
SCALE_CONST = 23170


def read_matrix(filename):
    values = np.loadtxt(filename, dtype=np.int64)
    # Convert unsigned 8-bit hex values to signed INT8
    values = np.where(values >= 128, values - 256, values)
    return values.reshape(4, 8)


def read_hex_matrix(filename):
    with open(filename) as f:
        values = [
            int(line.strip(), 16)
            for line in f if line.strip()
        ]
    values = np.array(values, dtype=np.int64)
    values = np.where(values >= 128, values - 256, values)
    return values.reshape(4, 8)


def hardware_softmax(scores):
    probabilities = np.zeros((4, 4), dtype=np.int64)

    for row in range(4):
        x = scores[row]
        maximum = np.max(x)

        exp_values = []

        for value in x:
            diff = int(maximum - value)
            index = min((diff + 2048) // 4096, 128)

            exp_value = round(
                np.exp(-index / 16.0) * Q16
            )
            exp_values.append(exp_value)

        exp_values = np.array(exp_values, dtype=np.int64)
        exp_sum = np.sum(exp_values)

        probabilities[row] = (
            exp_values * Q16
        ) // exp_sum

    return probabilities


def reference_attention(Q, K, V):

    # QK transpose
    scores = Q @ K.T

    # Scaling to Q16.16
    scaled = np.clip(
        scores * SCALE_CONST,
        -(2**31),
        2**31 - 1
    )

    # Fixed-point Softmax
    P = hardware_softmax(scaled)

    # Attention x V
    O_q16 = P @ V

    # Nearest integer for nonnegative values.
    # Negative rounding must be checked against RTL.
    O = (O_q16 + 32768) // Q16

    return O


total_errors = 0
total_elements = 0

for test_id in range(NUM_TESTS):

    Q = read_hex_matrix(ROOT / f"q_{test_id}.mem")
    K = read_hex_matrix(ROOT / f"k_{test_id}.mem")
    V = read_hex_matrix(ROOT / f"v_{test_id}.mem")

    expected = reference_attention(Q, K, V)

    actual = np.loadtxt(
        ROOT / f"output_{test_id}.txt",
        dtype=np.int64
    ).reshape(4, 8)

    errors = actual - expected
    mismatches = np.count_nonzero(errors)

    total_errors += mismatches
    total_elements += 32

    print(f"\nTEST {test_id}")
    print("Mismatches:", mismatches)
    print("Maximum Error:", np.max(np.abs(errors)))

    if mismatches:
        print("Expected:")
        print(expected)
        print("RTL:")
        print(actual)

print("\n===================================")
print("FINAL VERIFICATION SUMMARY")
print("===================================")
print("Total elements:", total_elements)
print("Total mismatches:", total_errors)

if total_errors == 0:
    print("TEST PASSED: Randomized Attention")
else:
    print("TEST FAILED: Numerical mismatches")
    raise SystemExit(1)
