# examples/

Representative outputs of one full pipeline run on the example movie (`Classification_test.czi`; Zeiss, 63×/1.4 oil, 0.0548 µm/px, 41 frames every 180 s, phase contrast + fluorescent reporter channel "TaYFP"), with the default config. Regenerate them with:
```matlab
export_examples(load_config("config/default_config.json"))
```

> **Sharing status: NOT yet approved.** These files are derived from unpublished microscopy data. They are git-ignored (`.gitignore`, "example media") and stay local until the data owners confirm they may be shared. When approved, remove those lines from `.gitignore` and commit `examples/` separately.

**All annotations are algorithm-generated. None are human-verified.**

| File | What it shows | Stage | Overlay meaning | Known errors visible |
|---|---|---|---|---|
| `annotated_videos/example_01_puncta_detection_focus.mp4` | Trenches 3, 9, 53, 23, enlarged; puncta appearing, multiplying, then loss of the cell signal (3, 9, 53); a normal dividing cell (23) | videos | left raw reporter, right detections; green = in-cell spot also in an adjacent frame, orange = this frame only, grey = outside the cell region; header = in-cell count, provisional onset, "CELL SIGNAL LOST" | post-lysis debris counted in trench 53; large blobs missed |
| `annotated_videos/example_01_puncta_detection_all_trenches.mp4` | All 16 reporter trenches side by side | videos | green / orange as above | as above |
| `figures/example_01_puncta_detection_preview.gif` | Every 2nd frame of the focus video, reduced (README preview) | videos | as above | as above |
| `figures/example_01_detection_overlay.png` | Trench 9, frame 21: raw, matched-filter response, detections (many puncta in one cell) | detect | green = also in an adjacent frame, orange = this frame only | — |
| `figures/example_01_puncta_counts_over_time.png` | In-cell puncta per frame for each reporter trench | detect | black = matched filter, blue = log_multiscale, orange = median cell reporter, red = provisional onset, pink dashed = earlier Python pipeline | onset rule provisional |
| `figures/example_01_detector_comparison.png` | Detections per detector, agreement with the primary detector, onset by detector | detect | — | — |
| `figures/example_01_known_issue_debris.png` | Frame 26: debris in lysed trench 53 counted as in-cell; large blob in trench 9 missed | videos | as focus video | **failure case** |
| `figures/example_01_trench_detection.png` | Reporter maximum projection with trench boxes and persistent IDs | register | yellow = reporter signal, blue = empty, red = near the image edge | — |
| `figures/example_01_data_characterization.png` | Noise model, stabilization check, background, cell reporter over time, puncta width | characterize | — | — |
| `figures/example_01_synthetic_benchmark.png` | Threshold sensitivity, precision–recall, recall vs SNR on held-out synthetic data | benchmark | **simulated** | — |
| `figures/example_01_review_tool.png` | The review window (case 1) | review_queue | yellow = current detection, red = not yet reviewed, cyan = cell outline | — |
| `results/example_01_trench_onset.csv` | Provisional onset per trench, all detectors | detect | — | predictions, unvalidated |
| `results/example_01_trench_time_series.csv` | Per-frame counts for the trench with the most puncta | detect | — | — |
| `results/example_01_puncta_measurements.csv` | Every primary-detector spot of that trench | detect | — | — |

Parameters: `config/default_config.json` with the tuned detector settings from the benchmark stage (matched filter σ = 87 nm, threshold 4.0 noise SD, minimum separation 250 nm).

There are no cell-segmentation or cell-tracking examples: those stages are not implemented.
