<p align="center">
  <img src="Media/Ai_ReaStems_0.9.0_Boosty_1x1.png" width="640" alt="Ai ReaStems 0.9.0 for REAPER with DeFormer-S and individual drum tracks">
</p>

# Ai ReaStems

Ai ReaStems splits audio into stems right inside REAPER. Select audio on a
track, pick a model and choose which stems to add to the project. Processing
runs locally with audio.cpp and stems.cpp. Every selected stem appears on its own track
below the source or at the end of the project.

Russian version: [README.ru.md](README.ru.md)

[Windows installer](https://github.com/Aiwist/ai-reastems/releases/latest) · [Install via ReaPack](#installation-via-reapack) · [Main window](https://github.com/Aiwist/ai-reastems/blob/main/Media/screenshots/main-window.png) · [Settings](https://github.com/Aiwist/ai-reastems/blob/main/Media/screenshots/settings.png)

## Features

- Split a mix into up to 12 instruments with DeFormer.
- Split into four or six stems with HTDemucs and BS-RoFormer SW.
- Extract vocals and instrumental backing with the dedicated RoFormer models.
- Remove noise, echo or reverb and listen to the removed signal separately.
- Process one or several items on a track, respecting stretch markers and the
  playback rate of active takes. Gaps are filled with silence and overlaps are
  summed.

## Interface

Select one or more items on one track. Choose an installed model and device,
then switch on the channels you want. Each channel has a matching waveform
colour in the review screen. Narrow windows show one column.
The top waveform controls the REAPER transport before separation.

With **Review before inserting** enabled, you can change the selection after
separation. Install SWS to audition an individual stem or the rendered source
in this view. Click **Insert into project** to add the checked tracks.
Turn review off for immediate insertion. The history icon reopens recent
results for the same unchanged source while this window is open.

## Models

Click the gear in the top right to open Settings in the main window. The back
arrow returns to the previous page. Click the gear again to return to your stems.
The last card in Settings links to [Aiwist on Boosty](https://boosty.to/aiwist).

In **Settings → Models**, select the **audio.cpp** or **stems.cpp** tab
and click **Install** next to a model. The main window lists installed models
only, grouped by engine. Ai ReaStems checks file size and
SHA-256 before processing. DeFormer weights are licensed under CC BY-NC 4.0.

### audio.cpp

| Model | Output | GGUF download |
| --- | --- | ---: |
| HTDemucs | drums, bass, vocals, other | 84 MB |
| HTDemucs 6s | four stems plus guitar and piano | 55 MB |
| DeFormer-S | 12 instrument families | 98 MB |
| DeFormer-M | 12 instrument families | 317 MB |
| BS-RoFormer SW | drums, bass, vocals, guitar, piano, other | 188 MB |
| Mel-Band RoFormer | vocals, instrumental | 457 MB |
| BS-RoFormer ep368 | vocals, instrumental | 173 MB |

DeFormer provides separate acoustic and electric guitar stems, piano and keys,
strings, winds, pitched percussion, sitar, effects, drums, bass and vocals.

### stems.cpp

The first model on this tab installs the [official stems.cpp 0.1.10 build](https://github.com/betweentwomidnights/stems.cpp/releases/tag/v0.1.10)
for Windows x64 (Core and Vulkan, 17 MB total) if needed. All ten models share
this installation and run on Vulkan or CPU, independently of audio.cpp.

| Model | Output | GGUF download |
| --- | --- | ---: |
| UVR DeNoise Lite | clean audio, noise | 17.6 MB |
| UVR DeNoise | clean audio, noise | 126.7 MB |
| UVR DeEcho Normal | de-echoed audio, echo | 126.7 MB |
| UVR DeEcho Aggressive | de-echoed audio, echo | 126.7 MB |
| UVR DeEcho DeReverb | dry audio, reverb | 223.1 MB |
| BS-RoFormer Room DeReverb | dry audio, reverb | 117.8 MB |
| MDX23C DrumSep | kick, snare, toms, hi-hat, ride, crash | 437.5 MB |
| HTDemucs FT | drums, bass, other, vocals | 671.9 MB |
| BS-RoFormer (ViperX 317) | vocals, instrumental | 639.1 MB |
| MDX-Net Kim Vocal 2 | vocals, instrumental | 66.7 MB |

Cleanup models select only the processed track by default. Enable **Review before inserting** to audition the removed noise, echo or reverb. Check the second track
to import it as well.

### Drum kits

Install **MDX23C DrumSep** on the **stems.cpp** tab.

- **Drum loop or isolated drums** — select MDX23C DrumSep directly. Choose Auto
  (Vulkan or CPU) or force CPU. This mode works without audio.cpp.
- **Full mix** — pick a mix model and enable **Split into drum kit pieces**.
  First, the selected mix model extracts the drums. DrumSep then splits only that stem.
  The six kit pieces replace the combined drums track. Select the pieces and
  other instruments to keep. Leave the switch off for the original mix stems.

REAPER groups the selected kit pieces in a new track folder called `drums`.
The folder has no audio item of its own. Other instruments stay outside it.
If no kit pieces are selected, the script skips the folder.

The stages cache their results separately. The shared audio.cpp build and its
GPU settings stay in place.

### Updating stems.cpp

In **Settings → Engines and diagnostics → stems.cpp · Separation and cleanup**, select **Check for updates**.
Ai ReaStems checks the [stable GitHub release](https://github.com/betweentwomidnights/stems.cpp/releases/latest)
on demand. If a newer build is available, **Update to …** shows its version
and download size.

The updater downloads Core and Vulkan for Windows x64, verifies the SHA-256
digests and checks the command line interface before switching builds.
Use **Restore version …** to switch back to the previous local build offline.
Updates leave model weights and audio.cpp settings intact. See **stems.cpp log**
for details.

## Installation via ReaPack

1. Install [ReaPack](https://reapack.com) if you don't have it.
2. In REAPER open *Extensions → ReaPack → Import repositories…*
3. Paste the Aiwist scripts index URL. It is the single address for every
   Aiwist script; new ones appear there automatically:

   ```
   https://github.com/Aiwist/ai-scripts/raw/main/index.xml
   ```

4. Press *OK*, then *Extensions → ReaPack → Browse packages*, find
   **Ai ReaStems** and install the package.
5. If **ReaImGui** is not installed yet, get it from the *ReaTeam Extensions*
   repository.
6. Open **Actions → Show action list**, find `Aiwist_ReaStems.lua` and press
   **Run**.

ReaPack installs the script, fonts and licenses. Ai ReaStems connects a compatible
shared audio.cpp build when it starts. If your model requires audio.cpp and
it is missing, click **Set up audio.cpp**. For cleanup, go straight to
**Settings → Models → stems.cpp**.

## Installation on Windows

Download the Windows setup ZIP from **Releases**.
Unpack the archive completely, run `Установить.bat` and choose the REAPER
resource folder. The installer verifies the package, installs Ai ReaStems with
ReaImGui if needed and adds the script to the Actions list. Windows x64 and REAPER x64 are supported.

In REAPER open **Actions → Show action list**, find `Aiwist_ReaStems.lua` and
press **Run**. Models are loaded separately from the script settings.

For manual installation, copy the contents of `ReaStems/` into
`Scripts/Aiwist/ReaStems` inside the REAPER resource folder and add
`Aiwist_ReaStems.lua` through **New action → Load ReaScript**.

Ai ReaStems is the new name of Ai Stems. On update the script reads the
previous settings.

### Upgrading from 0.2.6

Use the **audio.cpp** tab for HTDemucs, HTDemucs 6s and Mel-Band RoFormer.
The previous stems.cpp weights for HTDemucs, HTDemucs 6s and Mel-Band RoFormer
are incompatible. For the other models, Ai ReaStems can reuse matching GGUF files from your models folder.
If the GitHub API returns HTTP 403, Ai ReaStems uses a built-in list of verified audio.cpp 0.9.9 downloads for CPU, Vulkan, CUDA 12.4 and CUDA 13.3. Updates can be checked again when the API is available. Preview builds are excluded.

## Folders and models

| Stored data | Default folder |
| --- | --- |
| Script | `<REAPER resources>/Scripts/Aiwist/ReaStems` |
| Shared audio.cpp builds | `%LOCALAPPDATA%/Audio.cpp/versions` |
| Data, temporary WAV files and cache | `%LOCALAPPDATA%/Aiwist/Ai ReaStems` |
| New GGUF models | `%LOCALAPPDATA%/Ai ReaStems/models` |

With a portable REAPER, data is stored in `<REAPER resources>/Data/Ai ReaStems`
by default and models in its `models` subfolder. You can paste a new path and
press **Apply**. Reopen the script after changing the data folder.

Ai ReaStems uses the same audio.cpp store and registry as Ai YuE2 and Ai Slovo.
The **audio.cpp · Audio** section checks official GitHub releases on
request, reuses installed builds, and allows rollback. Each installation
pins its own engine version. Compatible GGUF models already present in the
shared audio.cpp models folder can also be reused.

Select a device for the current build under **Separation model**. **Auto** uses
the active build and may retry on CPU if GPU memory runs out. An explicit GPU
selection reports the error without retrying on CPU.

Open **Settings → Engines and diagnostics → audio.cpp · Audio**, choose **CUDA** for NVIDIA,
**Vulkan** for a compatible GPU, or **CPU**, then press **Apply selection**.
If a compatible build is missing, press **Install / update audio.cpp**.
Startup checks local files only. GitHub releases are fetched on request.

Open **audio.cpp versions** to install a specific release, switch back to the
previous build, or preview cleanup. Builds pinned in the shared registry are
kept, including rollback versions.

Choose a local version of audio.cpp (0.9.9 or later) under **Installed builds**.
The script checks compatibility before switching. If a model fails SHA-256
verification, click **Redownload** beside that model in Settings.

[Official GGUF packages](https://huggingface.co/audio-cpp/audio.cpp-gguf#files) ·
[Model licenses](https://github.com/0xShug0/audio.cpp/blob/main/docs/model_licenses.md)

## Diagnostics

Errors are written to `logs/errors.log` in the Ai ReaStems data folder. The
**Save error report** button under **Engines and diagnostics**, or under an error message,
creates a ZIP in the `reports` subfolder. The report contains the version,
the error and available job logs. Audio, models and job configurations are
excluded.

## License

Ai ReaStems code is distributed under the Apache License 2.0. The engine,
fonts and models have their own terms. [Project license](LICENSE) ·
[Notices](NOTICE.txt) · [Component licenses](ReaStems/INSTALL_LICENSES_RU.txt)
