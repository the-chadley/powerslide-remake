"""Records the screen (ffmpeg, Desktop Duplication, GPU encoder) and the
speakers (WASAPI loopback) together."""
import subprocess
import threading
import time
import wave

import numpy as np
import soundcard as sc


class Recorder:
    def __init__(self, video_path, wav_path, fps=60):
        self.video_path = video_path
        self.wav_path = wav_path
        self.fps = fps
        self._stop = threading.Event()
        self.audio_t0 = None
        self.video_t0 = None

    def _audio(self):
        spk = sc.default_speaker()
        mic = sc.get_microphone(spk.name, include_loopback=True)
        with wave.open(self.wav_path, "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(48000)
            with mic.recorder(samplerate=48000, channels=2, blocksize=1024) as rec:
                first = True
                while not self._stop.is_set():
                    data = rec.record(numframes=2400)
                    if first:
                        self.audio_t0 = time.perf_counter() - len(data) / 48000
                        first = False
                    w.writeframes((np.clip(data, -1, 1) * 32767).astype("<i2").tobytes())

    def start(self):
        self._t = threading.Thread(target=self._audio, daemon=True)
        self._t.start()
        while self.audio_t0 is None:
            time.sleep(0.01)
        self.proc = subprocess.Popen(
            ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi",
             "-i", f"ddagrab=output_idx=0:framerate={self.fps}:draw_mouse=0",
             "-vf", "hwdownload,format=bgra,format=nv12",
             "-c:v", "h264_amf", "-quality", "quality", "-rc", "cqp", "-qp_i", "16", "-qp_p", "18",
             self.video_path], stdin=subprocess.PIPE)
        # ddagrab's first frame arrives a moment after the process starts.
        self.video_t0 = time.perf_counter() + 0.10   # measured against the race clock

    def stop(self):
        try:
            self.proc.communicate(b"q", timeout=20)
        except Exception:
            self.proc.kill()
        self._stop.set()
        self._t.join(5)
        return self.video_t0 - self.audio_t0   # audio leads video by this much
