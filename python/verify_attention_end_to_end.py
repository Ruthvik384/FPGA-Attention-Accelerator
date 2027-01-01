
import numpy as np

SCALE_CONST = 23170
Q16 = 65536

Q = np.array([
    [1, 0, 1, 0, 1, 0, 1, 0],
    [0, 1, 0, 1, 0, 1, 0, 1],
    [1, 1, 0, 0, 1, 1, 0, 0],
    [0, 0, 1, 1, 0, 0, 1, 1]
], dtype=np.int64)

K = np.array([
    [1, 0, 1, 0, 1, 0, 1, 0],
    [0, 1, 0, 1, 0, 1, 0, 1],
    [1, 1, 0, 0, 1, 1, 0, 0],
    [0, 0, 1, 1, 0, 0, 1, 1]
], dtype=np.int64)

V = np.array([
    [4, 8, 12, 16, 20, 24, 28, 32],
    [8, 12, 16, 20, 24, 28, 32, 36],
    [12, 16, 20, 24, 28, 32, 36, 40],
    [16, 20, 24, 28, 32, 36, 40, 44]
], dtype=np.int64)


def ideal_softmax(x):
    z = x - np.max(x, axis=1, keepdims=True)
    e = np.exp(z)
    return e / np.sum(e, axis=1, keepdims=True)


def hardware_softmax_row(row):
    # Match the current LUT's exp(-index / 16).
    differences = row - np.max(row)

    indices = []
    for d in differences:
        magnitude = max(0, -int(d))
        index = (magnitude + 2048) // 4096
        indices.append(min(index, 128))

    # Q0.16 LUT entries
    exp_lut = [
        int(round(np.exp(-i / 16.0) * Q16))
        for i in range(129)
    ]

    exp_values = np.array(
        [exp_lut[i] for i in indices],
        dtype=np.int64
    )

    exp_sum = int(np.sum(exp_values))

    probabilities = np.array([
        (int(e) << 16) // exp_sum
        for e in exp_values
    ], dtype=np.int64)

    return probabilities


# Stage 1: QK transpose
scores = Q @ K.T

# Stage 2: Fixed-point scaling
scaled = np.clip(
    scores * SCALE_CONST,
    -(2**31),
    2**31 - 1
).astype(np.int64)

# Stage 3: Hardware Softmax
P_hw = np.array([
    hardware_softmax_row(row)
    for row in scaled
])

# Stage 4: P x V
# Accumulation remains in Q16.16.
O_q16 = P_hw @ V

# Match a signed integer output using arithmetic shift.
O_hw = O_q16 >> 16

# Floating-point reference
scores_float = scores / np.sqrt(8.0)
P_float = ideal_softmax(scores_float)
O_float = P_float @ V

print("\nQK^T scores:")
print(scores)

print("\nScaled Q16.16 scores:")
print(scaled)

print("\nHardware probabilities Q0.16:")
print(P_hw)

print("\nExpected hardware output:")
print(O_hw)

print("\nIdeal floating-point output:")
print(np.round(O_float, 6))

print("\nHardware vs ideal error:")
print(np.round(O_hw - O_float, 6))

print("\nMAE:", np.mean(np.abs(O_hw - O_float)))
print("Maximum error:", np.max(np.abs(O_hw - O_float)))
