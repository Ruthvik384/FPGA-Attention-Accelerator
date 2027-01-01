import csv
from pathlib import Path
import numpy as np

P = Path(__file__).resolve().parent

N = 32
D = 8
SCALE = 65536
COEFF = 23170

def unpack(h, bits, count, signed=False):

    x = int(h, 16)

    assert 0 <= x < (1 << (bits*count))

    mask = (1 << bits)-1

    a = np.array([
        (x >> (bits*i)) & mask
        for i in range(count)
    ], dtype=np.int64)

    if signed:
        a = np.where(
            a >= (1 << (bits-1)),
            a-(1 << bits),
            a
        )

    return a


def stats(a, b):

    a = np.asarray(a, dtype=np.float64)
    b = np.asarray(b, dtype=np.float64)

    error = a-b

    den = (
        np.linalg.norm(a, axis=-1) *
        np.linalg.norm(b, axis=-1)
    )

    valid = den > 0

    cosine = np.sum(a*b, axis=-1)[valid]/den[valid]

    return (
        float(np.mean(np.abs(error))),
        float(np.sqrt(np.mean(error*error))),
        float(np.max(np.abs(error))),
        float(np.mean(cosine)) if cosine.size
        else float("nan")
    )


with np.load(P/"bert_reference.npz") as data:

    q, k, v = [
        data[n].astype(np.int64)
        for n in ("q_int", "k_int", "v_int")
    ]

    pf, of, pq, oq = [
        data[n].astype(np.float64)
        for n in (
            "p_float",
            "o_float",
            "p_quant",
            "o_quant"
        )
    ]

with (P/"bert_metadata.csv").open(newline="") as f:
    meta = list(csv.DictReader(f))

inputs = (
    P/"bert_inputs.txt"
).read_text().splitlines()

records = (
    P/"bert_rtl_results.txt"
).read_text().splitlines()

count = len(q)

assert count == 256
assert len(meta) == len(inputs) == len(records) == count

assert q.shape == k.shape == v.shape == (count,N,D)
assert pf.shape == pq.shape == (count,N,N)
assert of.shape == oq.shape == (count,N,D)

lut_rows = [
    list(map(int, line.split()))
    for line in (
        P/"bert_lut.txt"
    ).read_text().splitlines()
]

assert len(lut_rows) == 129

assert [x[0] for x in lut_rows] == list(range(129))

lut = np.array(
    [x[1] for x in lut_rows],
    dtype=np.int64
)

assert lut[0] == SCALE
assert np.all((lut >= 0) & (lut <= SCALE))

score_bad = 0
scale_bad = 0
overflow_bad = 0
overflow_cases = 0

prob_bad = 0
range_bad = 0
round_bad = 0

max_p = 0
max_norm = 0
max_round = 0
max_lut_o = 0

cycles_seen = set()

p_hw_all = []
o_hw_all = []

for i, line in enumerate(records):

    cid, cycles, flag, sh, xh, ph, oh = line.split()

    assert int(cid) == i == int(meta[i]["case_id"])

    cycles_seen.add(int(cycles))

    # Verify packed input vectors.
    for hv, ref in zip(
        inputs[i].split(),
        (q[i], k[i], v[i]),
        strict=True
    ):

        actual = unpack(
            hv, 8, N*D, True
        ).reshape(N,D)

        assert np.array_equal(actual, ref)

    # Decode hardware results.
    s = unpack(sh,32,N*N,True).reshape(N,N)
    x = unpack(xh,32,N*N,True).reshape(N,N)
    p = unpack(ph,17,N*N).reshape(N,N)
    o = unpack(oh,16,N*D,True).reshape(N,D)

    # Independent integer reference.
    s_ref = q[i] @ k[i].T

    x_raw = s_ref * COEFF

    x_ref = np.clip(
        x_raw, -2**31, 2**31-1
    )

    expected_flag = int(np.any(x_raw != x_ref))

    score_bad += int(np.count_nonzero(s != s_ref))

    scale_bad += int(np.count_nonzero(x != x_ref))

    overflow_bad += int(int(flag) != expected_flag)

    overflow_cases += int(flag)

    # Exact division using the hardware LUT values.
    indices = np.minimum(
        128,
        (
            x_ref.max(axis=1,keepdims=True)
            - x_ref + 2048
        ) // 4096
    )

    e = lut[indices]

    p_ref = (
        e*SCALE
    ) // e.sum(axis=1,keepdims=True)

    dp = np.abs(p-p_ref)

    max_p = max(max_p,int(dp.max()))

    prob_bad += int(np.count_nonzero(dp > 1))

    range_bad += int(
        np.count_nonzero((p < 0) | (p > SCALE))
    )

    max_norm = max(
        max_norm,
        int(np.abs(p.sum(axis=1)-SCALE).max())
    )

    # Verify signed rounding of attention output.
    o_round = (p @ v[i] + 32768) // SCALE

    o_lut = (p_ref @ v[i] + 32768) // SCALE

    er = np.abs(o-o_round)

    round_bad += int(np.count_nonzero(er))

    max_round = max(max_round,int(er.max()))

    max_lut_o = max(
        max_lut_o,
        int(np.abs(o-o_lut).max())
    )

    # Convert hardware outputs to real-number units.
    gain = float(meta[i]["v_gain"])

    assert np.isfinite(gain) and gain > 0

    p_hw_all.append(p/SCALE)

    o_hw_all.append(o/gain)

    if (i+1) % 64 == 0:
        print(f"Verified {i+1}/{count} cases")


p_hw = np.stack(p_hw_all)
o_hw = np.stack(o_hw_all)

pairs = [
    ("quantization_probability", pq, pf),
    ("hardware_probability", p_hw, pq),
    ("overall_probability", p_hw, pf),

    ("quantization_output", oq, of),
    ("hardware_output", o_hw, oq),
    ("overall_output", o_hw, of)
]

print("="*65)
print("BERT F6 FIXED POINT VERIFICATION")
print("="*65)

print("Cases:", count)
print("Attention outputs:", o_hw.size)
print("Probabilities:", p_hw.size)
print("Clock cycles:", sorted(cycles_seen))

print("Score mismatches:", score_bad)
print("Scaled score mismatches:", scale_bad)
print("Overflow flag mismatches:", overflow_bad)
print("Overflow cases:", overflow_cases)

print("Fixed probability max error (LSB):", max_p)
print("Probabilities outside tolerance:", prob_bad)
print("Probability range violations:", range_bad)
print("Maximum normalization error (LSB):", max_norm)

print("Output rounding mismatches:", round_bad)
print("Maximum rounding error (LSB):", max_round)
print("Output vs exact LUT division (LSB):", max_lut_o)

print("="*65)
print("NUMERICAL ACCURACY COMPARISONS")
print("="*65)

for label, a, b in pairs:

    mae, rmse, maximum, cosine = stats(a,b)

    print(label)
    print(f"  MAE:               {mae:.8f}")
    print(f"  RMSE:              {rmse:.8f}")
    print(f"  Maximum error:     {maximum:.8f}")
    print(f"  Mean row cosine:   {cosine:.8f}")
    print("-"*45)

# Save case-wise results.
with (P/"bert_accuracy.csv").open("w",newline="") as f:

    w = csv.writer(f)

    w.writerow(
        ["case_id","text_id","layer","head","slice"]
        + [
            f"{label}_{metric}"
            for label,a,b in pairs
            for metric in (
                "mae","rmse","max","cosine"
            )
        ]
    )

    for i,m in enumerate(meta):

        w.writerow(
            [
                m[k] for k in (
                    "case_id","text_id",
                    "layer","head","slice"
                )
            ]
            + [
                value
                for label,a,b in pairs
                for value in stats(a[i],b[i])
            ]
        )

print("Saved bert_accuracy.csv")

if (
    score_bad or scale_bad or overflow_bad or
    overflow_cases or prob_bad or range_bad or
    round_bad or max_p > 1 or max_norm > 64 or
    max_lut_o > 1 or cycles_seen != {2402}
):

    raise SystemExit("FIXED POINT VERIFICATION FAILED")

print("="*65)
print("FIXED POINT VERIFICATION PASSED")
print("="*65)
