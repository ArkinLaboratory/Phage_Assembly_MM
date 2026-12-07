# Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Bio-Formats not found in .../third_party/bfmatlab` | Bio-Formats not downloaded | `sh scripts/fetch_bioformats.sh` |
| `no runtime environment for Java`, or `bfGetReader` Java errors | MATLAB on Apple silicon has no Java | `sh scripts/fetch_java.sh`. Terminal: `run_matlab.sh` uses it automatically. Desktop: `jenv(fullfile(pwd, "third_party/java/amazon-corretto-11.jdk/Contents/Home"))`, restart MATLAB |
| `MATLAB not found; set MATLAB=...` | MATLAB not in `/Applications` or on PATH | `MATLAB=/path/to/MATLAB/bin/matlab sh scripts/run_matlab.sh "..."` |
| First terminal run hangs | MATLAB waits for first-time sign-in/activation | open the MATLAB desktop once and sign in |
| `Input movie not found` | wrong `paths.input_movie` | path relative to the repository folder, or absolute |
| `Structure/Reporter channel '...' not in the movie (channels: ...)` | channel name differs from the file | copy the name exactly from the message into `channels.*` |
| `Emission wavelength not in the file` | metadata lacks it | set `puncta.emission_wavelength_nm_if_missing` (nm) from the filter set |
| `No trench result for <movie>. Run the 'register' stage first` | later stage run alone | `run_pipeline(cfg)` without `Stages`, or include `register` |
| `Run the benchmark stage first (no .../tuned_parameters.json)` | `detect` before `benchmark` | include `benchmark`, or set `puncta.overrides` for every method |
| Wrong or missing trenches in `trench_overlay_*.png` | unusual device or contrast | adjust `trenches.*` ([parameter_guide.md](parameter_guide.md)), or edit `tables/trenches_manual.csv` |
| Many spots in empty trenches or along filaments | threshold too permissive | lower `puncta.parameter_grid.max_false_per_100um2_cell`; rerun from `benchmark` |
| Obvious large puncta not circled | detector width too small for large assemblies | set `puncta.overrides.matched.sigma_um` near the measured width (`reports/02_characterization`) |
| Debris after lysis counted as "in cell" | known limitation of the cell-region rule | check `flag_cell_signal_lost`; ignore counts after it |
| Stage recomputes every time | code or settings changed (by design) | see `cache/history.csv` |
| Tests "skipped" | example movie, its results or reference data missing | expected without data; run the pipeline first for the result-dependent tests |
| `review_puncta` window empty or very small | screen too small | maximise the window; it rescales |
