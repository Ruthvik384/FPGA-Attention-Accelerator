
import numpy as np

# Generate reproducible random INT8 matrices
rng = np.random.default_rng(42)

Q = rng.integers(-128, 128, size=(4, 8), dtype=np.int8)
K = rng.integers(-128, 128, size=(4, 8), dtype=np.int8)

# Convert to INT32 before multiplication
S = Q.astype(np.int32) @ K.astype(np.int32).T

print("Q Matrix:\n", Q)
print("\nK Matrix:\n", K)
print("\nExpected Score Matrix:\n", S)
