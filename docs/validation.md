# Validation

Three kinds of evidence, kept separate:

| Kind | What it shows | Status |
|---|---|---|
| **Automated tests** (`tests/`, `run_validation`) | the code does what it claims on inputs with known answers, and reproduces independent references for the example movie | 30 tests, all passing |
| **Synthetic benchmark** (`benchmark` stage) | how well each detector recovers Gaussian spots of known position and brightness in this movie's real noise | done for the example movie; **simulated** |
| **Human review on real data** (`review_puncta`, validation split) | whether detections are biological puncta | **not done yet: no labels** |

Measured numbers below are for the example movie only.

## 1. Automated tests
Run: `sh scripts/run_matlab.sh "run_validation"`. Results go to `outputs/test_results.csv`.
- `tests/test_puncta_detection.m` (15 tests):
  - noise-model gain recovered within 10% on simulated Poisson data
  - variance stabilization gives SD 1 ± 0.06
  - Gaussian fit exact on a noise-free spot
  - every detector finds all 6 clear spots with no false ones
  - sub-pixel localization < 0.35 px at SNR 15
  - no detections in pure noise
  - detection is deterministic
  - injection is reproducible with a seed
  - matching, elbow, onset rule and temporal linking on hand-made cases
  - empty trench gives no cell
  - *(example movie)* crops equal raw pixels, and coordinates convert exactly
  - review tool records key presses
- `tests/test_movie_import.m` (7, example movie): checksum, dimensions, pixel size and frame interval equal an independent Python reader's record; sub-region reads equal crops of full reads; raw values unchanged.
- `tests/test_registration.m` (3): known sub-pixel shifts recovered within 0.2 px by all three methods; coordinate round trip; drift-following crops.
- `tests/test_trench_detection.m` (5, example movie):
  - the 16 reporter-positive trenches equal the earlier Python pipeline's, one-to-one
  - regular pitch
  - empty trenches kept
  - consistent mouth row
  - all 53 DeLTA chambers (`sample_mat_10` export) within 10 px of a trench

Tests that need the example movie, its results or reference data are **skipped**, not failed, when those are missing.

**Reproducibility:** fixed seeds for all randomness (synthetic data, review sampling). A rerun from a clean copy of the repository reproduced the previous project's results exactly: same 5,889 detections at the same positions, same tuned parameters, same onset frames.

## 2. Registration evaluation (`reports/validation_registration/`)
Run by `run_validation`. On known shifts the default `profile` method has 0.01–0.02 px RMS error (max 0.05), vs 0.06–0.11 px RMS (max 0.14) for phase correlation and normalized cross-correlation. The independent per-frame check agrees within 0.65 px on every frame of the example movie.

## 3. Synthetic benchmark (example movie, held-out test split)
Real backgrounds, 12 spots per image, SNR 1–12, σ 80–250 nm, pairs, edge spots, illumination gradient (`reports/03_benchmark/report.md`):

| detector | precision | recall | F1 | recall, SNR > 6 | detections in 40 untouched spot-free test frames |
|---|---|---|---|---|---|
| matched (default) | 0.93 | 0.39 | 0.55 | 0.93 | 0 |
| log | 0.97 | 0.36 | 0.53 | 0.92 | 0 |
| log_multiscale | 0.86 | 0.39 | 0.54 | 0.87 | 0 |
| dog | 0.99 | 0.19 | 0.32 | 0.45 | 2 |
| ncc | 1.00 | 0.13 | 0.23 | 0.40 | 0 |
| localbg | 1.00 | 0.08 | 0.15 | 0.27 | 0 |

- Recall is low overall because ~44% of injected spots have SNR < 3, where no detector finds them (recall ≤ 0.03). That is the price of the false-detection cap.
- Close pairs: recall 0.29–0.31 for the three best detectors.
- Localization error ≈ 0.7 px.
- **Limitations of this evidence:**
  - Spots are Gaussian by construction; real puncta may be irregular.
  - The "spot-free" frames are assumed, not verified.
  - Calibration and test come from the same movie.

## 4. Real-data consistency (example movie; not accuracy)
Primary detector, in-cell spots (`reports/04_puncta/report.md`):
- 89% are also found by ≥ 2 other detectors.
- 86% reappear within 0.5 µm in an adjacent frame.
- 74% have a good Gaussian fit, with median fitted σ 176 nm (consistent with the 174 nm from characterization).
- Onset is found in the three trenches the earlier Python pipeline called lysis, 1–3 frames earlier than it, plus one new candidate.

These show internal consistency and agreement with another algorithm, **not correctness**.

## 5. What would validate the method on real data
1. Reviewers label the **validation split** of `review/queue.csv`. Precision and recall per detector are then computed against those labels. Those labels must not be used to change parameters; the tuning split is for that.
2. A no-phage control movie replaces the assumed spot-free frames.
3. More movies, to test behaviour across recordings.
4. An agreed biological definition of onset, then comparison of onset frames with human calls.

A script to score the labels is not written yet (no labels exist).
