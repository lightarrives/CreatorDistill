"""Local HDemucs worker. Input and both outputs are stereo float32 at 44.1 kHz."""
import os
import sys

import numpy as np
import torch
from torchaudio.models import hdemucs_high


RATE = 44100
WINDOW = 10 * RATE
OVERLAP = 2 * RATE
STEP = WINDOW - OVERLAP


@torch.inference_mode()
def separate(checkpoint):
    torch.set_num_threads(min(6, os.cpu_count() or 2))
    model = hdemucs_high(sources=["drums", "bass", "other", "vocals"])
    model.load_state_dict(torch.load(checkpoint, weights_only=True, map_location="cpu"))
    model.eval()
    # Map the PCM file so RAM usage is bounded even for long videos.
    audio = np.memmap("mix.f32", dtype="<f4", mode="r").reshape(-1, 2)
    sample = audio[::max(1, len(audio) // 200000)].mean(axis=1)
    scale = max(1e-6, float(sample.std()))
    center = float(sample.mean())
    fade = torch.linspace(0, 1, OVERLAP)
    tail = None
    peaks = [0.0, 0.0]
    with open("music.f32", "wb") as music, open("voice.f32", "wb") as voice:
        for start in range(0, len(audio), STEP):
            block = torch.from_numpy((audio[start:start + WINDOW] - center) / scale).T
            size = block.shape[1]
            last = start + size >= len(audio)
            padded = torch.nn.functional.pad(block, (0, WINDOW - size))
            stems = model(padded.unsqueeze(0))[0, :, :, :size] * scale
            tracks = torch.stack((stems[:3].sum(dim=0), stems[3]))
            if tail is not None:
                tracks[:, :, :OVERLAP].lerp_(tail, 1 - fade)
            count = size if last else STEP
            tail = tracks[:, :, count:].clone()
            for idx, dest in enumerate((music, voice)):
                chunk = tracks[idx, :, :count]
                peaks[idx] = max(peaks[idx], chunk.abs().max().item())
                chunk.T.contiguous().numpy().astype("<f4", copy=False).tofile(dest)
            print("progress", (start + count) * 100 // len(audio), flush=True)
            if last:
                break
    print("peaks", *peaks, flush=True)


if __name__ == "__main__":
    separate(sys.argv[1])
