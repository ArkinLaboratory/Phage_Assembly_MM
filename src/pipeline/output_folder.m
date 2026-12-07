function folder = output_folder(config, movieName, varargin)
%OUTPUT_FOLDER Folder for one movie's outputs (created if needed).
%   output_folder(config, "Classification_test", "tables")
%     -> <repository>/<config.paths.output_folder>/Classification_test/tables
%   Layout under <output_folder>/<movie>/:
%     cache/     stage results (.mat) reused on reruns, tuned_parameters.json, history.csv
%     tables/    CSV results (see docs/data_dictionary.md)
%     reports/   one folder per stage: report.md + figures
%     videos/    annotated videos
%     review/    review queue and reviewers' labels
root = project_path(config.paths.output_folder);
folder = fullfile(root, movieName, varargin{:});
if ~isfolder(folder), mkdir(folder); end
folder = string(folder);
end
