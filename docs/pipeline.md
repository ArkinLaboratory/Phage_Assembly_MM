# Pipeline

`run_pipeline(configPath)` (`scripts/run_pipeline.m`) runs the stages below in order. `run_pipeline(configPath, Stages=[...])` runs a subset; each stage needs the outputs of the earlier ones. Expensive intermediate results are cached in `outputs/<movie>/cache/` by `run_stage`. They are reused only if the movie checksum, the relevant settings **and the code** (fingerprint of every `.m` file in `src/`) are unchanged, and every compute/reuse is logged in `cache/history.csv`.

| # | Stage | Function | Main inputs | Main outputs |
|---|---|---|---|---|
| 0 | `inspect` | `src/pipeline/stage_inspect_data.m` | movie | `reports/00_inspection/` (metadata, per-frame image statistics, quality checks, raw images) |
| 1 | `register` | `src/pipeline/stage_register_and_find_trenches.m` | movie | `cache/registration.mat`, `cache/trenches.mat`, `tables/drift.csv`, `tables/trenches.csv`, `tables/channel_offset.csv`, `reports/01_registration_trenches/` |
| 2 | `characterize` | `src/pipeline/stage_characterize_data.m` | register | `cache/reporter_stacks.mat`, `cache/characterization.mat` (noise model, measured puncta size), `reports/02_characterization/` |
| 3 | `benchmark` | `src/pipeline/stage_benchmark_detectors.m` | characterize | `cache/tuned_parameters.json`, `reports/03_benchmark/` |
| 4 | `detect` | `src/pipeline/stage_detect_puncta.m` | benchmark | `tables/spots.csv`, `tables/trench_frames.csv`, `tables/trench_onset.csv`, `cache/run.mat`, `reports/04_puncta/` |
| 5 | `videos` | `src/pipeline/stage_make_videos.m` | detect | `videos/focus_trenches.mp4`, `videos/overview_all_reporter_trenches.mp4` |
| 6 | `review_queue` | `src/pipeline/stage_build_review_queue.m` | detect | `review/queue.csv`, `reports/review_tool.png` |
| – | review (manual) | `src/review/review_puncta.m` | review_queue | `review/labels_<reviewer>.csv` |

## What each stage does
**0 inspect.** Reads all metadata with Bio-Formats: sizes, channels, bit depth, pixel size, plane times, objective, SHA-256 of the file. Measures per-frame intensity statistics, saturation, focus (sharpness) and rough drift. Lists anything the file does not record. Nothing is guessed.

**1 register.** Estimates per-frame stage drift (translation) against the reference frame, from 1-D profiles of the trench walls (x) and trench ends (y), with an independent normalized-cross-correlation check per frame. The movie is never rewritten: crops are read on demand at drift-shifted positions (`read_registered`, `read_trench_stacks`). Trenches: bright lumen lines in the time-median structure image → persistent IDs, boxes, mouth and closed end, reporter-positive and near-edge flags. Manual corrections go in `tables/trenches_manual.csv`. Optional reference checks: an earlier Python run's reporter trenches, DeLTA chamber exports.

**2 characterize.** Raw reporter crops of reporter-positive trenches. Camera noise model (photon transfer) and a check that variance stabilization gives unit noise. Background along the field and over time, diffuse cell signal over time, saturation. Width and brightness of isolated candidate puncta vs the diffraction limit.

**3 benchmark.** Synthetic ground truth and parameter choice per detector (calibration split), then a single evaluation on held-out trenches and seeds. Also reports the elbow-threshold alternative and checks where detectors fire in the assumed spot-free frames. See [deterministic_model.md](deterministic_model.md) §8 and [validation.md](validation.md).

**4 detect.** All six detectors on every reporter trench and frame. Photometry and Gaussian fit on raw counts; raw and registered coordinates; in-cell flag; agreement between detectors; persistence over frames; provisional onset; flags for one-frame spots and sudden loss of cell signal. Optional comparison with an earlier Python pipeline.

**5 videos.** An overview video of all reporter trenches, and an enlarged raw-vs-detection video of selected trenches. All annotations are algorithm-generated.

**6 review_queue.** Picks review cases by uncertainty category plus a separate random validation set, and saves a screenshot of the review tool.

## Stages that do not exist (yet)
Cell segmentation, cell tracking and lineage, assignment of puncta to individual cells, per-cell trajectories and lysis/exit classification. The output columns these would fill (cell ID, parent ID, …) are therefore absent, not empty. DeLTA outputs can currently be used only as reference data, not as the cell layer.

## Running pieces by hand
Every stage is a function of the loaded config:
```matlab
config = load_config("config/my_experiment.json");
stage_detect_puncta(config);
generate_annotated_video(config, [3 9]);     % a video of chosen trenches
export_examples(config, "example_02");       % copy representative outputs to examples/
```
