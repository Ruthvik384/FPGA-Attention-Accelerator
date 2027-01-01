
import numpy as np
import math

# -----------------------------------
# Hardware specifications
# -----------------------------------
SCALE = 65536
LUT_SIZE = 129
LUT_STEP = 1 / 16

# -----------------------------------
# 1. Ideal floating-point Softmax
# -----------------------------------
def softmax_float(x):
    x = np.array(x, dtype=np.float64)

    # Numerical stability
    x = x - np.max(x)

    exp_x = np.exp(x)

    return exp_x / np.sum(exp_x)


# -----------------------------------
# 2. Generate hardware exponential LUT
# -----------------------------------
exp_lut = [
    round(math.exp(-i / 16) * SCALE)
    for i in range(LUT_SIZE)
]


# -----------------------------------
# 3. Hardware-equivalent Softmax
# -----------------------------------
def softmax_fixed(x):

    # Convert inputs to signed Q16.16
    x_fixed = [
        int(round(float(v) * SCALE))
        for v in x
    ]

    max_val = max(x_fixed)

    exp_values = []

    for value in x_fixed:

        # Subtract maximum
        diff = value - max_val

        # Same nearest-index calculation as RTL
        magnitude = -diff
        index = (magnitude + 2048) >> 12

        # Clamp LUT index to [0,128]
        index = min(index, 128)

        exp_values.append(exp_lut[index])

    exp_sum = sum(exp_values)

    # Verilog unsigned integer division truncates
    probabilities = [
        (e * SCALE) // exp_sum
        for e in exp_values
    ]

    return np.array(probabilities, dtype=np.int64)


# -----------------------------------
# 4. Test vectors
# -----------------------------------
test_vectors = [
    [0, 0, 0, 0],
    [1, 2, 3, 4],
    [-1, 0, 1, 2],
    [-8, -4, 0, 4]
]


# -----------------------------------
# 5. Compare results
# -----------------------------------
for test_num, x in enumerate(test_vectors, start=1):

    ideal = softmax_float(x)

    hardware_int = softmax_fixed(x)

    hardware_float = hardware_int / SCALE

    absolute_error = np.abs(
        ideal - hardware_float
    )

    print("\n" + "=" * 55)
    print(f"TEST CASE {test_num}")
    print("=" * 55)

    print("Input:", x)

    print("\nIdeal Softmax:")
    print(np.round(ideal, 8))

    print("\nHardware Q0.16 integers:")
    print(hardware_int)

    print("\nHardware probabilities:")
    print(np.round(hardware_float, 8))

    print("\nProbability sum:")
    print(np.sum(hardware_float))

    print("\nMaximum absolute error:")
    print(np.max(absolute_error))

    print("\nMean absolute error:")
    print(np.mean(absolute_error))

print("\nVerification completed.")
