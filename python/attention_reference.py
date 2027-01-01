
import numpy as np

# Initial accelerator configuration
N = 4
DK = 8

np.random.seed(42)

# Generate sample Q, K, V matrices
Q = np.random.randn(N, DK)
K = np.random.randn(N, DK)
V = np.random.randn(N, DK)


def softmax(x):
    # Numerically stable Softmax
    x_max = np.max(x, axis=-1, keepdims=True)

    exp_x = np.exp(x - x_max)

    return exp_x / np.sum(
        exp_x, axis=-1, keepdims=True
    )


def attention(Q, K, V):

    # Stage 1: Q multiplied by transpose of K
    scores = np.matmul(Q, K.T)

    # Stage 2: Scaling
    scores = scores / np.sqrt(K.shape[-1])

    # Stage 3: Softmax
    weights = softmax(scores)

    # Stage 4: Weighted sum
    output = np.matmul(weights, V)

    return scores, weights, output


scores, weights, output = attention(Q, K, V)

print("Q shape:", Q.shape)
print("K shape:", K.shape)
print("V shape:", V.shape)

print("\nAttention Scores:")
print(scores)

print("\nAttention Weights:")
print(weights)

print("\nFinal Attention Output:")
print(output)

print("\nRow sums of attention weights:")
print(np.sum(weights, axis=-1))
