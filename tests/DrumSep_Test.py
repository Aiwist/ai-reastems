"""Offline test with installed builds, verified ZIPs and a user-supplied loop."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import uuid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True, help="Installed Ai ReaStems with audio.cpp connected")
    parser.add_argument("--archives", type=Path, required=True, help="Directory holding the Core and Vulkan ZIPs")
    parser.add_argument("--kit", type=Path, required=True)
    parser.add_argument("--mix", type=Path, required=True, help="HTDemucs or HTDemucs 6s GGUF for audio.cpp")
    parser.add_argument("--wav", type=Path, required=True, help="Short stereo WAV, 44100 Hz")
    args = parser.parse_args()
    app = args.app.resolve(strict=True)
    catalog = json.loads((app / "models_catalog.json").read_text(encoding="utf-8"))
    kit_id = "mdx23c_drumsep"
    kit = catalog["models"][kit_id]
    mix_id = next((k for k in ("htdemucs", "htdemucs_6s")
                   if catalog["models"][k]["bytes"] == args.mix.stat().st_size), None)
    if not mix_id:
        parser.error("--mix expects the HTDemucs or HTDemucs 6s weights for audio.cpp")
    mix = catalog["models"][mix_id]
    runtime = catalog["drum_runtime"]
    ps = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    for path, spec in [(args.kit, kit), (args.mix, mix)] + [
        (args.archives / a["file"], a) for a in runtime["archives"]
    ]:
        with path.open("rb") as f:
            assert hashlib.file_digest(f, "sha256").hexdigest() == spec["sha256"].lower()
    with tempfile.TemporaryDirectory(prefix="reastems-qa-") as directory:
        root = Path(directory) / "Данные проекта"
        (root / "downloads").mkdir(parents=True)
        (root / ".stems_storage_context.json").write_text(json.dumps({
            "schema": 1, "mode": "portable", "data_root": str(root), "resource_root": directory,
        }), encoding="utf-8")
        for a in runtime["archives"]:
            shutil.copyfile(args.archives / a["file"], root / "downloads" / a["file"])
        model = Path(directory) / "Набор моделей" / kit["file"]
        model.parent.mkdir()
        shutil.copyfile(args.kit, model)

        def job(action="separate", fail=False, **params):
            job_id = uuid.uuid4().hex
            work = root / "stems_jobs" / job_id
            work.mkdir(parents=True)
            data = dict(id=job_id, schema=1, action=action, duration=1, device="auto", **params)
            (work / "config.json").write_text(json.dumps(data), encoding="utf-8")
            if action == "separate":
                shutil.copyfile(args.wav, work / "input.wav")
            subprocess.run([ps, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
                            "-File", app / "setup/worker.ps1", "-WorkDir", work, "-StateRoot", root],
                           timeout=240, check=True, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
            result = json.loads((work / "result.json").read_text(encoding="utf-8"))
            assert result["job_id"] == job_id and result["ok"] != fail, result
            assert not list(work.glob("model-*.gguf"))
            for stem in result.get("stems", []):
                assert stem["wav"].startswith("@data/")
                assert (root / stem["wav"].removeprefix("@data/")).stat().st_size > 44
            return result

        install = dict(action="install", model=kit_id, existing_weights=str(model), folder=str(root / "models"))
        job(**install)
        assert not (root / "models" / kit["file"]).exists()
        direct = dict(model=kit_id, weights=str(model))
        drums = job(**direct)
        assert [x["name"] for x in drums["stems"]] == kit["stems"]
        assert job(**direct)["cached"]
        print("DrumSep, Unicode model and data paths, cache OK", flush=True)
        source = dict(model=mix_id, weights=str(args.mix.resolve()))
        raw = job(**source)
        assert [x["name"] for x in raw["stems"]] == mix["stems"]
        two = dict(**source, split_kit=True, kit_weights=str(model))
        joined = job(**two)
        expected = [n for n in mix["stems"] if n != "drums"] + kit["stems"]
        assert [x["name"] for x in joined["stems"]] == expected
        assert joined["kit_backend"] in ("cpu", "vulkan")
        assert not joined["cached"] and job(**two)["cached"]
        assert job(**source)["stems"] == raw["stems"]
        assert all(x in raw["stems"] for x in joined["stems"] if x["name"] in mix["stems"])
        print("Cached mix, kit from cached drums and separate results OK", flush=True)
        # Corrupt only our disposable copy, leaving its size intact.
        with (root / runtime["root"] / runtime["file"]).open("r+b") as f:
            f.write(b"XX")
        damaged = job(fail=True, **two)
        assert damaged["repair_model"] == kit_id
        assert job(**source)["cached"]
        job(**install)
        assert job(**two)["cached"]
        print("Runtime verification, repair and unaffected mix mode OK")


if __name__ == "__main__":
    main()
