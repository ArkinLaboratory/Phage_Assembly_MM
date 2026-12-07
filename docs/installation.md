# Installation

## Tested environment
| Component | Version tested | How to get it |
|---|---|---|
| Operating system | macOS 14.1 (Darwin 23.1), Apple silicon (arm64) | Linux and Windows are **untested** |
| MATLAB | R2026b Update 3 (26.2) | MathWorks / institutional license |
| Image Processing Toolbox | 26.2 | MATLAB Add-On Explorer |
| Signal Processing Toolbox | 26.2 | (`findpeaks`: trench finding) |
| Statistics and Machine Learning Toolbox | 26.2 | (`nlinfit`, `robustfit`, `poissrnd`, `prctile`) |
| Computer Vision Toolbox | 26.2 | (`insertShape`, `insertText`: overlays and videos) |
| Bio-Formats for MATLAB (bfmatlab) | 8.5.0 | `sh scripts/fetch_bioformats.sh` (SHA-256 checked) |
| Java (Apple-silicon MATLAB only) | Amazon Corretto 11.0.33 | `sh scripts/fetch_java.sh` (SHA-256 checked against Amazon's published value) |
| `curl`, `shasum`, `unzip`, `tar` | system | macOS built-in; needed only by the two fetch scripts |

The toolbox list comes from `matlab.codetools.requiredFilesAndProducts` on all code in `src/` and `scripts/`. The Deep Learning Toolbox is **not** needed. Python and DeLTA are **not** needed.

Check your MATLAB: `ver` lists installed toolboxes.

## Steps
```sh
git clone https://github.com/ArkinLaboratory/Phage_Assembly_MM.git
cd Phage_Assembly_MM
sh scripts/fetch_bioformats.sh     # -> third_party/bfmatlab
sh scripts/fetch_java.sh           # Apple silicon only -> third_party/java
```
Then either:
- **Terminal:** `sh scripts/run_matlab.sh "<MATLAB command>"`. It finds the newest `/Applications/MATLAB_R20*.app` (or `matlab` on your PATH, or `$MATLAB`), uses `third_party/java` when present, runs `setup_project.m`, then your command. Example: `sh scripts/run_matlab.sh "run_validation"`.
- **MATLAB desktop:** `cd` to the repository, `run("setup_project.m")`. On Apple silicon, once: `jenv(fullfile(pwd, "third_party/java/amazon-corretto-11.jdk/Contents/Home"))` and restart MATLAB.

## Why Java on Apple silicon
Bio-Formats is a Java library. MATLAB for Apple silicon ships without a Java runtime, and `bfGetReader` then fails with "no runtime environment for Java". `run_matlab.sh` sets `MATLAB_JAVA` to the downloaded Corretto 11. The desktop needs `jenv` once.

## Licences of downloaded components (not redistributed here)
- Bio-Formats: GPL-2.0 (Open Microscopy Environment).
- Amazon Corretto: GPL-2.0 with Classpath Exception.

Both are downloaded by the user into `third_party/`, which is git-ignored.

## Disk and time
- Downloads: ~50 MB (Bio-Formats) + ~190 MB (Corretto).
- Example movie: 1.9 GB. Outputs for it: ~140 MB, most of it the `cache/` folder.
- A full run of the example movie: about 7 minutes (6.5 min measured) on an M3 Pro MacBook Pro. `run_validation`: about 2 minutes.
