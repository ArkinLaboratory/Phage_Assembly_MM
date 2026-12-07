# Data dictionary

All tables are CSV files in `outputs/<movie>/tables/`, one row per record, with a header row.

## Conventions
- **Frames** are 1-based movie frame numbers. The earlier Python pipeline used 0-based frames; its columns here (`python_v0_*`) are already converted to 1-based.
- **Time** `time_min`: minutes since the first acquired reporter plane of the movie, **not** since phage addition (the file does not record when phage was added).
- **Pixel coordinates** are 1-based MATLAB indices: `x` = column (left → right), `y` = row (top → bottom); the trench mouth is above the closed end.
  - **raw** (`x_raw`, `y_raw`): position in that frame's image as stored in the file.
  - **registered** (`x_registered`, `y_registered`): drift-corrected, in the coordinates of the reference frame (`registration.reference_frame`, frame 1). A feature that does not move keeps the same registered coordinates in every frame. `registered = raw − drift(frame)` (see `drift.csv`).
  - **crop** (`row`, `col`): pixel inside the trench crop used for detection; crops follow the drift by whole pixels, without interpolation.
- **Lengths** with `_um` are micrometres; others are pixels (px). Pixel size comes from the file (example movie: 0.0548 µm/px).
- **Intensities** are raw camera counts of the reporter channel, never rescaled.
- **Missing values:** `NaN` for numbers, empty for text. E.g. no onset, failed fit, no reference data.
- **Uncertain detections are kept**, never deleted, and marked by columns: `fit_ok`, `persistent`, `n_other_methods_agree`, `in_cell`, `score`, and the frame flags.

## spots.csv: one row per detected spot, per detector
| Column | Unit | Meaning |
|---|---|---|
| `trench_id` | – | Trench ID (persistent, left to right; see `trenches.csv`) |
| `frame` | frame | Movie frame |
| `time_min` | min | Time of the frame |
| `row`, `col` | px (crop) | Peak pixel of the detector response |
| `response` | detector units | Filter response at the peak (matched filter: estimated amplitude in stabilized units) |
| `score` | noise SD | Response in robust noise units; detection requires `score ≥ threshold` |
| `method` | – | Detector: `matched`, `ncc`, `log`, `log_multiscale`, `dog`, `localbg` |
| `peak_intensity` | counts | Mean of the 3×3 raw pixels at the peak |
| `local_background` | counts | Median of an annulus 3–4.5 σ around the spot |
| `integrated_intensity` | counts | Sum of (raw − local_background) within 2.5 σ |
| `snr` | – | (peak_intensity − local_background) / expected noise SD at the background |
| `fit_row`, `fit_col` | px (crop) | Sub-pixel centre from the 2-D Gaussian fit |
| `fit_amplitude` | counts | Fitted peak height above the fitted offset |
| `fit_sigma` | px | Fitted spot width (SD) |
| `fit_offset` | counts | Fitted local background |
| `fit_integrated` | counts | 2π · amplitude · sigma², total counts of the fitted spot |
| `fit_residual` | – | RMS fit residual / expected noise SD (≈ 1 = good fit) |
| `fit_ok` | 0/1 | Fit converged with plausible width and centre |
| `x_raw`, `y_raw` | px (raw) | Spot centre in the raw frame (fit centre if `fit_ok`, else peak) |
| `x_registered`, `y_registered` | px (registered) | Drift-corrected centre |
| `from_closed_end_um` | µm | Distance from the trench's closed end (mother-cell end) along the trench |
| `in_cell` | 0/1 | Inside the reporter-bright cell region (not a specific cell) |
| `quality_score` | noise SD | Same as `score`: the detection-strength measure used for ranking |
| `n_other_methods_agree` | 0–5 | Primary detector only: how many other detectors found a spot within `match_distance_um` (other detectors: 0) |
| `persistent` | 0/1 | Primary detector only: a spot within `temporal_link_um` in the previous or next frame |
| `dist_prev_frame_um`, `dist_next_frame_um` | µm | Primary detector only: distance to the nearest spot in the previous/next frame (`Inf` = none; `NaN` for other detectors) |

**Not present (not implemented):** cell ID, parent cell ID, punctum track ID, movie ID column (the movie is the folder name).

## trench_frames.csv: one row per reporter trench and frame
| Column | Unit | Meaning |
|---|---|---|
| `trench_id`, `frame`, `time_min` | | as above |
| `cell_area_um2` | µm² | Area of the reporter-bright cell region (0 = no cell) |
| `cell_median_reporter` | counts | Median raw reporter inside the cell region (`NaN` = no cell) |
| `n_matched` … `n_localbg` | count | In-cell spots found by each detector |
| `n_spots` | count | In-cell spots of the primary detector (`puncta.method`) |
| `flag_intermittent` | 0/1 | Spots in this frame but in neither neighbouring frame |
| `flag_cell_signal_lost` | 0/1 | Cell area fell below half of the previous frame's: lysis, wash-out or detection problem. **Not a lysis call** |

## trench_onset.csv: one row per reporter trench
| Column | Unit | Meaning |
|---|---|---|
| `trench_id` | | |
| `onset_frame_<method>` | frame | Provisional onset by each detector (`NaN` = never) |
| `onset_frame` | frame | Provisional onset by the primary detector |
| `max_spots` | count | Most in-cell spots in one frame (primary detector) |
| `first_cell_signal_lost_frame` | frame | First frame with `flag_cell_signal_lost` |
| `intermittent_frames` | count | Frames with `flag_intermittent` |
| `python_v0_first_punctum_frame` | frame | Reference only: earliest first punctum of the earlier Python pipeline in this trench (`NaN` = none or no reference) |
| `python_v0_outcomes` | text | Reference only: that pipeline's cell outcomes in the trench (e.g. `lysis/remnant`) |

## trenches.csv: one row per trench (registered coordinates)
| Column | Unit | Meaning |
|---|---|---|
| `trench_id` | | Persistent ID, 1 = leftmost |
| `x_center` | px | Centre of the trench lumen |
| `x_left_boundary`, `x_right_boundary` | px | Trench box, halfway to the neighbouring trenches |
| `lumen_half_width` | px | Half width at half maximum of the bright lumen line |
| `y_mouth`, `y_closed_end` | px | Trench opening and closed end |
| `length_um`, `pitch_um` | µm | Trench length; centre-to-centre spacing |
| `near_edge` | 0/1 | Within `edge_margin_um` of the image edge in some frame |
| `has_reporter_signal` | 0/1 | Reporter-positive (searched for puncta) |
| `max_reporter_signal` | counts | Highest mean reporter signal above band background |
| `source` | text | `auto` or `manual` (from `trenches_manual.csv`) |

## drift.csv: one row per frame
`frame`; `dx`, `dy` (px): drift of the frame relative to the reference frame; `check_dx`, `check_dy` (px): independent estimate (normalized cross-correlation); `disagreement_px`: distance between the two.

## channel_offset.csv
`trench_id`; `offset_px`: horizontal offset of the reporter signal centre relative to the structure-channel lumen centre.

## review/queue.csv and review/labels_<reviewer>.csv
- `queue.csv`: `case_id`, `split` (`tuning` / `validation`), `category`, `trench_id`, `frame`, `center_row` (crop), `half_height` (px).
- `labels_<reviewer>.csv`: one row per decision.
  - `reviewer`, `time`, `case_id`, `split`, `trench_id`, `frame`
  - `item`: `detection`, `missing` or `case`
  - `detection`: index within the case
  - `row`, `col` (crop)
  - `x_registered`, `y_registered`
  - `label`: `accept`, `reject`, `unsure`, `missing`, `finished`

## Example (spots.csv, primary detector, selected columns)
Three real rows from the example movie (trench 9, frame 21; the strongest in-cell spots):

| trench_id | frame | time_min | method | x_registered | y_registered | peak_intensity | local_background | snr | fit_sigma | fit_ok | in_cell | n_other_methods_agree | persistent |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 9 | 21 | 60.0 | matched | 617.5 | 2750.4 | 2485 | 1310 | 6.5 | 4.2 | 1 | 1 | 5 | 1 |
| 9 | 21 | 60.0 | matched | 610.3 | 2233.2 | 2817 | 1577 | 6.3 | 4.2 | 1 | 1 | 5 | 1 |
| 9 | 21 | 60.0 | matched | 615.5 | 2290.4 | 2013 | 1000 | 6.5 | 2.7 | 1 | 1 | 5 | 1 |

More rows: `examples/results/example_01_puncta_measurements.csv`.
