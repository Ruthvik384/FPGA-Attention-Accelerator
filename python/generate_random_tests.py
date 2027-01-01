
import numpy as np
from pathlib import Path

NUM_TESTS = 10
rng = np.random.default_rng(42)

out_dir = Path("sim_output/random_tests")
out_dir.mkdir(parents=True, exist_ok=True)

for test_id in range(NUM_TESTS):

    # Start with small signed values to avoid
    # score saturation while testing signed arithmetic.
    Q = rng.integers(-3, 4, size=(4, 8), dtype=np.int16)
    K = rng.integers(-3, 4, size=(4, 8), dtype=np.int16)
    V = rng.integers(-20, 21, size=(4, 8), dtype=np.int16)

    # Write each element as an unsigned 8-bit hex word.
    def write_hex(matrix, filename):
        with open(filename, "w") as f:
            for value in matrix.flatten():
                f.write(f"{int(value) & 0xFF:02x}\n")

    write_hex(Q, out_dir / f"q_{test_id}.mem")
    write_hex(K, out_dir / f"k_{test_id}.mem")
    write_hex(V, out_dir / f"v_{test_id}.mem")

    print(f"Generated test {test_id}")

print("\nAll random test matrices generated.")
