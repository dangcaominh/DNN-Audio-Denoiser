# Training the spectral-mask network

The RTL contains a small 2-32-1 ReLU network. Its input features are the
log-magnitude of the current complex FFT bin and the running per-bin noise
estimate. The output is a Q1.15 gain applied to both components by the
spectral-mask stage. The checked-in `dnn_*.mem` files produce a near-unity
fallback gain; they are not trained denoising weights.

## Prepare training audio

Provide a directory of clean, 16-bit PCM WAV recordings. Mono and stereo files
are accepted; audio is mixed to mono and resampled to 16 kHz. The script adds
random AWGN at SNRs from -5 dB to 20 dB, computes 512-point square-root-Hann
spectra with a 256-sample hop, and trains against the ideal ratio mask
`|clean| / (|clean| + |noise|)`. To bound memory use, each example is a random
10-second crop by default; adjust it with `--max-seconds-per-example`.

```powershell
python tools\train_spectral_mask.py --clean-dir D:\data\clean_speech --epochs 100
```

Training requires NumPy. The script prints training and held-out AWGN-mixture
mask MSE, then writes quantized INT8 weights and fixed-point biases
(`dnn_w0.mem`, `dnn_w1.mem`, `dnn_b0.mem`, `dnn_wo.mem`, `dnn_bo.mem`) into
`Puzhi_Audio_Processing.srcs\sources_1\new`. The exported weights replace the
pass-through fallback.

After training, reset and rerun the `Puzhi_Audio_Processing_dnn_spectral_mask_0_0_synth_1`
out-of-context synthesis run and then `synth_1` in Vivado so the new memory
contents are included in the hardware.

The quality of the result depends on representative clean speech and validation
on separate recordings. The included fallback only verifies the hardware data
path; it does not perform useful noise reduction.

The streaming frontend uses a 256-sample hop. For DMA buffers, use sample
counts divisible by 256; a partial final hop is zero-padded to the next hop.
