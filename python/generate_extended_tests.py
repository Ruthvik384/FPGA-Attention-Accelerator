import numpy as np
from pathlib import Path

NUM_TESTS = 100
N = 4
D = 8

OUT_DIR = Path("sim_output/extended")
OUT_DIR.mkdir(parents=True, exist_ok=True)

rng = np.random.default_rng(42)


def floating_attention(Q, K, V):

    Q = Q.astype(np.float64)
    K = K.astype(np.float64)
    V = V.astype(np.float64)

    scores = (Q @ K.T) / np.sqrt(D)

    scores = scores - np.max(
        scores, axis=1, keepdims=True
    )

    exp_scores = np.exp(scores)

    probabilities = exp_scores / np.sum(
        exp_scores, axis=1, keepdims=True
    )

    output = probabilities @ V

    return output


def pack_matrix(matrix):

    packed = 0

    for i, value in enumerate(matrix.flatten()):
        packed |= (int(value) & 0xFF) << (8 * i)

    return f"{packed:064x}"


Q_tests = []
K_tests = []
V_tests = []
float_outputs = []
categories = []

for test in range(NUM_TESTS):

    if test < 40:

        category = "Small random"

        Q = rng.integers(-4, 5, (N, D))
        K = rng.integers(-4, 5, (N, D))
        V = rng.integers(-16, 17, (N, D))

    elif test < 60:

        category = "Medium random"

        Q = rng.integers(-16, 17, (N, D))
        K = rng.integers(-16, 17, (N, D))
        V = rng.integers(-64, 65, (N, D))

    elif test < 90:

        category = "Full INT8 range"

        Q = rng.integers(-128, 128, (N, D))
        K = rng.integers(-128, 128, (N, D))
        V = rng.integers(-128, 128, (N, D))

    elif test == 90:

        category = "All zero"

        Q = np.zeros((N, D), dtype=int)
        K = np.zeros((N, D), dtype=int)
        V = np.zeros((N, D), dtype=int)

    elif test == 91:

        category = "Maximum INT8"

        Q = np.full((N, D), 127)
        K = np.full((N, D), 127)
        V = np.full((N, D), 127)

    elif test == 92:

        category = "Minimum INT8"

        Q = np.full((N, D), -128)
        K = np.full((N, D), -128)
        V = np.full((N, D), -128)

    elif test == 93:

        category = "Opposite signs"

        Q = np.full((N, D), 127)
        K = np.full((N, D), -128)
        V = rng.integers(-128, 128, (N, D))

    elif test == 94:

        category = "Uniform attention"

        Q = np.zeros((N, D), dtype=int)
        K = rng.integers(-128, 128, (N, D))
        V = rng.integers(-128, 128, (N, D))

    elif test == 95:

        category = "Identical key rows"

        Q = rng.integers(-8, 9, (N, D))
        key = rng.integers(-8, 9, (1, D))
        K = np.repeat(key, N, axis=0)
        V = rng.integers(-32, 33, (N, D))

    elif test == 96:

        category = "Dominant score"

        Q = np.full((N, D), 127)
        K = np.full((N, D), -128)
        K[0] = 127
        V = rng.integers(-128, 128, (N, D))

    elif test == 97:

        category = "Zero value matrix"

        Q = rng.integers(-128, 128, (N, D))
        K = rng.integers(-128, 128, (N, D))
        V = np.zeros((N, D), dtype=int)

    elif test == 98:

        category = "Alternating extremes"

        Q = np.resize([127, -128], (N, D))
        K = np.resize([-128, 127], (N, D))
        V = np.resize([127, -128], (N, D))

    else:

        category = "Constant value"

        Q = rng.integers(-8, 9, (N, D))
        K = rng.integers(-8, 9, (N, D))
        V = np.full((N, D), 10)

    Q_tests.append(Q)
    K_tests.append(K)
    V_tests.append(V)

    float_outputs.append(
        floating_attention(Q, K, V)
    )

    categories.append(category)


for name, matrices in [
    ("Q", Q_tests),
    ("K", K_tests),
    ("V", V_tests)
]:

    with open(OUT_DIR / f"{name}_tests.hex", "w") as f:

        for matrix in matrices:
            f.write(pack_matrix(matrix) + "\n")


np.savez(
    OUT_DIR / "reference_data.npz",
    Q=np.array(Q_tests),
    K=np.array(K_tests),
    V=np.array(V_tests),
    floating_output=np.array(float_outputs),
    categories=np.array(categories)
)

print("=" * 50)
print("EXTENDED ATTENTION TEST GENERATION")
print("=" * 50)

print("Total tests:", NUM_TESTS)
print("Output elements per test:", N * D)
print("Total output elements:", NUM_TESTS * N * D)

for category in dict.fromkeys(categories):

    print(
        category,
        ":",
        categories.count(category)
    )

print("\nFiles generated in:", OUT_DIR)
print("TEST GENERATION COMPLETE")