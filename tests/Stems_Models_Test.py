"""Run the real stems.cpp worker in a disposable store. Downloads require --online."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import uuid

import numpy as np
import soundfile as sf


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=Path("ReaStems"))
    parser.add_argument("--archives", type=Path, required=True)
    parser.add_argument("--models", type=Path, required=True)
    parser.add_argument("--online", action="store_true")
    parser.add_argument("--cpu", action="store_true")
    parser.add_argument("ids", nargs="+")
    args = parser.parse_args()
    app = args.app.resolve(strict=True)
    catalog = json.loads((app / "models_catalog.json").read_text(encoding="utf-8"))
    models = catalog["models"]
    ps = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    with tempfile.TemporaryDirectory(prefix="ReaStems-models-") as directory:
        root = Path(directory) / "Тест движка"
        downloads = root / "downloads"
        downloads.mkdir(parents=True)
        for part in catalog["drum_runtime"]["archives"]:
            archive = args.archives / part["file"]
            assert hashlib.sha256(archive.read_bytes()).hexdigest() == part["sha256"]
            shutil.copyfile(archive, downloads / part["file"])
        # One second of unpitched, decaying noise between two pads.
        signal = np.zeros((44100 * 3, 2), dtype="float32")
        t = np.arange(44100)[:, None] / 44100
        signal[44100:88200] = np.random.default_rng(7).normal(size=(44100, 2)) * .08 * np.exp(-5 * t)

        # Float WAV encoders can timestamp the PEAK chunk. Reuse exactly the same bytes.
        source = root / "input.wav"
        sf.write(source, signal, 44100, subtype="FLOAT")

        def job(action, **params):
            uid = uuid.uuid4().hex
            work = root / "stems_jobs" / uid
            work.mkdir(parents=True)
            data = dict(id=uid, schema=1, action=action, duration=1, input_frames=len(signal),
                        device="cpu" if args.cpu else "auto", **params)
            (work / "config.json").write_text(json.dumps(data), encoding="utf-8")
            if action == "separate":
                shutil.copyfile(source, work / "input.wav")
            proc = subprocess.run([ps, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                                   "-File", app / "setup/worker.ps1", "-WorkDir", work, "-StateRoot", root],
                                  timeout=420, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
            assert not proc.returncode, proc.stderr[-500:]
            result = json.loads((work / "result.json").read_text(encoding="utf-8-sig"))
            assert result["job_id"] == uid
            if not result["ok"]:
                for log in work.glob("*.log"):
                    print(log.name, log.read_text(encoding="utf-8-sig", errors="replace")[-950:])
                raise AssertionError(result["message"])
            return result

        for key in args.ids:
            model = models[key]
            assert model["engine"] == "stems.cpp"
            path = args.models.resolve() / model["file"]
            if not path.exists() and not args.online:
                raise ValueError(f"{key} not installed. Use --online to download into the test directory.")
            folder = root / "Модели"
            print("Checking", key, flush=True)
            job("install", model=key, folder=str(folder), existing_weights=str(path) if path.exists() else None)
            if not path.exists():
                path = folder / model["file"]
            params = dict(model=key, weights=str(path))
            for split in ([False, True] if model["category"] == "mix" else [False]):
                names = model["stems"]
                if split:
                    kit = models["mdx23c_drumsep"]
                    params.update(split_kit=True, kit_weights=str(args.models.resolve() / kit["file"]))
                    names = [name for name in names if name != "drums"] + kit["stems"]
                result = job("separate", **params)
                assert not result["cached"] and [s["name"] for s in result["stems"]] == names
                for item in result["stems"]:
                    wav = Path(item["wav"])
                    assert wav.is_relative_to(root)
                    data, rate = sf.read(wav, always_2d=True)
                    assert rate == 44100 and data.shape[0] >= 88200 and data.shape[1] == 2 and np.isfinite(data).all()
                again = job("separate", **params)
                assert again["cached"] and again["stems"] == result["stems"], (result, again)
                print(key, result["backend"], names, "WAV + cache OK", flush=True)


if __name__ == "__main__":
    main()
