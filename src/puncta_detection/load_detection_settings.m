function [settings, source] = load_detection_settings(context, characterization, method)
%LOAD_DETECTION_SETTINGS Detection settings for one method: config override if present, else benchmark result.
%   [settings, source] = load_detection_settings(context, characterization, "log_multiscale")
%
%   Order: config.puncta.overrides.<method> (set by a person) > <output_folder>/<movie>/cache/
%   tuned_parameters.json (written by stage_benchmark_detectors). source says which.

overrides = context.config.puncta.overrides;
if isstruct(overrides) && isfield(overrides, method)
    p = overrides.(method);
    source = "config override";
else
    file = fullfile(context.cacheFolder, "tuned_parameters.json");
    if ~isfile(file)
        error("load_detection_settings:noTuning", "Run stage_benchmark_detectors first (no %s).", file);
    end
    tuned = jsondecode(fileread(file));
    p = tuned.(method);
    source = "benchmark (tuned_parameters.json)";
end
settings = detection_settings(context, characterization, method, p.sigma_um, p.min_separation_um, p.threshold);
end
