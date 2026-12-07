# Phage_Assembly_MM

**Deterministic detection of fluorescent phage-assembly puncta in mother-machine time-lapse microscopy (MATLAB).**

> **Status: research prototype.** The pipeline runs end to end on the example movie and is covered by automated tests. Its puncta calls have **not yet been validated against human labels**, and cell segmentation/tracking are **not implemented** (puncta are counted per trench). See [Current status and limitations](#current-status-and-limitations).

<p align="center">
  <img src="examples/figures/example_01_puncta_detection_preview.gif" width="720" alt="Annotated detection video preview">
</p>

*Example 01, four trenches of the example movie (180 s per frame). In each pair of panels the left one is the raw reporter (YFP) image and the right one shows the detections. Green circle: punctum inside the cell that is also found at the same place in an adjacent frame. Orange: inside the cell, this frame only. Grey: outside the cell region, not counted. Header: in-cell punctum count, the provisional onset frame and "CELL SIGNAL LOST" when the cell signal drops by more than half. All annotations are made by the algorithm; none are human-verified.*

---

## Project overview

Phage_Assembly_MM is an image-analysis pipeline for studying **fluorescent puncta associated with phage assembly** in bacterial cells grown in a **mother machine** (cells in narrow trenches, imaged every few minutes for hours). A fluorescent reporter is diffuse in healthy cells and gathers into bright, roughly diffraction-limited spots (puncta) during infection, before the cell lyses.

The pipeline combines:
- **Classical, deterministic image processing**, with no trained model: drift correction, trench finding, a measured camera-noise model, and six spot detectors, with the Gaussian *matched filter* as the default. Parameters are chosen on **synthetic ground truth** injected into real frames.
- **Existing machine-learning tools, for comparison only.** DeLTA segmentation/tracking exports of the same movie are used as an independent check of trench positions. DeLTA itself is not run by this pipeline.

**What is observed vs. what is interpreted.** The pipeline *measures* the positions, intensities, sizes and timing of spot-like features. Whether a spot is a phage-assembly punctum, which frame counts as "assembly onset", and whether a disappearing cell lysed are **biological interpretations that still need experimental validation**. Onset uses a provisional, configurable rule. Lysis is never called automatically; sudden loss of the cell signal is flagged.

## Research objectives

| Measurement | Status |
|---|---|
| Puncta appearance (first frame with puncta, per trench) | **Implemented**, provisional onset rule |
| Puncta number and location (sub-pixel, drift-corrected) | **Implemented** |
| Puncta intensity (peak, integrated, local background, SNR, Gaussian fit) | **Implemented** |
| Diffuse reporter intensity over time (per trench) | **Implemented** (per trench, not per cell) |
| Temporal consistency of puncta (seen again in adjacent frames) | **Implemented** (flag only; puncta are not given track IDs) |
| Cell-specific trajectories, cell IDs, parent IDs, division | **Not implemented** (needs cell segmentation + tracking) |
| Assignment of puncta to individual cells | **Not implemented** (puncta are assigned to a trench and flagged in-cell) |
| Lysis / exit classification | **Not implemented**: signal loss is flagged, not classified |
| Human review to validate and tune | **Implemented** (review tool); no labels collected yet |

## Example results

All from the example movie (`Classification_test.czi`: 41 frames, 2 channels, 55 trenches, 16 with reporter signal). Files: [examples/](examples/README.md).

| | |
|---|---|
| ![trench detection](examples/figures/example_01_trench_detection.png) | **Trench detection.** Reporter maximum projection with every trench box and its persistent ID. Yellow = reporter signal, blue = empty, red = near the image edge. |
| ![overlay](examples/figures/example_01_detection_overlay.png) | **Detection overlay** (trench 9, frame 21). Raw reporter, matched-filter response, detections. Green = also found in an adjacent frame, orange = this frame only. |
| ![counts](examples/figures/example_01_puncta_counts_over_time.png) | **Puncta over time**, one panel per reporter trench. Black = in-cell puncta (matched filter), blue = comparison detector, orange = median cell reporter, red line = provisional onset, pink dashed = an earlier Python pipeline's first punctum. |
| ![known issue](examples/figures/example_01_known_issue_debris.png) | **Known failure, frame 26.** Trench 53 lysed at frame 12, yet bright debris is still counted as "in cell" (green circles). The large blob at the bottom of trench 9 is not detected. |

There are **no segmentation or cell-tracking examples**, because those stages do not exist yet.

Example quantitative output (`tables/trench_onset.csv`, selected columns, example movie):

| trench_id | onset_frame | max_spots | first_cell_signal_lost_frame | python_v0_first_punctum_frame |
|---|---|---|---|---|
| 3 | 17 | 18 | 24 | 18 |
| 9 | 14 | 25 | 23 | 17 |
| 53 | 5 | 22 | 12 | 6 |
| 23 | 34 | 3 | 28 | NaN |

Onset frames are algorithm predictions under the provisional rule. They have not been checked by a person.

## Pipeline architecture

```mermaid
flowchart TD
    A[Microscopy movie .czi<br/>Bio-Formats reader] --> B[inspect<br/>metadata + image-quality report]
    A --> C[register<br/>stage-drift estimate, translation only]
    C --> D[trench detection<br/>persistent trench IDs]
    D --> E[characterize<br/>camera noise model, background,<br/>measured puncta size]
    E --> F[benchmark<br/>synthetic puncta in real frames<br/>parameter choice per detector]
    F --> G[detect<br/>6 deterministic detectors<br/>Gaussian fit, photometry]
    G --> H[temporal analysis<br/>persistence, provisional onset,<br/>signal-loss flags]
    H --> I[videos + reports + CSV tables]
    H --> J[review queue<br/>review_puncta GUI]
    J -.->|human labels: validation set| K[(accuracy on real data<br/>NOT YET MEASURED)]
    R[(DeLTA exports<br/>external ML tool)] -.->|reference check only| D
    S[(earlier Python pipeline<br/>reference record)] -.->|reference check only| D
    X[cell segmentation / tracking /<br/>lysis classification]:::missing

    classDef missing fill:#eee,stroke:#999,stroke-dasharray: 5 5,color:#777
    classDef ml fill:#fde2e2,stroke:#c66
    classDef det fill:#e2effd,stroke:#3a7bd5
    classDef qc fill:#e6f5e6,stroke:#3a3
    class C,D,E,G,H det
    class F,J,K,B qc
    class R ml
```

Blue: deterministic image processing. Green: validation and quality control. Red: an external machine-learning tool (DeLTA), used only as a reference. Grey, dashed: not implemented. There is no biological event *classification* yet; the temporal-analysis stage only flags events.

## Installation

Tested environment (the only one tested so far):

| Requirement | Tested version | Notes |
|---|---|---|
| OS | macOS 14 (Apple silicon, arm64) | Linux/Windows untested |
| MATLAB | R2026b Update 3 | |
| MATLAB toolboxes | Image Processing, Signal Processing, Statistics and Machine Learning, Computer Vision | determined with `matlab.codetools.requiredFilesAndProducts` |
| Bio-Formats for MATLAB (reads `.czi`) | 8.5.0 | downloaded by `scripts/fetch_bioformats.sh` (checksum-verified) |
| Java for MATLAB | Amazon Corretto 11 | **only for MATLAB on Apple silicon**, which ships without Java: `scripts/fetch_java.sh` |
| Python | not needed | |
| DeLTA | not needed | its exports are optional reference data |

Details: [docs/installation.md](docs/installation.md).

## Quick start

```sh
git clone https://github.com/ArkinLaboratory/Phage_Assembly_MM.git
cd Phage_Assembly_MM
sh scripts/fetch_bioformats.sh
sh scripts/fetch_java.sh                 # Apple-silicon Macs only
# put your movie in data/raw/ and set paths.input_movie in config/default_config.json
sh scripts/run_matlab.sh "run_pipeline('config/default_config.json')"
sh scripts/run_matlab.sh "run_validation"
```
Or, in the MATLAB desktop: `run("setup_project.m")`, then `run_pipeline("config/default_config.json")`.
A full run of the example movie takes about 7 minutes (6.5 min measured) on an M-series MacBook Pro. Step-by-step guide for first-time users: **[QUICKSTART.md](QUICKSTART.md)**.

## Inputs and outputs

**Input:** any microscopy file Bio-Formats can read. Only Zeiss `.czi` has been tested: one or more positions, a structure channel such as phase contrast, a fluorescent reporter channel, and a single z-plane. The file must record the pixel size; the objective NA and emission wavelength are needed for the theoretical spot size (configurable fallback for the wavelength). Raw files are only read, never modified.

**Outputs:** written to `outputs/<movie>/`:

| Folder | Contents |
|---|---|
| `tables/` | `spots.csv` (every detection, every detector), `trench_frames.csv` (per trench and frame), `trench_onset.csv` (per trench), `trenches.csv`, `drift.csv`, `channel_offset.csv`; columns in [docs/data_dictionary.md](docs/data_dictionary.md) |
| `videos/` | `focus_trenches.mp4`, `overview_all_reporter_trenches.mp4` |
| `reports/` | one Markdown report with figures per stage (`00_inspection` … `04_puncta`, `validation_registration`) |
| `review/` | `queue.csv` (cases to review) and `labels_<reviewer>.csv` |
| `cache/` | intermediate results (`.mat`), reused when inputs, settings and code are unchanged; `tuned_parameters.json` |
| `run_records/` | the exact config file used for every run, and `run_log.csv` |

## Documentation

- [QUICKSTART.md](QUICKSTART.md): from a fresh clone to results
- [docs/installation.md](docs/installation.md): requirements and setup
- [docs/pipeline.md](docs/pipeline.md): what each stage does, inputs and outputs
- [docs/deterministic_model.md](docs/deterministic_model.md): the mathematics of detection
- [docs/parameter_guide.md](docs/parameter_guide.md): every configuration parameter
- [docs/validation.md](docs/validation.md): tests, synthetic benchmark, what has and has not been validated
- [docs/data_dictionary.md](docs/data_dictionary.md): every output column, units, coordinates
- [docs/troubleshooting.md](docs/troubleshooting.md): common errors
- [docs/file_mapping.md](docs/file_mapping.md): where files of the earlier working project went

## Current status and limitations

| Component | Status |
|---|---|
| Movie import, metadata, checksum | Complete, tested against an independent reader |
| Drift correction (translation) | Complete, tested with known shifts |
| Trench detection, persistent IDs, manual correction | Complete, checked against two independent references |
| Noise model, variance stabilization | Complete, tested |
| Six puncta detectors + Gaussian fit | Complete, tested on synthetic images |
| Parameter selection on synthetic ground truth | Complete, **synthetic validation only** |
| Temporal analysis, provisional onset | Experimental: onset rule not biologically defined |
| Review tool and review queue | Complete; **no human labels collected yet** |
| Accuracy on real biological data | **Not measured** |
| Cell segmentation, tracking, lineage, per-cell assignment | **Not implemented** |
| Lysis / exit classification | **Not implemented** (flags only) |

Known issues:
1. After lysis, bright debris can be counted as "in cell" (example frame above).
2. The tuned matched-filter width (87 nm) is half the measured puncta width (~175 nm), so large bright assemblies can be missed.
3. The negative control is assumed: early frames are treated as puncta-free, because no no-phage control movie exists.
4. Only one movie has been analysed, so behaviour across recordings is unknown.
5. Only macOS on Apple silicon has been tested.

## Credits

Developed in the **Arkin Laboratory, UC Berkeley**:
- **Han-Jiun Ke**: pipeline design and implementation
- **Josh Huang**: deterministic Gaussian-template detection concept; DeLTA segmentation exports used as reference data
- **Adam Arkin**: principal investigator

## License

Code and documentation: [MIT License](LICENSE). The example videos, figures and tables in `examples/` are derived from unpublished microscopy data of the Arkin Laboratory and are shared with permission for illustration. Downloaded third-party components keep their own licenses (below).

## Acknowledgments and references

Software and methods used or adapted:
- **Bio-Formats**: Linkert M. *et al.* (2010) Metadata matters: access to image data in the real world. *J Cell Biol* 189:777–782. GPL-2.0; downloaded, not redistributed.
- **DeLTA**: Lugagne J-B, Lin H, Dunlop MJ (2020) DeLTA: automated cell segmentation, tracking, and lineage reconstruction using deep learning. *PLoS Comput Biol* 16:e1007673; O'Connor OM *et al.* (2022) DeLTA 2.0. *PLoS Comput Biol* 18:e1009797. Its exports are used only as reference data.
- **Gaussian PSF approximation**: Zhang B, Zerubia J, Olivo-Marin J-C (2007) Gaussian approximations of fluorescence microscope point-spread function models. *Appl Opt* 46:1819–1829.
- **Generalized Anscombe transform**: Murtagh F, Starck J-L, Bijaoui A (1995) Image restoration with noise suppression using a multiresolution support. *Astron Astrophys Suppl Ser* 112:179–189.
- **Elbow threshold** idea: Imbert A *et al.* (2022) FISH-quant v2 / Big-FISH. *RNA* 28:786–795.
- **LoG spot detector** as in TrackMate: Tinevez J-Y *et al.* (2017) *Methods* 115:80–90.
- **Amazon Corretto 11** (OpenJDK, GPL-2.0 with Classpath Exception): downloaded, not redistributed.
