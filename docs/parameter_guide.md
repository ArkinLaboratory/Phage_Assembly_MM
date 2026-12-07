# Parameter guide

All settings live in one JSON file, `config/default_config.json` by default. Make a copy per experiment and pass it to `run_pipeline`. Keys starting with `_` are notes and are ignored. Every run saves a copy of the config it used in `outputs/<movie>/run_records/`.

**Not in the config, on purpose:** pixel size, frame times, channel names, bit depth, objective NA and emission wavelength. They are read from the movie file, and missing values are reported, never guessed. Lengths in the config are in **µm** and are converted with the file's pixel size.

"Rerun from" = the first stage that must be rerun after changing the parameter: `run_pipeline(cfg, Stages=[...that stage and all later ones...])`.

## paths
| Parameter | Default | Meaning | Rerun from |
|---|---|---|---|
| `input_movie` | `data/raw/Classification_test.czi` | Movie to analyse; relative to the repository folder, or absolute | all |
| `output_folder` | `outputs` | Results go to `<output_folder>/<movie name>/` | all |
| `reference.python_v0_folder` | `data/reference/python_v0/<movie>` | **Optional** earlier Python-pipeline results for the same movie (`run_info.json`, `cells_events.csv`), used only for comparison columns and checks. `<movie>` = file name without extension. Missing = comparisons skipped | register, detect |
| `reference.delta_export_pattern` | `data/reference/delta_exports/*/Trench000001.mat` | **Optional** DeLTA per-trench exports of the same movie (file pattern), used only to check trench positions | register |

## channels
| Parameter | Default | Meaning |
|---|---|---|
| `structure` | `Phase` | Channel used for drift and trench finding (fixed device features). Exact name as stored in the file |
| `reporter` | `TaYFP` | Fluorescent reporter channel in which puncta are detected |

A wrong name stops the run with the list of available channel names.

## registration (stage drift)
| Parameter | Unit | Default | Meaning / effect | Rerun from |
|---|---|---|---|---|
| `method` | – | `profile` | `profile` (1-D cross-correlation of trench-wall and trench-end profiles; most accurate on known shifts), `phasecorr`, or `normxcorr` | register |
| `reference_frame` | frame | 1 | Frame whose coordinates are the common ("registered") coordinates | register |
| `max_shift_um` | µm | 3.0 | Largest drift searched between a frame and the reference. Too small: drift is under-estimated; too large: slower, more risk of a wrong match | register |
| `end_window_um` | µm | 3.0 | Rows kept around the trench mouth and closed end for the vertical drift estimate | register |

## trenches
| Parameter | Unit | Default | Meaning / effect |
|---|---|---|---|
| `band_threshold` | fraction | 0.5 | The trench band is the rows whose column-to-column contrast exceeds this fraction of the maximum. Lower: a taller band |
| `min_pitch_um` | µm | 2.5 | Minimum spacing between trench centres. Must be below the real pitch (4.1 µm in the example movie) |
| `lumen_prominence_sd` | SD | 0.5 | How prominent a bright lumen line must be, in SDs of the column profile. Higher: fewer, surer trenches |
| `edge_margin_um` | µm | 1.0 | Trenches this close to the image edge (in any frame) are flagged `near_edge`, never dropped |

Rerun from `register`. Wrong trenches can also be fixed by hand with `tables/trenches_manual.csv` (see QUICKSTART §7).

## reporter_signal
| Parameter | Unit | Default | Meaning |
|---|---|---|---|
| `min_signal_above_background` | counts | 60 | A trench is reporter-positive (`has_reporter_signal`) if, in any frame, its mean reporter signal exceeds the band background by this much. Only reporter-positive trenches are searched for puncta |

## puncta (detection)
| Parameter | Unit | Default | Meaning / effect | Rerun from |
|---|---|---|---|---|
| `method` | – | `matched` | Primary detector feeding counts, onset, videos and review: `matched`, `ncc`, `log`, `log_multiscale`, `dog`, `localbg` (see [deterministic_model.md](deterministic_model.md) §4). All six always run for comparison | detect |
| `mask_half_width_um` | µm | 0.9 | Spots are searched within this distance of the trench centre line | characterize |
| `cell_min_above_wall_counts` | counts | 150 | "In cell" requires the smoothed reporter to be this far above the PDMS wall. Higher: dim cells are excluded; lower: empty trenches and debris may count as cells | detect |
| `emission_wavelength_nm_if_missing` | nm | null | Used only if the file lacks the emission wavelength (null = stop with an error) | characterize |
| `variance_stabilize` | – | true | Generalized Anscombe transform before filtering. Off: thresholds mean different things in dim and bright regions | benchmark |
| `background_sigma_um` | µm | 0.4 | Background scale removed by `dog` and `localbg` | benchmark |
| `fit_window_sigmas` | σ | 3 | Gaussian-fit window radius, in spot σ | detect |
| `fit_sigma_range` | × σ | [0.5, 4.0] | A fit is `fit_ok` only if its width is within this range of the detector σ | detect |
| `temporal_link_um` | µm | 0.5 | A spot is `persistent` if another spot lies this close in the previous or next frame | detect |
| `overrides` | – | `{}` | Fixed settings per method, e.g. `{"matched": {"sigma_um": 0.17, "min_separation_um": 0.15, "threshold": 6}}`. Win over the benchmark's choice | detect |

### puncta.parameter_grid (searched by the benchmark stage)
| Parameter | Unit | Default | Meaning / effect |
|---|---|---|---|
| `sigma_factors` | × measured σ | [0.5, 0.75, 1, 1.25] | Detector widths tried, as multiples of the measured puncta width |
| `min_separation_um` | µm | [0.1, 0.15, 0.25] | Minimum distances between two spots tried |
| `thresholds` | noise SD | [2, 15, 0.25] | `[first, last, step]` of thresholds tried |
| `max_false_per_100um2_cell` | detections / 100 µm² cell | 0.5 | Cap on detections in the assumed spot-free calibration frames. **The main precision/recall knob**: lower = fewer false spots and more missed weak ones |

### puncta.synthetic (synthetic ground truth)
| Parameter | Unit | Default | Meaning |
|---|---|---|---|
| `seed` | – | 20261206 | Random seed (calibration = seed, test = seed+1, model backgrounds = seed+2) |
| `spot_free_frames` | frames | [1, 2, 3, 4, 5] | **Assumption:** frames with no puncta in the reporter trenches. Used as backgrounds and as the stand-in negative control. Check visually for each new movie |
| `spots_per_image` | – | 12 | Injected spots per image |
| `snr_range` | – | [1, 12] | Injected peak / local noise SD (log-uniform); also covers dimming by bleaching |
| `sigma_range_um` | µm | [0.08, 0.25] | Injected spot widths |
| `pair_fraction` | fraction | 0.25 | Fraction of spots injected as close pairs |
| `pair_distance_sigmas` | σ | [1.5, 4] | Distance between the spots of a pair |
| `edge_fraction` | fraction | 0.2 | Fraction placed within 3 px of the cell edge |
| `illumination_gradient` | fraction | 0.3 | Half of the images get a linear gradient of ± this/2 |
| `match_distance_um` | µm | 0.15 | Maximum distance for a detection to count as finding a true spot (also used for agreement between detectors) |

Rerun from `benchmark`.

### puncta.onset (PROVISIONAL)
| Parameter | Default | Meaning |
|---|---|---|
| `min_spots` | 1 | In-cell spots a frame needs |
| `min_consecutive_frames` | 2 | Consecutive such frames; onset = the first of them |

Rerun from `detect`. The biological definition of onset has not been agreed; these values are placeholders.

### puncta.review (review queue)
| Parameter | Unit | Default | Meaning |
|---|---|---|---|
| `seed` | – | 20261207 | Seed for picking tuning cases (validation uses seed+1000) |
| `cases_per_category` | – | 12 | Tuning cases per category (high/low confidence, weak, crowded, primary-only, possible miss, no detections) |
| `validation_cases` | – | 40 | Random validation windows (never for tuning) |
| `window_half_height_um` | µm | 3.5 | Half height of the window shown per case |
| `weak_snr` | – | 4 | SNR below which a spot is a "weak" case |

Rerun from `review_queue`. **Changing these after people have started reviewing changes the case list**; keep a copy of `review/` first.

## video
| Parameter | Default | Meaning |
|---|---|---|
| `focus_trenches` | [3, 9, 53, 23] | Trench IDs (from `tables/trenches.csv`) in `focus_trenches.mp4`. The default suits the example movie; use `[]` to pick the 4 trenches with the most puncta automatically |
| `focus_frame_rate` | 2 | Video frames per second, focus video |
| `overview_frame_rate` | 3 | Video frames per second, overview video |
| `focus_scale` | 2 | Enlargement of the focus video |

Rerun from `videos`.
