import numpy as np
import pandas as pd
import matplotlib.pyplot as plt
from pathlib import Path

OUT_DIR = Path("sim_output/extended")

N = 4
D = 8
NUM_TESTS = 100


def unpack_output(hex_string):

    packed = int(hex_string, 16)

    values = []

    for i in range(N * D):

        value = (packed >> (16 * i)) & 0xFFFF

        # Convert unsigned representation
        # to signed INT16

        if value >= 32768:
            value -= 65536

        values.append(value)

    return np.array(values).reshape(N, D)


data = np.load(
    OUT_DIR / "reference_data.npz"
)

floating_outputs = data["floating_output"]
categories = data["categories"]

with open(OUT_DIR / "rtl_outputs.hex") as f:

    lines = [
        line.strip()
        for line in f
        if line.strip()
    ]

assert len(lines) == NUM_TESTS, (
    f"Expected {NUM_TESTS} RTL outputs, "
    f"received {len(lines)}"
)

assert len(floating_outputs) == NUM_TESTS

rtl_outputs = np.array([
    unpack_output(line)
    for line in lines
])

cycles = pd.read_csv(
    OUT_DIR / "cycles.csv"
)

assert len(cycles) == NUM_TESTS

assert np.array_equal(
    cycles["test_id"].to_numpy(),
    np.arange(NUM_TESTS)
)

errors = rtl_outputs.astype(np.float64) - floating_outputs

absolute_errors = np.abs(errors)

mae = np.mean(absolute_errors)

mse = np.mean(errors ** 2)

rmse = np.sqrt(mse)

max_error = np.max(absolute_errors)

mean_error = np.mean(errors)

within_one = np.mean(
    absolute_errors <= 1.0
) * 100

within_two = np.mean(
    absolute_errors <= 2.0
) * 100

rounded_reference = np.rint(floating_outputs)

rounded_match = np.mean(
    rtl_outputs == rounded_reference
) * 100


print("=" * 60)
print("FLOATING-POINT VS RTL ACCURACY ANALYSIS")
print("=" * 60)

print("Total tests:", NUM_TESTS)
print("Total output elements:", rtl_outputs.size)

print(f"MAE                 : {mae:.6f}")
print(f"MSE                 : {mse:.6f}")
print(f"RMSE                : {rmse:.6f}")
print(f"Maximum error       : {max_error:.6f}")
print(f"Mean signed error   : {mean_error:.6f}")

print(f"Within 1 LSB        : {within_one:.2f}%")
print(f"Within 2 LSB        : {within_two:.2f}%")
print(f"Rounded FP match    : {rounded_match:.2f}%")

print("\nLATENCY ANALYSIS")

print("Minimum cycles:", cycles["cycles"].min())
print("Maximum cycles:", cycles["cycles"].max())
print("Average cycles:", cycles["cycles"].mean())

print(
    "Average latency at 100 MHz:",
    cycles["cycles"].mean() / 100,
    "us"
)


# Per-test results

results = []

for i in range(NUM_TESTS):

    results.append({

        "Test_ID": i,

        "Category": categories[i],

        "MAE": np.mean(
            absolute_errors[i]
        ),

        "MSE": np.mean(
            errors[i] ** 2
        ),

        "RMSE": np.sqrt(
            np.mean(errors[i] ** 2)
        ),

        "Maximum_Error": np.max(
            absolute_errors[i]
        ),

        "Within_1_LSB_Percent": np.mean(
            absolute_errors[i] <= 1.0
        ) * 100,

        "Cycles": cycles.loc[i, "cycles"]

    })


df = pd.DataFrame(results)

df.to_csv(
    OUT_DIR / "accuracy_results.csv",
    index=False
)


# Category-wise analysis

category_results = df.groupby(
    "Category",
    sort=False
).agg(

    Tests=("Test_ID", "count"),

    Mean_MAE=("MAE", "mean"),

    Mean_MSE=("MSE", "mean"),

    Maximum_Error=("Maximum_Error", "max"),

    Within_1_LSB_Percent=(
        "Within_1_LSB_Percent",
        "mean"
    )

)

category_results["RMSE"] = np.sqrt(
    category_results["Mean_MSE"]
)

category_results.to_csv(
    OUT_DIR / "category_results.csv"
)

print("\nCATEGORY-WISE RESULTS")

print(category_results.to_string())


# Overall summary

summary = pd.DataFrame([{

    "Tests": NUM_TESTS,

    "Output_Elements": rtl_outputs.size,

    "MAE": mae,

    "MSE": mse,

    "RMSE": rmse,

    "Maximum_Error": max_error,

    "Mean_Signed_Error": mean_error,

    "Within_1_LSB_Percent": within_one,

    "Within_2_LSB_Percent": within_two,

    "Rounded_FP_Match_Percent": rounded_match,

    "Average_Cycles": cycles["cycles"].mean()

}])

summary.to_csv(
    OUT_DIR / "summary.csv",
    index=False
)


# Graph 1: Floating-point vs RTL

plt.figure(figsize=(8, 6))

plt.scatter(
    floating_outputs.flatten(),
    rtl_outputs.flatten(),
    alpha=0.4,
    s=12,
    label="RTL outputs"
)

low = min(
    floating_outputs.min(),
    rtl_outputs.min()
)

high = max(
    floating_outputs.max(),
    rtl_outputs.max()
)

plt.plot(
    [low, high],
    [low, high],
    "--",
    label="Ideal match"
)

plt.xlabel("Floating-point output")
plt.ylabel("RTL INT16 output")

plt.title(
    "Floating-Point vs Fixed-Point Attention"
)

plt.legend()
plt.grid(alpha=0.3)
plt.tight_layout()

plt.savefig(
    OUT_DIR / "floating_vs_rtl.png",
    dpi=300
)

plt.close()


# Graph 2: Error distribution

plt.figure(figsize=(8, 5))

plt.hist(
    errors.flatten(),
    bins=50,
    edgecolor="black"
)

plt.xlabel("Signed output error")
plt.ylabel("Frequency")
plt.title("Attention Numerical Error Distribution")

plt.grid(alpha=0.3)
plt.tight_layout()

plt.savefig(
    OUT_DIR / "error_distribution.png",
    dpi=300
)

plt.close()


# Graph 3: MAE for every test

plt.figure(figsize=(12, 5))

plt.plot(
    df["Test_ID"],
    df["MAE"],
    marker=".",
    linewidth=1
)

plt.xlabel("Test case")
plt.ylabel("Mean absolute error")
plt.title("Numerical Error Across 100 Test Cases")

plt.grid(alpha=0.3)
plt.tight_layout()

plt.savefig(
    OUT_DIR / "mae_per_test.png",
    dpi=300
)

plt.close()


# Graph 4: Category-wise MAE

plt.figure(figsize=(11, 6))

category_results["Mean_MAE"].plot(
    kind="bar"
)

plt.ylabel("Mean absolute error")
plt.xlabel("Test category")
plt.title("Numerical Error by Input Category")

plt.xticks(rotation=45, ha="right")

plt.grid(axis="y", alpha=0.3)
plt.tight_layout()

plt.savefig(
    OUT_DIR / "category_mae.png",
    dpi=300
)

plt.close()


# Graph 5: Latency consistency

plt.figure(figsize=(10, 5))

plt.plot(
    cycles["test_id"],
    cycles["cycles"],
    marker="."
)

plt.xlabel("Test case")
plt.ylabel("Clock cycles")
plt.title("Attention Accelerator Latency")

plt.grid(alpha=0.3)
plt.tight_layout()

plt.savefig(
    OUT_DIR / "latency.png",
    dpi=300
)

plt.close()


print("\nWorst-case test:")

worst_test = int(
    np.argmax(
        absolute_errors.reshape(NUM_TESTS, -1).max(axis=1)
    )
)

print("Test ID:", worst_test)
print("Category:", categories[worst_test])

print("\nFloating-point output:")
print(floating_outputs[worst_test])

print("\nRTL output:")
print(rtl_outputs[worst_test])

print("\nAbsolute error:")
print(absolute_errors[worst_test])

print("\nResults saved in:", OUT_DIR)

print("NUMERICAL ANALYSIS COMPLETE")