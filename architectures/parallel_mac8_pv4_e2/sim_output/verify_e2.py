import argparse
import csv
import math
import random
from pathlib import Path

# =========================================================
# CONFIGURATION
# =========================================================

DIR = Path("sim_output")

N = 4
D = 8

COUNT = 1000

SCALE = 65536

SEED = 20261222

LUT_SCALE = 23170


# =========================================================
# GENERATE TEST MATRICES
# =========================================================

def cases():

    rng = random.Random(SEED)

    q0 = [
        [1, 0, 1, 0, 1, 0, 1, 0],
        [0, 1, 0, 1, 0, 1, 0, 1],
        [1, 1, 0, 0, 1, 1, 0, 0],
        [0, 0, 1, 1, 0, 0, 1, 1]
    ]

    v0 = [
        [4 * (r + c + 1) for c in range(D)]
        for r in range(N)
    ]

    # Existing known-answer test

    yield "known", q0, q0, v0

    for i in range(1, COUNT):

        def mat(lo, hi):

            return [
                [
                    rng.randint(lo, hi)
                    for _ in range(D)
                ]
                for _ in range(N)
            ]

        group = (i - 1) % 4

        v = mat(-128, 127)

        if group == 0:

            q = [[0] * D for _ in range(N)]
            k = mat(-16, 16)

            label = "equal_scores"

        elif group == 1:

            q = mat(-2, 2)
            k = mat(-2, 2)

            label = "small"

        elif group == 2:

            q = mat(-8, 8)
            k = mat(-8, 8)

            label = "moderate"

        else:

            q = mat(-64, 63)
            k = mat(-64, 63)

            label = "wide_safe"

        yield label, q, k, v


# =========================================================
# PACK INT8 MATRIX INTO HEX
# =========================================================

def pack(matrix):

    value = 0

    for r, row in enumerate(matrix):

        for c, element in enumerate(row):

            value |= (
                (element & 255)
                << (8 * (r * D + c))
            )

    return f"{value:064x}"


# =========================================================
# GENERATE RTL INPUT FILE
# =========================================================

def generate():

    DIR.mkdir(exist_ok=True)

    with (DIR / "e2_inputs.txt").open(
        "w", encoding="ascii"
    ) as f:

        for _, q, k, v in cases():

            f.write(
                f"{pack(q)} {pack(k)} {pack(v)}\n"
            )

    # Remove previous simulation results

    for name in (
        "e2_outputs.txt",
        "e2_probs.txt",
        "e2_lut.txt"
    ):

        (DIR / name).unlink(missing_ok=True)

    print("=" * 55)
    print("TEST DATA GENERATION COMPLETE")
    print("=" * 55)

    print(f"Generated {COUNT} cases using seed {SEED}")

    print("Input file: sim_output/e2_inputs.txt")


# =========================================================
# UNPACK 512-BIT OUTPUT
# =========================================================

def unpack(hex_string):

    value = int(hex_string, 16)

    output = [
        (value >> (16 * i)) & 65535
        for i in range(N * D)
    ]

    return [
        x - 65536 if x >= 32768 else x
        for x in output
    ]


# =========================================================
# ERROR METRICS
# =========================================================

def metrics(errors):

    mae = sum(
        abs(x) for x in errors
    ) / len(errors)

    rmse = math.sqrt(
        sum(x * x for x in errors)
        / len(errors)
    )

    max_error = max(
        abs(x) for x in errors
    )

    return mae, rmse, max_error


# =========================================================
# VERIFICATION
# =========================================================

def verify():

    outputs = {}

    # Read hardware attention outputs

    for line in (
        DIR / "e2_outputs.txt"
    ).read_text().splitlines():

        i, cycles, hex_value = line.split()

        i = int(i)

        if i in outputs:
            raise ValueError(f"Duplicate output {i}")

        outputs[i] = (
            int(cycles),
            unpack(hex_value)
        )

    # Read hardware Softmax probabilities

    probs = {}

    for line in (
        DIR / "e2_probs.txt"
    ).read_text().splitlines():

        i, r, *p = map(int, line.split())

        if (i, r) in probs:

            raise ValueError(
                f"Duplicate probability row {i},{r}"
            )

        probs[i, r] = p

    # Read actual RTL exponential LUT

    lut = dict(

        tuple(map(int, line.split()))

        for line in (
            DIR / "e2_lut.txt"
        ).read_text().splitlines()

    )

    assert set(outputs) == set(range(COUNT)), (
        "Missing or extra output cases"
    )

    assert set(probs) == {

        (i, r)

        for i in range(COUNT)

        for r in range(N)

    }, "Missing or extra probability rows"

    assert (
        set(lut) == set(range(129))
        and lut[0] == SCALE
        and all(
            0 <= x <= SCALE
            for x in lut.values()
        )
    ), "Unexpected LUT values"

    # =====================================================
    # ERROR ACCUMULATORS
    # =====================================================

    errors = []

    prob_errors = []

    fixed_prob_err = []

    normalization = []

    fixed_o_err = []

    float_round_match = 0

    wrong_prob = 0

    wrong_output = 0

    range_errors = 0

    rows = []

    # =====================================================
    # KNOWN ANSWER VALIDATION
    # =====================================================

    known = [

        9, 13, 17, 21, 25, 29, 33, 37,

        10, 14, 18, 22, 26, 30, 34, 38,

        10, 14, 18, 22, 26, 30, 34, 38,

        11, 15, 19, 23, 27, 31, 35, 39

    ]

    assert outputs[0][1] == known, (
        "Known output mismatch. Check bus packing."
    )

    assert probs[0, 0] == [
        29215, 6939, 14690, 14690
    ], "Known probability mismatch. Check row ordering."

    # =====================================================
    # PROCESS ALL TEST MATRICES
    # =====================================================

    for i, (label, q, k, v) in enumerate(cases()):

        cycles, actual = outputs[i]

        case_err = []

        case_p = []

        case_fixed = []

        case_o = []

        for r in range(N):

            # =============================================
            # 1. QK TRANSPOSE
            # =============================================

            scores = [

                sum(
                    q[r][d] * k[j][d]
                    for d in range(D)
                )

                for j in range(N)

            ]

            maximum = max(scores)

            # =============================================
            # 2. FLOATING-POINT REFERENCE SOFTMAX
            # =============================================

            ef = [

                math.exp(
                    (s - maximum)
                    / math.sqrt(D)
                )

                for s in scores

            ]

            pf = [
                x / sum(ef)
                for x in ef
            ]

            # =============================================
            # 3. FIXED-POINT LUT REFERENCE
            # =============================================

            idx = [

                min(
                    128,
                    (
                        (maximum - s) * LUT_SCALE
                        + 2048
                    ) // 4096
                )

                for s in scores

            ]

            e = [
                lut[x] for x in idx
            ]

            # Independent exact integer division

            p_ref = [

                x * SCALE // sum(e)

                for x in e

            ]

            # Hardware probability values

            ph = probs[i, r]

            range_errors += sum(

                not 0 <= x <= SCALE

                for x in ph

            )

            normalization.append(

                abs(sum(ph) / SCALE - 1)

            )

            # =============================================
            # 4. SOFTMAX ERROR
            # =============================================

            for j in range(N):

                case_p.append(

                    ph[j] / SCALE - pf[j]

                )

                case_fixed.append(

                    ph[j] - p_ref[j]

                )

            # =============================================
            # 5. FINAL ATTENTION OUTPUT
            # =============================================

            for c in range(D):

                # Ideal floating-point output

                yf = sum(

                    pf[j] * v[j][c]

                    for j in range(N)

                )

                # RTL output

                y = actual[r * D + c]

                case_err.append(y - yf)

                float_round_match += (

                    y == math.floor(yf + 0.5)

                )

                # Reference output using actual
                # hardware Softmax probabilities

                raw = sum(

                    ph[j] * v[j][c]

                    for j in range(N)

                )

                lo = raw // SCALE

                rem = raw % SCALE

                expected = lo + int(

                    rem >= SCALE // 2

                )

                error = y - expected

                # Accept either nearest integer
                # when the result is an exact half tie

                if rem == SCALE // 2 and y == lo:

                    error = 0

                case_o.append(error)

        # =================================================
        # ACCUMULATE CASE RESULTS
        # =================================================

        wrong_prob += sum(

            abs(x) > 1

            for x in case_fixed

        )

        wrong_output += sum(

            x != 0

            for x in case_o

        )

        errors.extend(case_err)

        prob_errors.extend(case_p)

        fixed_prob_err.extend(case_fixed)

        fixed_o_err.extend(case_o)

        rows.append([

            i,

            label,

            cycles,

            *metrics(case_err),

            max(map(abs, case_p)),

            max(map(abs, case_fixed)),

            max(map(abs, case_o))

        ])

    # =====================================================
    # SAVE CSV REPORT
    # =====================================================

    with (DIR / "e2_accuracy.csv").open(

        "w",
        newline=""

    ) as f:

        writer = csv.writer(f)

        writer.writerow([

            "case",

            "group",

            "cycles",

            "output_mae",

            "output_rmse",

            "output_max_error",

            "prob_max_abs_error",

            "lut_probability_max_lsb",

            "output_rounding_max_lsb"

        ])

        writer.writerows(rows)

    # =====================================================
    # FINAL STATISTICS
    # =====================================================

    mae, rmse, max_error = metrics(errors)

    pmae, prmse, pmax = metrics(prob_errors)

    print()

    print("=" * 60)

    print("E2 ATTENTION ACCELERATOR ACCURACY REPORT")

    print("=" * 60)

    print("Test cases          :", COUNT)

    print("Attention outputs   :", len(errors))

    print("Probabilities       :", len(prob_errors))

    print(

        "Clock cycle counts  :",

        sorted({
            x[0]
            for x in outputs.values()
        })

    )

    print()

    print("-" * 60)

    print("FLOATING-POINT ATTENTION ERROR")

    print("-" * 60)

    print(f"MAE                 : {mae:.8f}")

    print(f"RMSE                : {rmse:.8f}")

    print(f"Maximum error       : {max_error:.8f}")

    accuracy = (

        100 * float_round_match

        / len(errors)

    )

    print(

        f"Rounded FP agreement: {accuracy:.4f}%"

    )

    print()

    print("-" * 60)

    print("FLOATING-POINT SOFTMAX ERROR")

    print("-" * 60)

    print(f"Probability MAE     : {pmae:.8f}")

    print(f"Probability RMSE    : {prmse:.8f}")

    print(f"Probability max err : {pmax:.8f}")

    print(

        f"Normalization error : "

        f"{max(normalization):.8f}"

    )

    print()

    print("-" * 60)

    print("FIXED-POINT REFERENCE VERIFICATION")

    print("-" * 60)

    print(

        "Maximum probability error (LSB):",

        max(map(abs, fixed_prob_err))

    )

    print(

        "Probabilities outside 1 LSB tolerance:",

        wrong_prob

    )

    print(

        "Probability range violations:",

        range_errors

    )

    print(

        "Output rounding mismatches:",

        wrong_output

    )

    print(

        "Maximum output rounding error (LSB):",

        max(map(abs, fixed_o_err))

    )

    print()

    print("=" * 60)

    if wrong_prob or range_errors or wrong_output:

        print("REVIEW REQUIRED")

        print(

            "Inspect fixed-point arithmetic "

            "and rounding differences."

        )

    else:

        print("VERIFICATION PASSED")

    print("=" * 60)

    print(

        "Results saved to: "

        "sim_output/e2_accuracy.csv"

    )


# =========================================================
# MAIN
# =========================================================

if __name__ == "__main__":

    parser = argparse.ArgumentParser()

    parser.add_argument(

        "mode",

        choices=["generate", "verify"]

    )

    args = parser.parse_args()

    if args.mode == "generate":

        generate()

    else:

        verify()