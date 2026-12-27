# FPGA debug and DMA test

## ILA probe map

The ILA samples all six AXI-Stream boundaries at the PL clock. Each data probe
is accompanied by that stream's `TVALID`, `TREADY`, and `TLAST` probes. A
transfer occurs on a clock edge when both `TVALID` and `TREADY` are high;
`TLAST` marks the last transfer in a frame.

| Stage | AXI-Stream boundary | `TDATA` probe | `TVALID` | `TREADY` | `TLAST` |
| --- | --- | ---: | ---: | ---: | ---: |
| PCM + AWGN | `axis_pcm_bridge_0/m_axis` | probe0 (16 bits) | probe6 | probe7 | probe8 |
| STFT | `stft_512_0/m_axis` | probe1 (32 bits) | probe9 | probe10 | probe11 |
| Spectral features | `spectral_features_0/m_axis` | probe2 (48 bits) | probe12 | probe13 | probe14 |
| DNN mask | `dnn_spectral_mask_0/m_axis` | probe3 (48 bits) | probe15 | probe16 | probe17 |
| Spectral mask | `spectral_mask_0/m_axis` | probe4 (32 bits) | probe18 | probe19 | probe20 |
| iSTFT / DMA output | `istft_512_0/m_axis` | probe5 (16 bits) | probe21 | probe22 | probe23 |

For the complex-spectrum probes, `TDATA[31:16]` is signed imaginary data and
`TDATA[15:0]` is signed real data. The 48-bit feature word is packed as
`{imaginary[15:0], real[15:0], magnitude_feature[7:0], noise_feature[7:0]}`;
the DNN word is
`{imaginary[15:0], real[15:0], 1'b0, mask_q7[6:0], 8'b0}`. The PCM probes
carry signed 16-bit samples.

The ILA depth is 16,384 samples. A single trigger cannot guarantee that a
complete frame from the PCM input through the iSTFT fits in one capture because
the FFT and IFFT process frames over many clock cycles. For report-quality
captures, make separate acquisitions with the trigger on the stage being
measured: set that stage's `TVALID`, `TREADY`, and `TLAST` probes to `1`, start
the DMA transfer, and retain the captured frame. This captures the final
accepted beat of the frame while preserving surrounding data and backpressure
information.

## Program the FPGA and capture a trace

1. Connect and power the board, then open the project in Vivado 2025.1.
2. Open **Hardware Manager**, open the target, and connect to the FPGA over
   JTAG.
3. Program the device with
   `Puzhi_Audio_Processing.runs/impl_1/Puzhi_Audio_Processing_wrapper.bit`.
   When prompted for probes, select the matching
   `Puzhi_Audio_Processing.runs/impl_1/Puzhi_Audio_Processing_wrapper.ltx`.
   The `.ltx` must come from the same implementation run as the `.bit`.
4. In the VIO dashboard, keep `probe_out1` (AWGN enable) at `1`. Set
   `probe_out0` (16-bit AWGN scale coefficient) to `0x0000` for a no-noise
   baseline, then try `0x0333`, `0x0666`, and `0x0CCC`. These are raw scale
   codes, not calibrated SNR values. Leave AWGN enabled while streaming; use
   scale `0` rather than disabling its valid/ready source for the baseline.
5. In the ILA dashboard, configure a trigger for the chosen stage's
   `TVALID = 1`, `TREADY = 1`, and `TLAST = 1`. For example, the iSTFT/DMA
   output uses probes 21, 22, and 23. Arm **Run Trigger** before starting the
   DMA transfer. For upstream or downstream stages, use the corresponding
   probe triplet in the table.
6. After the trigger fires, inspect `TDATA` together with the handshake probes.
   Export the waveform/data as CSV from the ILA waveform window and record the
   VIO scale code, trigger stage, and transfer used for the report.

## Send a PCM test block through the pipeline

The PL design has no ADC or DAC. The AXI DMA's MM2S channel supplies 16-bit PCM
samples from PS-accessible memory; its S2MM channel receives the 16-bit iSTFT
output. The repository does not include a Vitis application, so create a
standalone application using the hardware platform exported from this Vivado
project and its generated `XAxiDma` driver.

For a first run, use at least 1,024 signed 16-bit samples (for example, a
sine-wave buffer or a repeatable test pattern). In the application:

1. Initialize the generated AXI DMA driver and use direct/simple mode (the
   design has scatter-gather disabled).
2. Allocate aligned input and output buffers in PS-accessible DDR. Give the
   output buffer enough capacity for the processed block. Flush the input
   buffer from the data cache before DMA and invalidate the output buffer after
   DMA completes.
3. Start the S2MM receive transfer first, then start the MM2S send transfer.
   The MM2S transfer length is the input byte count; the DMA generates the
   input `TLAST` at the end of that transfer. Wait for both channels to finish
   and check their error/status registers.
4. Arm the ILA before starting MM2S. Confirm activity at each stage in order,
   `TVALID && TREADY` handshakes, and `TLAST` at the frame boundary. Compare the
   output buffer for plausible signed PCM values and check that the receive
   transfer completed without DMA errors.
5. Repeat with AWGN scale `0x0000` and nonzero scale codes, keeping all other
   input samples and DMA lengths identical. Save the ILA CSV and output-buffer
   results for each run.

Use the generated address map and `xparameters.h` from the exported hardware
platform rather than hard-coding DMA register or DDR addresses. A connected
board is required to verify actual JTAG programming and DMA behavior; bitstream
generation alone does not exercise the board.
