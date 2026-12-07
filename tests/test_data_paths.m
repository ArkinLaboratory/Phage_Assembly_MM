function paths = test_data_paths()
%TEST_DATA_PATHS Where the tests find the example movie, its pipeline results and references.
%   paths = test_data_paths()
%
%   Tests that need real data use the movie in config/default_config.json and are SKIPPED
%   (not failed) when it, its pipeline results or the optional reference data are absent.
%   Numerical expectations in those tests (e.g. 16 reporter-positive trenches) are specific
%   to the example movie Classification_test.
config = load_config();
paths.config = config;
paths.moviePath = project_path(config.paths.input_movie);
[~, paths.movieName] = fileparts(paths.moviePath);
paths.cacheFolder = fullfile(project_path(config.paths.output_folder), paths.movieName, "cache");
paths.reviewQueue = fullfile(project_path(config.paths.output_folder), paths.movieName, "review", "queue.csv");
paths.pythonRunInfo = fullfile(reference_path(config, "python_v0_folder", paths.movieName), "run_info.json");
paths.deltaPattern = reference_path(config, "delta_export_pattern", paths.movieName);
paths.reporter = string(config.channels.reporter);
end
