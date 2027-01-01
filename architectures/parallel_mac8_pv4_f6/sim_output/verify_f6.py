import argparse
import csv
import math
import random

from collections import defaultdict
from pathlib import Path


DIR = Path("sim_output")

COUNT = 1000
N = 32
D = 8

SCALE = 65536
COEFF = 23170
SEED = 20261222
EXPECTED_CYCLES = 2402


# ==============================================
# Test case generation
# ==============================================

def cases():

    rng = random.Random(SEED)

    def mat(lo, hi):
        return [
            rng.randint(lo, hi)
            for _ in range(N * D)
        ]

    eye = [
        int((i // D) % D == i % D)
        for i in range(N * D)
    ]

    yield "one_hot", eye, eye, list(range(-128, 128))

    for i in range(1, COUNT):

        v = mat(-128, 127)

        group = (i - 1) % 4

        if group == 0:

            yield (
                "equal_scores",
                [0] * (N * D),
                mat(-16, 16),
                v
            )

        elif group == 1:

            yield (
                "small",
                mat(-2, 2),
                mat(-2, 2),
                v
            )

        elif group == 2:

            yield (
                "moderate",
                mat(-8, 8),
                mat(-8, 8),
                v
            )

        else:

            yield (
                "wide_safe",
                mat(-64, 63),
                mat(-64, 63),
                v
            )


# ==============================================
# Packed bus conversion
# ==============================================

def pack(a):

    value = sum(
        (x & 255) << (8 * i)
        for i, x in enumerate(a)
    )

    return f"{value:0512x}"


def unpack(h, bits, count, signed=False):

    x = int(h, 16)

    assert 0 <= x < (1 << (count * bits)), \
        "Invalid bus width"

    mask = (1 << bits) - 1

    a = [
        (x >> (i * bits)) & mask
        for i in range(count)
    ]

    if signed:

        a = [
            v - (1 << bits)
            if v >= (1 << (bits - 1))
            else v
            for v in a
        ]

    return a


def vectors():

    return [
        f"{pack(q)} {pack(k)} {pack(v)}"
        for _, q, k, v in cases()
    ]


# ==============================================
# Generate simulation files
# ==============================================

def generate():

    DIR.mkdir(exist_ok=True)

    (DIR / "f6_inputs.txt").write_text(
        "\n".join(vectors()) + "\n"
    )

    # Remove stale results

    for name in (
        "f6_results.txt",
        "f6_lut.txt",
        "f6_accuracy.csv"
    ):

        (DIR / name).unlink(missing_ok=True)

    print("=" * 65)
    print("F6 INPUT GENERATION COMPLETE")
    print("=" * 65)

    print(f"Test cases       : {COUNT}")
    print(f"Sequence length  : {N}")
    print(f"Embedding size   : {D}")
    print(f"Random seed      : {SEED}")

    print("Saved sim_output/f6_inputs.txt")


# ==============================================
# Accuracy metrics
# ==============================================

def metrics(a):

    mae = sum(map(abs, a)) / len(a)

    rmse = math.sqrt(
        sum(x * x for x in a) / len(a)
    )

    maximum = max(map(abs, a))

    return mae, rmse, maximum


# ==============================================
# Reference model and verification
# ==============================================

def verify():

    assert (
        (DIR / "f6_inputs.txt").read_text().splitlines()
        == vectors()
    ), "Input vector mismatch"

    records = (
        DIR / "f6_results.txt"
    ).read_text().splitlines()

    assert len(records) == COUNT, \
        "Missing or extra simulation results"

    # Load RTL exponential LUT values

    lut_rows = [
        list(map(int, line.split()))
        for line in
        (DIR / "f6_lut.txt").read_text().splitlines()
    ]

    assert len(lut_rows) == 129

    lut = dict(lut_rows)

    assert set(lut) == set(range(129))
    assert lut[0] == SCALE

    assert all(
        0 <= x <= SCALE
        for x in lut.values()
    )

    errors = []
    prob_errors = []

    group_errors = defaultdict(list)
    group_probs = defaultdict(list)

    cycles_seen = set()

    score_bad = 0
    scale_bad = 0
    overflow_bad = 0

    range_bad = 0
    prob_bad = 0
    output_bad = 0

    max_p = 0
    max_o = 0
    max_ref_o = 0

    max_norm = 0
    matches = 0

    rows = []

    for i, (label, q, k, v) in enumerate(cases()):

        cid, cycles, flag, sh, xh, ph, oh = \
            records[i].split()

        assert int(cid) == i, "Unexpected case ID"

        cycles_seen.add(int(cycles))

        s_hw = unpack(sh, 32, N * N, True)
        x_hw = unpack(xh, 32, N * N, True)

        p = unpack(ph, 17, N * N)
        o = unpack(oh, 16, N * D, True)

        case_e = []
        case_p = []
        case_lsb = []
        case_round = []

        expected_overflow = False

        for r in range(N):

            # ==================================
            # Exact matrix multiplication
            # ==================================

            s = [
                sum(
                    q[r * D + d] * k[j * D + d]
                    for d in range(D)
                )
                for j in range(N)
            ]

            # ==================================
            # Fixed-point scaling
            # ==================================

            raw_x = [
                a * COEFF
                for a in s
            ]

            x = [
                max(-2**31, min(2**31 - 1, a))
                for a in raw_x
            ]

            expected_overflow |= x != raw_x

            sl = slice(r * N, (r + 1) * N)

            score_bad += sum(
                a != b
                for a, b in zip(s, s_hw[sl])
            )

            scale_bad += sum(
                a != b
                for a, b in zip(x, x_hw[sl])
            )

            # ==================================
            # Floating-point softmax reference
            # ==================================

            exp_fp = [
                math.exp(
                    (a - max(s)) / math.sqrt(D)
                )
                for a in s
            ]

            pf = [
                a / sum(exp_fp)
                for a in exp_fp
            ]

            # ==================================
            # Fixed-point exact-division reference
            # ==================================

            e = [
                lut[
                    min(
                        128,
                        (max(x) - a + 2048) // 4096
                    )
                ]
                for a in x
            ]

            pr = [
                a * SCALE // sum(e)
                for a in e
            ]

            h = p[sl]

            max_norm = max(
                max_norm,
                abs(sum(h) - SCALE)
            )

            for j in range(N):

                err = abs(h[j] - pr[j])

                max_p = max(max_p, err)

                prob_bad += err > 1

                range_bad += \
                    not 0 <= h[j] <= SCALE

                case_lsb.append(err)

                case_p.append(
                    h[j] / SCALE - pf[j]
                )

            # ==================================
            # Attention output verification
            # ==================================

            for c in range(D):

                y = o[r * D + c]

                # Floating-point output

                yf = sum(
                    pf[j] * v[j * D + c]
                    for j in range(N)
                )

                case_e.append(y - yf)

                matches += (
                    y == math.floor(yf + 0.5)
                )

                # Expected output from HW probabilities

                raw = sum(
                    h[j] * v[j * D + c]
                    for j in range(N)
                )

                expected = (
                    raw + 32768
                ) // SCALE

                er = abs(y - expected)

                max_o = max(max_o, er)

                output_bad += er != 0

                case_round.append(er)

                # Output from exact-division probabilities

                raw_ref = sum(
                    pr[j] * v[j * D + c]
                    for j in range(N)
                )

                ref_output = (
                    raw_ref + 32768
                ) // SCALE

                max_ref_o = max(
                    max_ref_o,
                    abs(y - ref_output)
                )

        overflow_bad += (
            int(flag) != int(expected_overflow)
        )

        # Regression uses safe non-overflowing ranges

        assert not expected_overflow

        errors.extend(case_e)
        prob_errors.extend(case_p)

        group_errors[label].extend(case_e)
        group_probs[label].extend(case_p)

        rows.append([
            i,
            label,
            cycles,
            *metrics(case_e),
            *metrics(case_p),
            max(case_lsb),
            max(case_round)
        ])

    # ==============================================
    # Save per-case accuracy metrics
    # ==============================================

    with (DIR / "f6_accuracy.csv").open(
        "w", newline=""
    ) as f:

        w = csv.writer(f)

        w.writerow([
            "case",
            "group",
            "cycles",
            "output_mae",
            "output_rmse",
            "output_max_error",
            "prob_mae",
            "prob_rmse",
            "prob_max_error",
            "fixed_prob_max_lsb",
            "rounding_max_lsb"
        ])

        w.writerows(rows)

    # ==============================================
    # Final accuracy report
    # ==============================================

    print("=" * 65)
    print("F6 ATTENTION ACCELERATOR ACCURACY REPORT")
    print("=" * 65)

    print(f"Cases: {COUNT}")
    print(f"Attention outputs: {len(errors)}")
    print(f"Probabilities: {len(prob_errors)}")

    print("Clock cycle counts:", sorted(cycles_seen))

    print("\nFLOATING-POINT ATTENTION ERROR")

    a, b, c = metrics(errors)

    print(f"MAE: {a:.8f}")
    print(f"RMSE: {b:.8f}")
    print(f"Maximum error: {c:.8f}")

    agreement = 100 * matches / len(errors)

    print(f"Rounded FP agreement: {agreement:.4f}%")

    print("\nFLOATING-POINT SOFTMAX ERROR")

    a, b, c = metrics(prob_errors)

    print(f"Probability MAE: {a:.8f}")
    print(f"Probability RMSE: {b:.8f}")
    print(f"Probability maximum error: {c:.8f}")

    print(
        f"Max normalization error: "
        f"{max_norm} LSB ({max_norm/SCALE:.8f})"
    )

    print("\nFIXED-POINT REFERENCE VERIFICATION")

    print(f"Score mismatches: {score_bad}")

    print(f"Scaled score mismatches: {scale_bad}")

    print(f"Overflow flag mismatches: {overflow_bad}")

    print(f"Fixed probability max error: {max_p} LSB")

    print(f"Probabilities outside tolerance: {prob_bad}")

    print(f"Probability range violations: {range_bad}")

    print(f"Output rounding mismatches: {output_bad}")

    print(f"Maximum rounding error: {max_o} LSB")

    print(
        "Output max error vs exact LUT division: "
        f"{max_ref_o} LSB"
    )

    print(
        "\nGroup                    "
        "Output MAE    Probability MAE"
    )

    for label in group_errors:

        output_mae = metrics(group_errors[label])[0]

        probability_mae = metrics(group_probs[label])[0]

        print(
            f"{label:24s} "
            f"{output_mae:12.8f} "
            f"{probability_mae:16.8f}"
        )

    print("\nSaved sim_output/f6_accuracy.csv")

    # ==============================================
    # Pass/fail decision
    # ==============================================

    if (
        score_bad
        or scale_bad
        or overflow_bad
        or prob_bad
        or range_bad
        or output_bad
        or max_norm > 64
        or max_ref_o > 1
        or cycles_seen != {EXPECTED_CYCLES}
    ):

        raise SystemExit("VERIFICATION FAILED")

    print("=" * 65)
    print("VERIFICATION PASSED")
    print("=" * 65)


# ==============================================
# Command-line interface
# ==============================================

if __name__ == "__main__":

    parser = argparse.ArgumentParser()

    parser.add_argument(
        "mode",
        choices=["generate", "verify"]
    )

    parser.add_argument(
        "--count",
        type=int,
        default=1000
    )

    args = parser.parse_args()

    if not 1 <= args.count <= 1000:

        parser.error("count must be 1..1000")

    COUNT = args.count

    if args.mode == "generate":

        generate()

    else:

        verify()


