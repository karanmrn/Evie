"""Offline clip classifier. Python stdlib plus macOS Accelerate only."""
import array
import ctypes as c
import math
import random
import wave

ACC = c.CDLL('/System/Library/Frameworks/Accelerate.framework/Accelerate')
N = 512
Frame = c.c_float * N
ACC.cblas_sgemm.restype = None
ACC.vDSP_DFT_Execute.restype = None
ACC.vDSP_DFT_zop_CreateSetup.restype = c.c_void_p
FFT = c.c_void_p(ACC.vDSP_DFT_zop_CreateSetup(None, c.c_ulong(N), 1))
if not FFT:
    raise RuntimeError('Cannot initialize Accelerate FFT')
WINDOW = [.5 - .5 * math.cos(2 * math.pi * i / 399) for i in range(400)]
EDGES = [2, 5, 8, 12, 16, 21, 27, 34, 42, 52, 64, 78, 95, 116, 141, 172, 210]
STEPS = 24
INPUT = STEPS * (len(EDGES) - 1)
HIDDEN = 16


def read(path):
    with wave.open(str(path)) as f:
        assert f.getparams()[:3] == (1, 2, 16000)
        x = array.array('h', f.readframes(f.getnframes()))
    peak = max(map(abs, x))
    if not peak:
        raise ValueError(f'Empty speech: {path}')
    return [s / peak for s in x]


def noisy(x, db, seed):
    rng = random.Random(seed)
    noise = [rng.gauss(0, 1) for _ in x]
    gain = math.sqrt(sum(s*s for s in x) / sum(z*z for z in noise) * 10**(-db/10))
    return [s + gain*z for s, z in zip(x, noise)]


def features(x):
    # Estimate endpoints from the observed (possibly noisy) 10 ms blocks.
    energy = [sum(s*s for s in x[i:i+160]) for i in range(0, len(x), 160)]
    threshold = .035 * max(energy, default=0.)
    active = [i for i, e in enumerate(energy) if e > threshold]
    if not active:
        return [0.] * INPUT
    start, stop = active[0]*160, (active[-1]+1)*160
    padded = [0.] * 201 + x + [0.] * 400
    zero, real, imag = Frame(), Frame(), Frame()
    bands = []
    for t in range(STEPS):
        j = start + int((t + .5) * (stop - start) / STEPS)
        frame = Frame(*[(padded[j+i+1] - .96*padded[j+i])*w
                        for i, w in enumerate(WINDOW)])
        ACC.vDSP_DFT_Execute(FFT, frame, zero, real, imag)
        power = [real[k]**2 + imag[k]**2 for k in range(EDGES[-1])]
        bands.extend(sum(power[a:b]) / (b-a) for a,b in zip(EDGES, EDGES[1:]))
    floor = max(bands) * 1e-5 + 1e-12
    logs = [math.log(p + floor) for p in bands]
    mean = sum(logs) / INPUT
    return [(v-mean)/3 for v in logs]


def floats(values):
    return (c.c_float * len(values))(*values)


def multiply(x, weights, rows, cols, transpose=False):
    # Row-major X @ W (or X.T @ delta for the input-weight gradient).
    result = (c.c_float * (rows * HIDDEN))()
    ACC.cblas_sgemm(101, 112 if transpose else 111, 111, rows, HIDDEN, cols,
                    c.c_float(1), x, INPUT, weights, HIDDEN, c.c_float(0),
                    result, HIDDEN)
    return result


def sigmoid(z):
    return 1 / (1 + math.exp(-z))


def fit(samples):
    rng = random.Random(923)
    n = len(samples)
    x = floats([v for row, _ in samples for v in row])
    labels = [int(y) for _, y in samples]
    scales = [n / (2 * labels.count(i)) for i in range(2)]
    w = floats([rng.gauss(0, INPUT**-.5) for _ in range(INPUT*HIDDEN)])
    out = [rng.gauss(0, .25) for _ in range(HIDDEN)]
    bias = 0.

    def predict(h):
        return sigmoid(bias + sum(a*b for a,b in zip(h, out)))

    # Full-batch class-balanced binary cross entropy, backprop through tanh.
    for _ in range(80):
        hidden = list(map(math.tanh, multiply(x, w, n, INPUT)))
        grad_out = [0.] * HIDDEN
        grad_bias = 0.
        delta = []
        for i, y in enumerate(labels):
            h = hidden[i*HIDDEN:(i+1)*HIDDEN]
            error = (predict(h) - y) * scales[y] / n
            grad_bias += error
            for k, a in enumerate(h):
                grad_out[k] += error*a
                delta.append(error*out[k]*(1-a*a))
        grad = multiply(x, floats(delta), INPUT, n, transpose=True)
        for i, g in enumerate(grad):
            w[i] -= .15*g
        out = [v - .3*g for v,g in zip(out, grad_out)]
        bias -= .3*grad_bias

    def score(row):
        return predict(map(math.tanh, multiply(floats(row), w, 1, INPUT)))
    return score


def cutoff(negative_scores):
    return math.nextafter(max(negative_scores), math.inf)
