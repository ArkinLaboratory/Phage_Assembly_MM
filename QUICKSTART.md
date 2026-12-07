# Quick start

This guide takes you from nothing to annotated videos and result tables. No knowledge of the code is needed. Commands in grey boxes are typed in a **terminal** (macOS: the *Terminal* app) unless they say *MATLAB*.

## 1. Get the code
```sh
git clone https://github.com/<OWNER>/Phage_Assembly_MM.git      # <OWNER>: to be decided
cd Phage_Assembly_MM
```
Without git: download the ZIP from the GitHub page, unzip it, and `cd` into the folder.

## 2. Install the dependencies
1. **MATLAB** (tested: R2026b) with these toolboxes: Image Processing, Signal Processing, Statistics and Machine Learning, Computer Vision. In MATLAB, `ver` lists what you have.
2. **Bio-Formats**, the microscopy file reader (about 50 MB, checksum-verified):
   ```sh
   sh scripts/fetch_bioformats.sh
   ```
3. **Java, only on Macs with Apple silicon** (M1/M2/M3…), where MATLAB comes without Java (about 190 MB):
   ```sh
   sh scripts/fetch_java.sh
   ```
   Skip this on Intel Macs, Windows and Linux.

Both downloads go into `third_party/`, which is not part of git. Details: [docs/installation.md](docs/installation.md).

## 3. Open the project in MATLAB (desktop)
In MATLAB, go to the `Phage_Assembly_MM` folder and run:
```matlab
run("setup_project.m")
```
This puts the code on the MATLAB path for this session. It has to be run again after restarting MATLAB.

**Apple silicon only, once:** point the MATLAB desktop at the downloaded Java, then restart MATLAB:
```matlab
jenv(fullfile(pwd, "third_party/java/amazon-corretto-11.jdk/Contents/Home"))
```
The terminal launcher `scripts/run_matlab.sh` does this for you automatically.

## 4. Put your microscopy data in place
Copy the movie into `data/raw/`, for example `data/raw/my_experiment.czi`. Files in `data/` are never added to git and are never modified by the pipeline.

## 5. Configure channels and paths
Make your own copy of the settings:
```sh
cp config/default_config.json config/my_experiment.json
```
Edit `config/my_experiment.json` in any text editor:
- `paths.input_movie`: `"data/raw/my_experiment.czi"`
- `channels.structure`: the name of the phase-contrast (or brightfield) channel **exactly as stored in the file**
- `channels.reporter`: the name of the fluorescent reporter channel

You can find the channel names in the inspection report (step 7) under "Channels", or in MATLAB with `m = open_movie("data/raw/my_experiment.czi"); m.channelNames`.

Pixel size, frame times, objective NA and emission wavelength are read from the file; you do not enter them. Every setting is explained in [docs/parameter_guide.md](docs/parameter_guide.md).

## 6. Run the demonstration
The default config points at the example movie `data/raw/Classification_test.czi`. That movie is unpublished data and is **not** distributed with the code; ask the maintainers for access. With the file in place:
```sh
sh scripts/run_matlab.sh "run_pipeline('config/default_config.json')"
```
It takes about 7 minutes (6.5 min measured). Progress is printed per stage. Then check the installation:
```sh
sh scripts/run_matlab.sh "run_validation"
```
Expected: `30 passed, 0 failed, 0 skipped`. Without the example movie, the tests that need it are reported as *skipped*, not failed.

## 7. Run on new data
```sh
sh scripts/run_matlab.sh "run_pipeline('config/my_experiment.json')"
```
In the MATLAB desktop: `run_pipeline("config/my_experiment.json")`.

To run only some stages, for example after changing detection settings:
```matlab
run_pipeline("config/my_experiment.json", Stages=["detect" "videos" "review_queue"])
```
Stages in order: `inspect`, `register`, `characterize`, `benchmark`, `detect`, `videos`, `review_queue`. A stage needs the ones before it. Results that have not changed are reused automatically.

**Check after the `register` stage:** open `outputs/<movie>/reports/01_registration_trenches/trench_overlay_reporter_max_zoom.png`. Every trench should have a box. If some are wrong, copy `tables/trenches.csv` to `tables/trenches_manual.csv`, fix or delete rows, and rerun.

## 8. Find the results
Everything goes to `outputs/<movie name>/`:
- `reports/*/report.md`: one readable report per stage. Start with `04_puncta/report.md`.
- `videos/focus_trenches.mp4` and `videos/overview_all_reporter_trenches.mp4`
- `tables/*.csv`: open in Excel, R or Python. Columns are explained in [docs/data_dictionary.md](docs/data_dictionary.md).
- `run_records/`: the exact settings of every run.

## 9. Read the annotated videos
- **Left panel:** raw reporter image (same contrast in every frame, so brightness changes are real). **Right panel:** the same image with detections.
- **Green circle:** spot inside the cell, also found at the same place in the previous or next frame (more trustworthy).
- **Orange circle:** spot inside the cell, this frame only (less certain).
- **Grey circle:** spot outside the cell region (e.g. debris), not counted.
- **Header:** in-cell spot count; "onset (provisional): frame N" once the onset frame is reached; "CELL SIGNAL LOST" when the cell signal drops by more than half (lysis, the cell being washed out, or a detection problem; **not** a lysis call).

All circles come from the algorithm. To check them, use the review tool:
```matlab
run("setup_project.m"); review_puncta("your_name")
```
Keys: `a` accept, `r` reject, `u` unsure, `m` then click = add a missed punctum, `n` next case, `p` previous, `h` help, `q` quit. Every key press is saved at once.

## 10. Adjust detection parameters
The usual knobs, all in your config file:
- **Too many weak or false spots:** lower `puncta.parameter_grid.max_false_per_100um2_cell` (e.g. from 0.5 to 0.2) and rerun from `benchmark`, or set a threshold yourself with `puncta.overrides` (below).
- **Missing obvious spots:** allow more false detections (e.g. 1.0) and rerun from `benchmark`.
- **Fix the settings yourself:**
  ```json
  "overrides": {"matched": {"sigma_um": 0.17, "min_separation_um": 0.15, "threshold": 5}}
  ```
  then rerun from `detect`.
- **Onset definition:** `puncta.onset.min_spots`, `puncta.onset.min_consecutive_frames`; rerun from `detect`.

What each parameter does: [docs/parameter_guide.md](docs/parameter_guide.md).

## 11. Troubleshooting
| Message | Fix |
|---|---|
| `Bio-Formats not found` | `sh scripts/fetch_bioformats.sh` |
| `no runtime environment for Java` / Bio-Formats Java errors (Apple silicon) | `sh scripts/fetch_java.sh`; in the desktop also run `jenv(...)` (step 3) |
| `MATLAB not found` from `run_matlab.sh` | `MATLAB=/path/to/matlab/bin/matlab sh scripts/run_matlab.sh "..."` |
| `Input movie not found` | check `paths.input_movie` (relative to the repository folder) |
| `Reporter channel '...' not in the movie` | copy the channel name exactly from the error message into `channels.reporter` |
| `No trench result ... Run the 'register' stage first` | run the earlier stages: `run_pipeline(cfg)` without `Stages=` |

More: [docs/troubleshooting.md](docs/troubleshooting.md).
