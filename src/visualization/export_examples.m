function files = export_examples(config, prefix)
%EXPORT_EXAMPLES Copy representative outputs of one analysed movie into examples/.
%   files = export_examples(config)                  prefix "example_01"
%   files = export_examples(config, "example_02")
%
%   Needs a full pipeline run. Writes to examples/ (sub-folders annotated_videos, figures,
%   results) under stable, descriptive names, plus two lightweight previews for the README:
%     <prefix>_puncta_detection_preview.gif   focus video, every 2nd frame, reduced size
%     <prefix>_known_issue_debris.png          a frame where post-lysis debris is still counted
%   Example media are git-ignored until sharing permission for the underlying data is confirmed.

arguments
    config struct
    prefix (1,1) string = "example_01"
end
context = struct();
context.movieName = string(fileparts_name(project_path(config.paths.input_movie)));
root = fullfile(project_path(config.paths.output_folder), context.movieName);
examples = project_path("examples");
folders = struct("videos", fullfile(examples, "annotated_videos"), "figures", fullfile(examples, "figures"), ...
                 "results", fullfile(examples, "results"));
for f = string(fieldnames(folders))', if ~isfolder(folders.(f)), mkdir(folders.(f)); end, end

copies = [
    fullfile(root, "videos", "focus_trenches.mp4"),                       fullfile(folders.videos, prefix + "_puncta_detection_focus.mp4")
    fullfile(root, "videos", "overview_all_reporter_trenches.mp4"),       fullfile(folders.videos, prefix + "_puncta_detection_all_trenches.mp4")
    fullfile(root, "reports", "04_puncta", "puncta_counts_over_time.png"), fullfile(folders.figures, prefix + "_puncta_counts_over_time.png")
    fullfile(root, "reports", "04_puncta", "method_comparison.png"),      fullfile(folders.figures, prefix + "_detector_comparison.png")
    fullfile(root, "reports", "03_benchmark", "benchmark_curves.png"),    fullfile(folders.figures, prefix + "_synthetic_benchmark.png")
    fullfile(root, "reports", "02_characterization", "characterization.png"), fullfile(folders.figures, prefix + "_data_characterization.png")
    fullfile(root, "reports", "01_registration_trenches", "trench_overlay_reporter_max_zoom.png"), fullfile(folders.figures, prefix + "_trench_detection.png")
    fullfile(root, "reports", "review_tool.png"),                         fullfile(folders.figures, prefix + "_review_tool.png")
    fullfile(root, "tables", "trench_onset.csv"),                         fullfile(folders.results, prefix + "_trench_onset.csv")
];
overlay = dir(fullfile(root, "reports", "04_puncta", "before_after_*.png"));
if ~isempty(overlay)
    copies(end+1, :) = [fullfile(overlay(1).folder, overlay(1).name), fullfile(folders.figures, prefix + "_detection_overlay.png")];
end
for i = 1:size(copies, 1)
    if ~isfile(copies(i, 1)), error("export_examples:missing", "Missing %s: run the full pipeline first.", copies(i, 1)); end
    copyfile(copies(i, 1), copies(i, 2));
end

% small measurement tables: primary-detector spots and per-frame counts of the busiest trench
spots = readtable(fullfile(root, "tables", "spots.csv"), "TextType", "string");
frames = readtable(fullfile(root, "tables", "trench_frames.csv"), "TextType", "string");
primary = string(config.puncta.method);
busiest = groupsummary(frames, "trench_id", "sum", "n_spots");
busiest = busiest.trench_id(find(busiest.sum_n_spots == max(busiest.sum_n_spots), 1));
writetable(spots(spots.method == primary & spots.trench_id == busiest, :), ...
           fullfile(folders.results, prefix + "_puncta_measurements.csv"));
writetable(frames(frames.trench_id == busiest, :), fullfile(folders.results, prefix + "_trench_time_series.csv"));

% previews from the focus video
reader = VideoReader(fullfile(root, "videos", "focus_trenches.mp4"));
gifFile = fullfile(folders.figures, prefix + "_puncta_detection_preview.gif");
k = 0; first = true;
while hasFrame(reader)
    frame = readFrame(reader); k = k + 1;
    if k == 26, imwrite(frame, fullfile(folders.figures, prefix + "_known_issue_debris.png")); end
    if mod(k, 2) == 0, continue, end
    [indexed, map] = rgb2ind(imresize(frame, 0.45), 128, "nodither");
    if first
        imwrite(indexed, map, gifFile, "gif", "LoopCount", inf, "DelayTime", 0.5); first = false;
    else
        imwrite(indexed, map, gifFile, "gif", "WriteMode", "append", "DelayTime", 0.5);
    end
end
files = [copies(:, 2); gifFile];
fprintf("Examples written to %s\n", examples);
end


function name = fileparts_name(path)
[~, name] = fileparts(path);
end
