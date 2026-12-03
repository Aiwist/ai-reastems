"""Run the Windows worker against a real DrumSep model in Unicode job paths."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import uuid
import wave


ROOT = Path(__file__).resolve().parents[1]
MODEL = "mdx23c_drumsep"


def run_job(worker, base, model, frames, device="cpu"):
    state = base / "\u0414\u0430\u043d\u043d\u044b\u0435"
    job_id = uuid.uuid4().hex
    job = state / "stems_jobs" / job_id
    job.mkdir(parents=True)
    (job / "config.json").write_text(json.dumps({
        "schema": 1, "id": job_id, "action": "separate", "model": MODEL,
        "duration": len(frames) / (44100 * 4), "weights": str(model), "device": device,
    }), encoding="utf-8")
    with wave.open(str(job / "input.wav"), "wb") as stream:
        stream.setparams((2, 2, 44100, 0, "NONE", "not compressed"))
        stream.writeframes(frames)
    powershell = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    child = subprocess.run(
        [powershell, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
         "-File", worker, "-WorkDir", job, "-StateRoot", state],
        capture_output=True, timeout=100, creationflags=subprocess.CREATE_NO_WINDOW,
    )
    if child.returncode:
        raise RuntimeError(f"Worker exit {child.returncode}: {child.stderr!r}")
    result = json.loads((job / "result.json").read_text(encoding="utf-8"))
    if not result["ok"]:
        raise RuntimeError(result["message"])
    assert not list(job.glob("model-*.gguf")), "Temporary GGUF remained after separation"
    return result, state


def validate(result, state, expected_stems, cached):
    assert result["cached"] is cached, result
    assert {stem["name"] for stem in result["stems"]} == expected_stems, result
    for stem in result["stems"]:
        name = stem["wav"]
        path = state / name.removeprefix("@data/") if name.startswith("@data/") else Path(name)
        assert path.stat().st_size > 44, path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--app", type=Path, default=ROOT / "ReaStems")
    args = parser.parse_args()
    app = args.app.resolve(strict=True)
    entry = json.loads((app / "models_catalog.json").read_text(encoding="utf-8"))["models"][MODEL]
    source = args.model.resolve(strict=True)
    with source.open("rb") as stream:
        assert hashlib.file_digest(stream, "sha256").hexdigest().lower() == entry["sha256"].lower()
    worker = app / "setup" / "worker.ps1"
    expected_stems = set(entry["stems"])

    with tempfile.TemporaryDirectory(prefix="reastems-qa-", dir=ROOT) as folder:
        root = Path(folder)
        profile = root / "\u041f\u0440\u043e\u0444\u0438\u043b\u044c"
        weights = profile / "models" / entry["file"]
        weights.parent.mkdir(parents=True)
        shutil.copyfile(source, weights)
        frames = b"\x01\x00\x02\x00" * 4410
        # The model and WAV share the Unicode profile, with an ASCII model suffix.
        result, state = run_job(worker, profile, weights, frames)
        validate(result, state, expected_stems, cached=False)
        cached, state = run_job(worker, profile, weights, frames)
        validate(cached, state, expected_stems, cached=True)
        print("Shared Unicode profile: 6 stems and cache reuse", flush=True)

        # A separate Unicode directory needs a local model alias. A read-only
        # source forces the copy case so the original's attributes stay intact.
        separate = root / "[\u041c\u043e\u0434\u0435\u043b\u0438]" / entry["file"]
        separate.parent.mkdir()
        weights.rename(separate)
        separate.chmod(stat.S_IREAD)
        try:
            result, state = run_job(worker, profile, separate, frames + b"\x01\x00\x02\x00")
            validate(result, state, expected_stems, cached=False)
            assert separate.exists() and not separate.stat().st_mode & stat.S_IWRITE
        finally:
            separate.chmod(stat.S_IREAD | stat.S_IWRITE)
        print("Separate Unicode model folder: 6 stems, copy removed, original preserved", flush=True)


if __name__ == "__main__":
    main()
