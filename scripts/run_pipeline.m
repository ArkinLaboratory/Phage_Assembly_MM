function record = run_pipeline(configPath, options)
%RUN_PIPELINE Run the whole analysis for the movie named in a config file.
%   run_pipeline("config/default_config.json")
%   run_pipeline("config/default_config.json", Stages=["detect" "videos"])   selected stages
%
%   From a terminal (no MATLAB window needed):
%       sh scripts/run_matlab.sh "run_pipeline('config/default_config.json')"
%
%   Stages, in order (each needs the ones before it; heavy intermediate results are cached
%   in <output_folder>/<movie>/cache/ and reused when the movie, settings and code are unchanged):
%     inspect        stage_inspect_data                file, metadata and image-quality report
%     register       stage_register_and_find_trenches  drift correction, trench IDs
%     characterize   stage_characterize_data           noise model, background, puncta size
%     benchmark      stage_benchmark_detectors         synthetic ground truth, parameter choice
%     detect         stage_detect_puncta               puncta in every trench and frame, onset
%     videos         stage_make_videos                 annotated videos
%     review_queue   stage_build_review_queue          cases for human review (review_puncta)
%   Not implemented (no stage exists): cell segmentation, cell tracking / lineage, assignment of
%   puncta to individual cells, lysis classification. See README "Current status".
%
%   Every run writes <output_folder>/<movie>/run_records/<time>_config.json (the exact
%   settings used) and appends to run_records/run_log.csv.

arguments
    configPath (1,1) string = "config/default_config.json"
    options.Stages (1,:) string = ["inspect" "register" "characterize" "benchmark" "detect" "videos" "review_queue"]
end
known = ["inspect" "register" "characterize" "benchmark" "detect" "videos" "review_queue"];
unknown = setdiff(options.Stages, known);
if ~isempty(unknown)
    error("run_pipeline:stage", "Unknown stage(s): %s. Stages are: %s.", strjoin(unknown, ", "), strjoin(known, ", "));
end
stages = known(ismember(known, options.Stages));         % always in pipeline order

config = load_config(configPath);
moviePath = project_path(config.paths.input_movie);
if ~isfile(moviePath)
    error("run_pipeline:noMovie", "Input movie not found: %s\nSet paths.input_movie in %s.", moviePath, configPath);
end
[~, movieName] = fileparts(moviePath);
records = output_folder(config, movieName, "run_records");
started = datetime("now");
stamp = string(started, "yyyyMMdd_HHmmss");
copyfile(config.source.path, fullfile(records, stamp + "_config.json"));
fprintf("Phage_Assembly_MM: %s, stages: %s\n", movieName, strjoin(stages, ", "));

functions = struct("inspect", @stage_inspect_data, "register", @stage_register_and_find_trenches, ...
    "characterize", @stage_characterize_data, "benchmark", @stage_benchmark_detectors, ...
    "detect", @stage_detect_puncta, "videos", @stage_make_videos, "review_queue", @stage_build_review_queue);
seconds = zeros(1, numel(stages));
for k = 1:numel(stages)
    fprintf("\n=== %s ===\n", stages(k));
    timer = tic;
    functions.(stages(k))(config);
    seconds(k) = toc(timer);
end

record = struct("movie", movieName, "config", erase(config.source.path, project_path() + filesep), ...
                "config_sha256", config.source.sha256, "stages", strjoin(stages, " "), ...
                "started", string(started, "yyyy-MM-dd HH:mm:ss"), "seconds", round(sum(seconds)), ...
                "matlab", string(version), "git_commit", gitCommit());
logFile = fullfile(records, "run_log.csv");
row = struct2table(record);
if isfile(logFile), row = [readtable(logFile, "TextType", "string"); row]; end
writetable(row, logFile);
fprintf("\nDone in %.0f s. Outputs: %s\n", sum(seconds), fileparts(records));
end


function commit = gitCommit()
[status, out] = system("git -C """ + project_path() + """ rev-parse --short HEAD");
if status == 0, commit = strtrim(string(out)); else, commit = "not a git checkout"; end
end
