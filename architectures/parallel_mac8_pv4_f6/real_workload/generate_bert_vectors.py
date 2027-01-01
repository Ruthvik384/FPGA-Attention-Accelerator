import csv
import math
from pathlib import Path

import numpy as np
import torch
from transformers import AutoTokenizer, AutoModel

OUT = Path(__file__).resolve().parent
MODEL = "google/bert_uncased_L-2_H-128_A-2"

N = 32
D = 8

texts = [
    "Modern artificial intelligence systems use attention mechanisms to identify meaningful relationships between different words in a sentence. These relationships allow transformer networks to construct contextual representations that are useful in many natural language processing applications.",

    "Field programmable gate arrays provide configurable hardware resources that enable engineers to design specialized digital architectures. Parallel computation and efficient memory management can significantly improve the performance of hardware accelerators for machine learning applications.",

    "Digital signal processing involves the mathematical manipulation of signals to extract useful information from measured data. Common operations include filtering, transformation, spectral analysis, compression, and the removal of unwanted noise from communication systems.",

    "Computer networks connect devices and allow them to exchange information through standardized communication protocols. Reliable data transmission requires appropriate addressing, error detection, congestion management, routing decisions, and protection against unauthorized access to sensitive information.",

    "Researchers study renewable energy technologies to develop sustainable alternatives to conventional electricity generation. Solar panels, wind turbines, energy storage systems, and intelligent power management contribute to reducing environmental impacts while meeting increasing global energy requirements.",

    "Modern healthcare systems increasingly rely on intelligent algorithms to analyse medical images and physiological signals. These technologies can assist trained professionals in identifying patterns, monitoring patient conditions, and making informed decisions based on complex clinical information.",

    "The development of efficient processors requires careful consideration of computational complexity, memory bandwidth, instruction scheduling, and power consumption. Architectural improvements often involve balancing performance requirements against the available physical resources and implementation constraints of the target hardware.",

    "Scientific research depends on systematic observation, reproducible experimentation, accurate measurements, and careful interpretation of collected evidence. Engineers compare alternative designs under controlled conditions to identify their advantages, limitations, and suitability for practical technological applications."
]

torch.manual_seed(2026)
torch.set_num_threads(2)

print("Loading pretrained model...")

tokenizer = AutoTokenizer.from_pretrained(
    MODEL,
    local_files_only=True
)

model = AutoModel.from_pretrained(
    MODEL,
    local_files_only=True,
    use_safetensors=True
)

model.eval()

H = model.config.num_attention_heads
L = model.config.num_hidden_layers

HD = model.config.hidden_size // H

assert HD % D == 0

print("Transformer layers:", L)
print("Attention heads:", H)
print("Original head dimension:", HD)

def pack_int8(matrix):
    a = np.asarray(matrix, dtype=np.int8)
    return a.tobytes()[::-1].hex()

def softmax(x):
    x = x - np.max(x, axis=-1, keepdims=True)
    e = np.exp(x)
    return e / e.sum(axis=-1, keepdims=True)

def quantize(x, gain):
    raw = np.rint(x * gain)
    clipped = int(np.sum((raw < -128) | (raw > 127)))
    return np.clip(raw, -128, 127).astype(np.int8), clipped

inputs = []
metadata = []

q_float_all = []
k_float_all = []
v_float_all = []

q_int_all = []
k_int_all = []
v_int_all = []

p_float_all = []
o_float_all = []
p_quant_all = []
o_quant_all = []

total_clipped = 0
case_id = 0

with torch.inference_mode():

    for text_id, sentence in enumerate(texts):

        tokens = tokenizer(
            sentence,
            return_tensors="pt",
            truncation=True,
            max_length=N
        )

        assert tokens["input_ids"].shape[1] == N, (
            "Text must contain 32 tokens"
        )

        result = model(
            **tokens,
            output_hidden_states=True
        )

        for layer_id in range(L):

            hidden = result.hidden_states[layer_id]

            attention = model.encoder.layer[
                layer_id
            ].attention.self

            Q = attention.query(hidden)
            K = attention.key(hidden)
            V = attention.value(hidden)

            Q = Q.reshape(N, H, HD).cpu().numpy()
            K = K.reshape(N, H, HD).cpu().numpy()
            V = V.reshape(N, H, HD).cpu().numpy()

            for head_id in range(H):

                for slice_id in range(HD // D):

                    start = slice_id * D
                    end = start + D

                    q = Q[:, head_id, start:end]
                    k = K[:, head_id, start:end]
                    v = V[:, head_id, start:end]

                    q_rms = np.sqrt(np.mean(q*q))
                    k_rms = np.sqrt(np.mean(k*k))

                    # Balance Q and K quantization.
                    # Their gain product must remain one
                    # because F6 has fixed score scaling.
                    q_gain = math.sqrt(
                        max(float(k_rms), 1e-8) /
                        max(float(q_rms), 1e-8)
                    )

                    k_gain = 1.0 / q_gain

                    # V has independent output scaling.
                    v_gain = 127.0 / max(
                        float(np.max(np.abs(v))),
                        1e-8
                    )

                    qi, qc = quantize(q, q_gain)
                    ki, kc = quantize(k, k_gain)
                    vi, vc = quantize(v, v_gain)

                    clipped = qc + kc + vc
                    total_clipped += clipped

                    # Floating-point reference for the
                    # selected eight-feature attention slice.
                    sf = (
                        q.astype(np.float64) @
                        k.astype(np.float64).T
                    ) / math.sqrt(D)

                    pf = softmax(sf)
                    of = pf @ v

                    # Quantization-only reference:
                    # exact floating-point softmax applied
                    # to the integer Q/K dot products.
                    sq = (
                        qi.astype(np.float64) @
                        ki.astype(np.float64).T
                    ) / math.sqrt(D)

                    pq = softmax(sq)
                    oq = (
                        pq @ vi.astype(np.float64)
                    ) / v_gain

                    inputs.append(
                        pack_int8(qi) + " " +
                        pack_int8(ki) + " " +
                        pack_int8(vi)
                    )

                    q_float_all.append(q)
                    k_float_all.append(k)
                    v_float_all.append(v)

                    q_int_all.append(qi)
                    k_int_all.append(ki)
                    v_int_all.append(vi)

                    p_float_all.append(pf)
                    o_float_all.append(of)

                    p_quant_all.append(pq)
                    o_quant_all.append(oq)

                    metadata.append([
                        case_id,
                        text_id,
                        layer_id,
                        head_id,
                        slice_id,
                        q_gain,
                        k_gain,
                        v_gain,
                        clipped,
                        np.mean(np.abs(pq-pf)),
                        np.mean(np.abs(oq-of)),
                        np.mean(qi == 0),
                        np.mean(ki == 0)
                    ])

                    case_id += 1

        print(
            f"Text {text_id+1}/{len(texts)} completed."
        )

assert total_clipped == 0, "INT8 clipping detected"

(OUT / "bert_inputs.txt").write_text(
    "\n".join(inputs) + "\n",
    encoding="ascii"
)

with (OUT / "bert_metadata.csv").open(
    "w", newline=""
) as f:

    writer = csv.writer(f)

    writer.writerow([
        "case_id",
        "text_id",
        "layer",
        "head",
        "slice",
        "q_gain",
        "k_gain",
        "v_gain",
        "clipped_elements",
        "quantization_probability_mae",
        "quantization_output_mae",
        "q_zero_fraction",
        "k_zero_fraction"
    ])

    writer.writerows(metadata)

np.savez_compressed(
    OUT / "bert_reference.npz",

    q_float=np.stack(q_float_all),
    k_float=np.stack(k_float_all),
    v_float=np.stack(v_float_all),

    q_int=np.stack(q_int_all),
    k_int=np.stack(k_int_all),
    v_int=np.stack(v_int_all),

    p_float=np.stack(p_float_all),
    o_float=np.stack(o_float_all),

    p_quant=np.stack(p_quant_all),
    o_quant=np.stack(o_quant_all)
)

p_ref = np.stack(p_float_all)
o_ref = np.stack(o_float_all)

p_quant = np.stack(p_quant_all)
o_quant = np.stack(o_quant_all)

print("=" * 60)
print("BERT REAL WORKLOAD GENERATION COMPLETE")
print("=" * 60)

print("Text samples:", len(texts))
print("Attention test cases:", case_id)
print("Matrix dimensions:", N, "x", D)
print("Input elements:", case_id*N*D*3)
print("Expected output elements:", case_id*N*D)
print("Expected probabilities:", case_id*N*N)
print("Clipped INT8 elements:", total_clipped)

print("Quantization-only probability MAE:",
      np.mean(np.abs(p_quant-p_ref)))

print("Quantization-only output MAE:",
      np.mean(np.abs(o_quant-o_ref)))

print("Q zero fraction:",
      np.mean(np.stack(q_int_all) == 0))

print("K zero fraction:",
      np.mean(np.stack(k_int_all) == 0))

print("=" * 60)
print("Saved bert_inputs.txt")
print("Saved bert_reference.npz")
print("Saved bert_metadata.csv")
print("=" * 60)
