"""Exercise the audio.cpp worker and its cache with Unicode Windows paths."""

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


ROOT = Path(__file__).resolve().parents[1]


def run_job(worker, base, model, model_id, audio, backend):
    state = base / "\u0414\u0430\u043d\u043d\u044b\u0435"
    job_id = uuid.uuid4().hex
    job = state / "stems_jobs" / job_id
    job.mkdir(parents=True)
    # Mirror storage:prepare() so the real path codec sees DeFormer's "keys" stem.
    (state / ".stems_storage_context.json").write_text(json.dumps({
        "schema": 1, "mode": "portable", "data_root": str(state), "resource_root": str(base),
    }), encoding="utf-8")
    (job / "config.json").write_text(json.dumps({
        "schema": 1, "id": job_id, "action": "separate", "model": model_id,
        "duration": 1, "weights": str(model), "device": backend,
    }), encoding="utf-8")
    shutil.copyfile(audio, job / "input.wav")
    powershell = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    child = subprocess.run(
        [powershell, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
         "-File", worker, "-WorkDir", job, "-StateRoot", state],
        capture_output=True, timeout=240, creationflags=subprocess.CREATE_NO_WINDOW,
    )
    if child.returncode:
        raise RuntimeError(f"Worker exit {child.returncode}: {child.stderr!r}")
    result = json.loads((job / "result.json").read_text(encoding="utf-8"))
    if not result["ok"]:
        raise RuntimeError(result["message"])
    assert not list(job.glob("model-*.gguf")), "Temporary GGUF remained after separation"
    if backend != "auto":
        assert result["backend"] == backend and not result["cpu_fallback"]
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
    parser.add_argument("--backend", choices=("auto", "cuda", "vulkan", "cpu"), default="auto")
    parser.add_argument("--model-id", default="deformer_s")
    parser.add_argument("--runtime", type=Path, required=True,
                        help="Official audio.cpp runtime directory under its shared versions folder")
    parser.add_argument("--input", type=Path, required=True, help="Short 44.1 kHz stereo WAV")
    parser.add_argument("--app", type=Path, default=ROOT / "ReaStems")
    args = parser.parse_args()
    app = args.app.resolve(strict=True)
    entry = json.loads((app / "models_catalog.json").read_text(encoding="utf-8"))["models"][args.model_id]
    runtime = args.runtime.resolve(strict=True)
    if runtime.parent.name != "versions" or not (runtime / "audiocpp_cli.exe").is_file():
        parser.error("--runtime must be under the shared audio.cpp versions folder")
    audio = args.input.resolve(strict=True)
    source = args.model.resolve(strict=True)
    with source.open("rb") as stream:
        assert hashlib.file_digest(stream, "sha256").hexdigest().lower() == entry["sha256"].lower()
    expected_stems = set(entry["stems"])

    with tempfile.TemporaryDirectory(prefix="reastems-qa-", dir=ROOT) as folder:
        root = Path(folder)
        payload = root / "payload"
        manifest = app / "manifest.json"
        files = json.loads(manifest.read_text(encoding="utf-8"))["files"]
        for name in [*files, "manifest.json"]:
            destination = payload / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(app / name, destination)
        (payload / "audio_cpp_root.txt").write_text(str(runtime.parent.parent), encoding="utf-8")
        (payload / "runtime").mkdir()
        (payload / "runtime" / "current.txt").write_text(runtime.name, encoding="utf-8")
        worker = payload / "setup" / "worker.ps1"
        profile = root / "\u041f\u0440\u043e\u0444\u0438\u043b\u044c"
        weights = profile / "models" / entry["file"]
        weights.parent.mkdir(parents=True)
        shutil.copyfile(source, weights)
        # The model and WAV share the Unicode profile, with an ASCII model suffix.
        result, state = run_job(worker, profile, weights, args.model_id, audio, args.backend)
        validate(result, state, expected_stems, cached=False)
        cached, state = run_job(worker, profile, weights, args.model_id, audio, args.backend)
        validate(cached, state, expected_stems, cached=True)
        print(f"Shared Unicode profile: {len(expected_stems)} stems and cache reuse", flush=True)

        # A separate Unicode directory needs a local model alias. A read-only
        # source forces the copy case so the original's attributes stay intact.
        separate = root / "[\u041c\u043e\u0434\u0435\u043b\u0438]" / entry["file"]
        separate.parent.mkdir()
        weights.rename(separate)
        separate.chmod(stat.S_IREAD)
        try:
            result, state = run_job(worker, profile / "alias", separate, args.model_id, audio, args.backend)
            validate(result, state, expected_stems, cached=False)
            assert separate.exists() and not separate.stat().st_mode & stat.S_IWRITE
        finally:
            separate.chmod(stat.S_IREAD | stat.S_IWRITE)
        print("Separate Unicode model folder: alias removed and original preserved", flush=True)


if __name__ == "__main__":
    main()
