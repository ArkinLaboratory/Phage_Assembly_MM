# File mapping: mm-phage-pipeline -> Phage_Assembly_MM

Working MATLAB files were renamed to descriptive snake_case names and grouped by stage.

| original | new |
|---|---|
| `matlab/+mmphage/openMovie.m` | `src/io/open_movie.m` |
| `matlab/+mmphage/closeMovie.m` | `src/io/close_movie.m` |
| `matlab/+mmphage/readPlane.m` | `src/io/read_plane.m` |
| `matlab/+mmphage/readTrenchStacks.m` | `src/io/read_trench_stacks.m` |
| `matlab/+mmphage/estimateDrift.m` | `src/preprocessing/estimate_drift.m` |
| `matlab/+mmphage/registerMovie.m` | `src/preprocessing/register_movie.m` |
| `matlab/+mmphage/readRegistered.m` | `src/preprocessing/read_registered.m` |
| `matlab/+mmphage/toRaw.m` | `src/preprocessing/to_raw_coordinates.m` |
| `matlab/+mmphage/toRegistered.m` | `src/preprocessing/to_registered_coordinates.m` |
| `matlab/+mmphage/findTrenchBand.m` | `src/trench_detection/find_trench_band.m` |
| `matlab/+mmphage/findTrenches.m` | `src/trench_detection/find_trenches.m` |
| `matlab/+mmphage/measureChannelOffset.m` | `src/trench_detection/measure_channel_offset.m` |
| `matlab/+mmphage/estimateNoiseModel.m` | `src/puncta_detection/estimate_noise_model.m` |
| `matlab/+mmphage/stabilizeVariance.m` | `src/puncta_detection/stabilize_variance.m` |
| `matlab/+mmphage/spotFilter.m` | `src/puncta_detection/apply_spot_filter.m` |
| `matlab/+mmphage/detectSpots.m` | `src/puncta_detection/detect_puncta.m` |
| `matlab/+mmphage/measureSpots.m` | `src/puncta_detection/measure_puncta.m` |
| `matlab/+mmphage/cellRegion.m` | `src/puncta_detection/find_cell_region.m` |
| `matlab/scripts/puncta/punctaSettings.m` | `src/puncta_detection/detection_settings.m` |
| `matlab/scripts/puncta/punctaTuned.m` | `src/puncta_detection/load_detection_settings.m` |
| `matlab/+mmphage/punctaOnset.m` | `src/event_analysis/find_assembly_onset.m` |
| `matlab/+mmphage/linkSpotsInTime.m` | `src/event_analysis/link_puncta_in_time.m` |
| `matlab/+mmphage/injectSpots.m` | `src/validation/inject_synthetic_puncta.m` |
| `matlab/+mmphage/matchSpots.m` | `src/validation/match_detections.m` |
| `matlab/+mmphage/elbowThreshold.m` | `src/validation/elbow_threshold.m` |
| `matlab/scripts/phase1_registration_eval.m` | `src/validation/evaluate_registration_methods.m` |
| `matlab/scripts/puncta/puncta_02b_spot_free_check.m` | `src/validation/check_spot_free_frames.m` |
| `matlab/scripts/puncta/punctaReview.m` | `src/review/review_puncta.m` |
| `matlab/scripts/puncta/puncta_04_review_queue.m` | `src/pipeline/stage_build_review_queue.m` |
| `matlab/scripts/puncta/puncta_05_focus_video.m` | `src/visualization/generate_annotated_video.m` |
| `matlab/+mmphage/loadConfig.m` | `src/pipeline/load_config.m` |
| `matlab/+mmphage/projectPath.m` | `src/pipeline/project_path.m` |
| `matlab/+mmphage/runStage.m` | `src/pipeline/run_stage.m` |
| `matlab/scripts/puncta/punctaContext.m` | `src/pipeline/analysis_context.m` |
| `matlab/scripts/phase0_inspect_data.m` | `src/pipeline/stage_inspect_data.m` |
| `matlab/scripts/phase1_run.m` | `src/pipeline/stage_register_and_find_trenches.m` |
| `matlab/scripts/puncta/puncta_01_characterize.m` | `src/pipeline/stage_characterize_data.m` |
| `matlab/scripts/puncta/puncta_02_synthetic_benchmark.m` | `src/pipeline/stage_benchmark_detectors.m` |
| `matlab/scripts/puncta/puncta_03_run.m` | `src/pipeline/stage_detect_puncta.m` |
| `matlab/setup.m` | `setup_project.m` |
| `matlab/run_matlab.sh` | `scripts/run_matlab.sh` |
| `matlab/scripts/fetch_bioformats.sh` | `scripts/fetch_bioformats.sh` |
| `matlab/scripts/fetch_java.sh` | `scripts/fetch_java.sh` |
| `matlab/tests/test_import.m` | `tests/test_movie_import.m` |
| `matlab/tests/test_registration.m` | `tests/test_registration.m` |
| `matlab/tests/test_trenches.m` | `tests/test_trench_detection.m` |
| `matlab/tests/test_puncta.m` | `tests/test_puncta_detection.m` |
| `config/default.json` | `config/default_config.json` |

Not carried over:

| original | why |
|---|---|
| `matlab/scripts/puncta/puncta_00_look.m` | archived: first-look exploration (montages), not part of the pipeline |
| `matlab/scripts/puncta/puncta_run_all.m` | replaced by scripts/run_pipeline.m |
| `matlab/tests/run_all.m` | replaced by scripts/run_validation.m |
| `matlab/README.md` | replaced by README.md, QUICKSTART.md and docs/ |
| `src/mmphage/*.py, scripts/**/*.py` | archived: Python v0 pipeline, Cell-TRACTR/Omnipose experiments, exploration scripts (superseded by MATLAB) |
| `docs/00..11_*.md` | archived: development notes (contain unpublished results and collaborator names); replaced by docs/ |

New files (no counterpart in the earlier project):

| file | purpose |
|---|---|
| `scripts/run_pipeline.m` | single entry point, runs the stages in order, records the config used |
| `scripts/run_validation.m` | runs all tests and the registration comparison |
| `src/pipeline/output_folder.m`, `src/pipeline/reference_path.m` | output layout and optional reference data from the config |
| `src/pipeline/stage_make_videos.m` | videos stage |
| `src/visualization/generate_overview_video.m` | overview video, moved out of the detect stage |
| `src/visualization/export_examples.m` | copies representative outputs to examples/ |
| `tests/test_data_paths.m` | where tests find the example data |
