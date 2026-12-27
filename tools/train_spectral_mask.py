#!/usr/bin/env python3
"""Train and export the 2-32-1 INT8 spectral-mask network."""

from __future__ import annotations

import argparse
import math
import wave
from pathlib import Path

import numpy as np


FFT_SIZE = 512
HOP_SIZE = FFT_SIZE // 2
HIDDEN_SIZE = 32


def read_wav(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as stream:
        channels = stream.getnchannels()
        sample_width = stream.getsampwidth()
        sample_rate = stream.getframerate()
        frames = stream.readframes(stream.getnframes())
    if sample_width != 2:
        raise ValueError(f"{path}: expected 16-bit PCM WAV")
    audio = np.frombuffer(frames, dtype="<i2").astype(np.float32) / 32768.0
    if channels > 1:
        audio = audio.reshape(-1, channels).mean(axis=1)
    if sample_rate != 16000:
        old_positions = np.arange(audio.size, dtype=np.float64)
        new_size = int(round(audio.size * 16000 / sample_rate))
        audio = np.interp(
            np.linspace(0, max(0, audio.size - 1), new_size),
            old_positions,
            audio,
        ).astype(np.float32)
    return audio


def framed_spectra(audio: np.ndarray, window: np.ndarray) -> np.ndarray:
    if audio.size < FFT_SIZE:
        audio = np.pad(audio, (0, FFT_SIZE - audio.size))
    starts = range(0, audio.size - FFT_SIZE + 1, HOP_SIZE)
    frames = np.stack([audio[i:i + FFT_SIZE] for i in starts])
    return np.fft.rfft(frames * window, axis=1) / FFT_SIZE


def hw_magnitude(spectrum: np.ndarray) -> np.ndarray:
    return np.minimum(
        np.rint((np.abs(spectrum.real) + np.abs(spectrum.imag)) * 32768.0),
        65535,
    ).astype(np.uint32)


def log_feature(magnitude: np.ndarray) -> np.ndarray:
    feature = np.rint((np.log2(magnitude.astype(np.float64) + 1.0) - 8.0) * 16.0)
    return np.clip(feature, -127, 127).astype(np.int8)


def update_noise_floor(magnitude: np.ndarray, floor: np.ndarray) -> np.ndarray:
    lower = magnitude < floor
    falling = (floor - magnitude) >> 4
    rising = (magnitude - floor) >> 8
    floor = np.where(lower, floor - falling, floor + rising)
    return np.clip(floor, 1, 65535).astype(np.uint32)


def make_training_data(
    clean_files: list[Path],
    examples_per_file: int,
    max_seconds_per_example: float,
    rng: np.random.Generator,
) -> tuple[np.ndarray, np.ndarray]:
    window = np.sqrt(0.5 - 0.5 * np.cos(2 * np.pi * np.arange(FFT_SIZE) / FFT_SIZE))
    features: list[np.ndarray] = []
    targets: list[np.ndarray] = []

    for path in clean_files:
        clean = read_wav(path)
        if clean.size < FFT_SIZE:
            clean = np.pad(clean, (0, FFT_SIZE - clean.size))
        for _ in range(examples_per_file):
            max_samples = max(FFT_SIZE, round(max_seconds_per_example * 16000))
            if clean.size > max_samples:
                start = int(rng.integers(0, clean.size - max_samples + 1))
                segment = clean[start:start + max_samples]
            else:
                segment = clean
            scale = rng.uniform(0.2, 1.0)
            speech = segment * scale
            snr_db = rng.uniform(-5.0, 20.0)
            noise_std = max(float(np.sqrt(np.mean(speech * speech))), 1e-4)
            noise_std *= 10 ** (-snr_db / 20.0)
            noise = rng.normal(0.0, noise_std, speech.size).astype(np.float32)
            noisy_spectrum = framed_spectra(speech + noise, window)
            clean_spectrum = framed_spectra(speech, window)
            noise_spectrum = framed_spectra(noise, window)

            noisy_mag = hw_magnitude(noisy_spectrum)
            clean_mag = hw_magnitude(clean_spectrum).astype(np.float32)
            noise_mag = hw_magnitude(noise_spectrum).astype(np.float32)
            floor = np.ones(noisy_mag.shape[1], dtype=np.uint32)
            for frame_index in range(noisy_mag.shape[0]):
                current = noisy_mag[frame_index]
                first = log_feature(current)
                second = log_feature(floor)
                features.append(np.stack((first, second), axis=1))
                target = clean_mag[frame_index] / (
                    clean_mag[frame_index] + noise_mag[frame_index] + 1.0
                )
                targets.append(target.astype(np.float32))
                floor = update_noise_floor(current, floor)

    x_q = np.concatenate(features, axis=0).astype(np.float32)
    y = np.concatenate(targets).astype(np.float32)
    return np.clip(x_q / 127.0, -1.0, 1.0), np.clip(y, 0.0, 1.0)


def quantize_weight(value: np.ndarray) -> np.ndarray:
    return np.clip(np.rint(value * 127.0), -127, 127).astype(np.int8)


def quantize_bias(value: np.ndarray) -> np.ndarray:
    return np.clip(np.rint(value * (127.0 * 128.0)), -(1 << 31), (1 << 31) - 1).astype(
        np.int64
    )


def predict_fixed(
    x: np.ndarray, w1: np.ndarray, b1: np.ndarray, w2: np.ndarray, b2: np.ndarray
) -> np.ndarray:
    w1q = quantize_weight(w1).astype(np.float32) / 127.0
    w2q = quantize_weight(w2).astype(np.float32) / 127.0
    b1q = quantize_bias(b1).astype(np.float32) / (127.0 * 128.0)
    b2_value = np.asarray(b2).reshape(-1)
    b2q = float(quantize_bias(b2_value)[0]) / (127.0 * 128.0)
    hidden = np.maximum(x @ w1q + b1q, 0.0)
    hidden = np.clip(np.rint(hidden * 127.0) / 127.0, 0.0, 1.0)
    output = hidden @ w2q + b2q
    return np.clip(np.rint(np.clip(output, 0.0, 1.0) * 127.0) / 127.0, 0.0, 1.0)


def train(
    x: np.ndarray,
    y: np.ndarray,
    epochs: int,
    batch_size: int,
    learning_rate: float,
    seed: int,
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, float]:
    rng = np.random.default_rng(seed)
    w1 = rng.normal(0.0, 0.12, (2, HIDDEN_SIZE)).astype(np.float32)
    b1 = np.zeros(HIDDEN_SIZE, dtype=np.float32)
    w2 = rng.normal(0.0, 0.04, HIDDEN_SIZE).astype(np.float32)
    b2 = np.float32(0.9)
    last_loss = math.inf

    for epoch in range(epochs):
        order = rng.permutation(x.shape[0])
        epoch_loss = 0.0
        for start in range(0, order.size, batch_size):
            indices = order[start:start + batch_size]
            xb = x[indices]
            yb = y[indices]
            w1q = quantize_weight(w1).astype(np.float32) / 127.0
            w2q = quantize_weight(w2).astype(np.float32) / 127.0
            b1q = quantize_bias(b1).astype(np.float32) / (127.0 * 128.0)
            b2q = float(quantize_bias(np.asarray([b2]))[0]) / (127.0 * 128.0)

            z1 = xb @ w1q + b1q
            h = np.maximum(z1, 0.0)
            hq = np.clip(np.rint(h * 127.0) / 127.0, 0.0, 1.0)
            z2 = hq @ w2q + b2q
            prediction = np.clip(np.rint(np.clip(z2, 0.0, 1.0) * 127.0) / 127.0, 0.0, 1.0)
            error = prediction - yb
            epoch_loss += float(np.mean(error * error)) * indices.size

            # Straight-through gradients through the fixed-point rounding.
            grad_out = (2.0 / indices.size) * error
            grad_out *= ((z2 > 0.0) & (z2 < 1.0))
            grad_w2 = hq.T @ grad_out
            grad_b2 = np.sum(grad_out)
            grad_h = grad_out[:, None] * w2q[None, :]
            grad_z1 = grad_h * (z1 > 0.0) * (h < 1.0)
            grad_w1 = xb.T @ grad_z1
            grad_b1 = np.sum(grad_z1, axis=0)

            w1 -= learning_rate * grad_w1
            b1 -= learning_rate * grad_b1
            w2 -= learning_rate * grad_w2
            b2 -= learning_rate * grad_b2
        last_loss = epoch_loss / x.shape[0]
        print(f"epoch {epoch + 1:03d}/{epochs}: mask_mse={last_loss:.6f}")

    return w1, b1, w2, np.asarray([b2], dtype=np.float32), last_loss


def write_mem(path: Path, values: np.ndarray, width: int, signed: bool) -> None:
    mask = (1 << width) - 1
    with path.open("w", encoding="ascii", newline="\n") as stream:
        for value in values.reshape(-1):
            integer = int(value)
            stream.write(f"{integer & mask:0{width // 4}x}\n")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--clean-dir", type=Path, required=True, help="Directory of clean 16-bit WAV files")
    parser.add_argument(
        "--validation-dir",
        type=Path,
        help="Separate clean WAV directory for held-out validation",
    )
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).resolve().parents[1] / "Puzhi_Audio_Processing.srcs" / "sources_1" / "new")
    parser.add_argument("--examples-per-file", type=int, default=8)
    parser.add_argument("--validation-examples-per-file", type=int, default=2)
    parser.add_argument("--max-seconds-per-example", type=float, default=10.0)
    parser.add_argument("--epochs", type=int, default=100)
    parser.add_argument("--batch-size", type=int, default=1024)
    parser.add_argument("--learning-rate", type=float, default=0.01)
    parser.add_argument("--seed", type=int, default=7)
    args = parser.parse_args()
    if (
        args.examples_per_file < 1
        or args.validation_examples_per_file < 1
        or args.max_seconds_per_example <= 0
        or args.epochs < 1
        or args.batch_size < 1
    ):
        parser.error("example counts, epochs, and batch size must be positive")

    clean_files = sorted(args.clean_dir.rglob("*.wav"))
    if not clean_files:
        parser.error(f"No WAV files found under {args.clean_dir}")
    validation_files = sorted((args.validation_dir or args.clean_dir).rglob("*.wav"))
    if not validation_files:
        parser.error(f"No WAV files found under {args.validation_dir}")
    x, y = make_training_data(
        clean_files,
        args.examples_per_file,
        args.max_seconds_per_example,
        np.random.default_rng(args.seed),
    )
    validation_x, validation_y = make_training_data(
        validation_files,
        args.validation_examples_per_file,
        args.max_seconds_per_example,
        np.random.default_rng(args.seed + 1),
    )
    if x.shape[0] == 0:
        parser.error("The WAV files did not contain any complete 512-sample frame")
    print(
        f"training bins: {x.shape[0]:,}; clean WAV files: {len(clean_files)}; "
        f"validation WAV files: {len(validation_files)}"
    )

    w1, b1, w2, b2, loss = train(
        x, y, args.epochs, args.batch_size, args.learning_rate, args.seed
    )
    validation_loss = float(np.mean((predict_fixed(validation_x, w1, b1, w2, b2) - validation_y) ** 2))
    args.output_dir.mkdir(parents=True, exist_ok=True)
    write_mem(args.output_dir / "dnn_w0.mem", quantize_weight(w1[0]), 8, True)
    write_mem(args.output_dir / "dnn_w1.mem", quantize_weight(w1[1]), 8, True)
    write_mem(args.output_dir / "dnn_b0.mem", quantize_bias(b1), 32, True)
    write_mem(args.output_dir / "dnn_wo.mem", quantize_weight(w2), 8, True)
    write_mem(args.output_dir / "dnn_bo.mem", quantize_bias(b2), 32, True)
    print(
        f"exported 2-32-1 Q7 weights to {args.output_dir}; "
        f"train_mask_mse={loss:.6f}; validation_mask_mse={validation_loss:.6f}"
    )


if __name__ == "__main__":
    main()
