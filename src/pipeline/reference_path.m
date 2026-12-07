function path = reference_path(config, name, movieName)
%REFERENCE_PATH Path of optional reference data (config.paths.reference.<name>) for a movie.
%   reference_path(config, "python_v0_folder", "Classification_test")
%   "<movie>" in the configured path is replaced by movieName. Returns "" if not configured.
%   Reference data are independent results for the same movie, used only for comparison checks.
path = "";
if isfield(config.paths, "reference") && isfield(config.paths.reference, name)
    path = project_path(replace(string(config.paths.reference.(name)), "<movie>", movieName));
end
end
