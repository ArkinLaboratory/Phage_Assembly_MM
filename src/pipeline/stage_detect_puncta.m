function out = stage_detect_puncta(config)
%STAGE_DETECT_PUNCTA Pipeline stage "detect": puncta in every reporter trench and frame.
%   out = stage_detect_puncta(config)   (needs "register", "characterize" and "benchmark")
%
%   Detection settings per method: config.puncta.overrides.<method> if set, else
%   cache/tuned_parameters.json from the benchmark stage.
%
%   For each reporter trench and frame:
%     - every detector runs with its own settings (agreement between them = confidence);
%     - every spot is measured on the RAW image (peak, background, integrated intensity, SNR,
%       Gaussian fit) and placed in raw and drift-corrected (registered) coordinates;
%     - spots are assigned to the TRENCH and flagged in_cell (inside the reporter-bright cell
%       region). Assignment to individual cell IDs needs cell segmentation + lineage, which
%       this pipeline does not have yet.
%   Temporal analysis (primary detector): spots seen again in the previous/next frame
%   (persistent), onset frame (PROVISIONAL rule, config.puncta.onset), intermittent frames,
%   sudden loss of the cell signal (lysis, exit or segmentation: flagged, NOT classified).
%
%   Outputs: tables/spots.csv, tables/trench_frames.csv, tables/trench_onset.csv,
%   cache/run.mat, reports/04_puncta/ (report.md, count plots, method comparison, overlays).

arguments
    config struct
end
context = analysis_context(config);
characterization = load(fullfile(context.cacheFolder, "characterization.mat"));
puncta = context.config.puncta; um = context.um;
registration = context.registration;
docFolder = fullfile(context.reportFolder, "04_puncta");
if ~isfolder(docFolder), mkdir(docFolder); end
methods = ["matched", "ncc", "log", "log_multiscale", "dog", "localbg"];
primary = string(puncta.method);
comparison = "matched";                    % second line in plots/tables
if primary == "matched", comparison = "log_multiscale"; end
for method = methods
    [settings.(method), source.(method)] = load_detection_settings(context, characterization, method);
end
reporterIndex = find(context.movieInfo.channelNames == context.config.channels.reporter, 1);
frameTimes = context.movieInfo.frameTimesS(:, reporterIndex);
timeMin = (frameTimes - frameTimes(1)) / 60;
matchPx = puncta.synthetic.match_distance_um / um;

% --- detect and measure ---------------------------------------------------------------------
spots = table(); frames = table();
for s = context.stacks
    trench = context.reporter(context.reporter.trench_id == s.trench_id, :);
    for k = 1:numel(s.frames)
        f = s.frames(k);
        image = double(s.image(:, :, k));
        [cellMask, cellLevel] = find_cell_region(image, s.lumenMask, puncta.cell_min_above_wall_counts);
        row = table(s.trench_id, f, timeMin(f), nnz(cellMask) * um^2, cellLevel, ...
                    'VariableNames', ["trench_id", "frame", "time_min", "cell_area_um2", "cell_median_reporter"]);
        for method = methods
            found = detect_puncta(image, s.lumenMask, settings.(method));
            measured = measure_puncta(image, found, mean(settings.(method).sigmaPx), ...
                characterization.noiseModel, WindowSigmas=puncta.fit_window_sigmas, SigmaRange=puncta.fit_sigma_range');
            measured = placeSpots(measured, s, k, f, timeMin(f), cellMask, trench, registration, um);
            spots = [spots; measured];                                    %#ok<AGROW>
            row.("n_" + method) = nnz(measured.in_cell);
        end
        frames = [frames; row];                                           %#ok<AGROW>
    end
    fprintf("trench %2d done\n", s.trench_id);
end

% --- agreement between detectors (primary spots only) ------------------------------------------
isPrimary = spots.method == primary;
agree = zeros(height(spots), 1);
for i = find(isPrimary)'
    same = spots.trench_id == spots.trench_id(i) & spots.frame == spots.frame(i) & ~isPrimary;
    others = spots(same, :);
    near = hypot(others.x_registered - spots.x_registered(i), others.y_registered - spots.y_registered(i)) <= matchPx;
    agree(i) = numel(unique(others.method(near)));
end
spots.n_other_methods_agree = agree;

% --- temporal analysis (primary detector) ------------------------------------------------------
p = spots(isPrimary, :);
[persistentFlag, previousDistance, nextDistance] = link_puncta_in_time(p, puncta.temporal_link_um / um);
spots.persistent = false(height(spots), 1);
spots.persistent(isPrimary) = persistentFlag;
spots.dist_prev_frame_um = nan(height(spots), 1); spots.dist_next_frame_um = nan(height(spots), 1);
spots.dist_prev_frame_um(isPrimary) = previousDistance * um;
spots.dist_next_frame_um(isPrimary) = nextDistance * um;

frames.n_spots = frames.("n_" + primary);
frames = addFrameFlags(frames);
onset = onsetTable(frames, methods, primary, puncta.onset);
onset = compareWithPythonV0(onset, context);

% --- save ----------------------------------------------------------------------------------
writetable(spots, fullfile(context.tableFolder, "spots.csv"));
writetable(frames, fullfile(context.tableFolder, "trench_frames.csv"));
writetable(onset, fullfile(context.tableFolder, "trench_onset.csv"));
run = struct("settings", settings, "source", source, "primary", primary, "config", puncta, ...
             "noiseModel", characterization.noiseModel, "created", string(datetime("now")));
save(fullfile(context.cacheFolder, "run.mat"), "spots", "frames", "onset", "run", "-v7.3");

out = struct("spots", spots, "frames", frames, "onset", onset);
writeTimeSeries(frames, onset, primary, comparison, docFolder);
writeMethodComparison(spots, frames, onset, methods, primary, docFolder);
writeBeforeAfter(context, characterization, settings.(primary), spots(isPrimary, :), docFolder);
writeReport(out, context, settings, source, methods, primary, comparison, docFolder);
fprintf("Report: %s\n", fullfile(docFolder, "report.md"));
end


%% ===================================================================== per-spot placement
function measured = placeSpots(measured, s, k, frame, timeMin, cellMask, trench, registration, um)
% Add trench, time, raw + registered coordinates (fit centre when the fit is good) and in_cell.
n = height(measured);
useFit = measured.fit_ok;
rowPos = measured.row; colPos = measured.col;
rowPos(useFit) = measured.fit_row(useFit); colPos(useFit) = measured.fit_col(useFit);
rawY = s.rawRow0(k) + rowPos - 1;
rawX = s.rawCol0(k) + colPos - 1;
[xReg, yReg] = to_registered_coordinates(registration, rawX, rawY, frame);
inCell = cellMask(sub2ind(size(cellMask), measured.row, measured.col));
measured = [table(repmat(s.trench_id, n, 1), repmat(frame, n, 1), repmat(timeMin, n, 1), ...
                  'VariableNames', ["trench_id", "frame", "time_min"]), measured];
measured.x_raw = rawX; measured.y_raw = rawY;
measured.x_registered = xReg; measured.y_registered = yReg;
measured.from_closed_end_um = (trench.y_closed_end - yReg) * um;
measured.in_cell = inCell;
measured.quality_score = measured.score;         % noise-normalised detection score (see report)
end


%% ===================================================================== temporal summaries
function frames = addFrameFlags(frames)
% Flags (not decisions): one-frame spot appearances, sudden loss of the cell signal.
frames.flag_intermittent = false(height(frames), 1);
frames.flag_cell_signal_lost = false(height(frames), 1);
for id = unique(frames.trench_id)'
    rows = find(frames.trench_id == id);
    [~, order] = sort(frames.frame(rows)); rows = rows(order);
    n = frames.n_spots(rows); area = frames.cell_area_um2(rows);
    for j = 1:numel(rows)
        before = j > 1 && n(j - 1) > 0; after = j < numel(rows) && n(j + 1) > 0;
        frames.flag_intermittent(rows(j)) = n(j) > 0 && ~before && ~after;
        if j > 1 && area(j - 1) > 2 && area(j) < 0.5 * area(j - 1)
            frames.flag_cell_signal_lost(rows(j)) = true;   % lysis, exit or segmentation
        end
    end
end
end


function onset = onsetTable(frames, methods, primary, rule)
ids = unique(frames.trench_id);
onset = table(ids, 'VariableNames', "trench_id");
for method = methods
    values = nan(numel(ids), 1);
    for i = 1:numel(ids)
        t = sortrows(frames(frames.trench_id == ids(i), :), "frame");
        k = find_assembly_onset(t.("n_" + method), rule.min_spots, rule.min_consecutive_frames);
        if ~isnan(k), values(i) = t.frame(k); end
    end
    onset.("onset_frame_" + method) = values;
end
onset.onset_frame = onset.("onset_frame_" + primary);
onset.max_spots = arrayfun(@(id) max(frames.n_spots(frames.trench_id == id)), ids);
lost = arrayfun(@(id) min([frames.frame(frames.trench_id == id & frames.flag_cell_signal_lost); NaN]), ids);
onset.first_cell_signal_lost_frame = lost;
onset.intermittent_frames = arrayfun(@(id) nnz(frames.flag_intermittent(frames.trench_id == id)), ids);
end


function onset = compareWithPythonV0(onset, context)
% Optional reference: an earlier Python pipeline run on the same movie (cells_events.csv in
% config.paths.reference.python_v0_folder): first punctum per cell, 0-based frames, trench by x.
file = fullfile(reference_path(context.config, "python_v0_folder", context.movieName), "cells_events.csv");
onset.python_v0_first_punctum_frame = nan(height(onset), 1);
onset.python_v0_outcomes = strings(height(onset), 1);
if ~isfile(file), return, end
v0 = readtable(file, "TextType", "string");
for i = 1:height(onset)
    x = context.reporter.x_center(context.reporter.trench_id == onset.trench_id(i));
    mine = v0(abs(v0.trench_x - x) < 40, :);
    if isempty(mine), continue, end
    onset.python_v0_first_punctum_frame(i) = min(mine.first_punctum_frame + 1, [], "omitnan");
    onset.python_v0_outcomes(i) = strjoin(unique(mine.outcome(mine.outcome ~= "ambiguous")), "/");
end
end


%% ===================================================================== figures
function writeTimeSeries(frames, onset, primary, comparison, docFolder)
ids = unique(frames.trench_id);
f = figure("Visible", "off", "Position", [0 0 1600 1000]); theme(f, "light");
tiledlayout(f, 4, 4, "TileSpacing", "compact");
for i = 1:numel(ids)
    t = sortrows(frames(frames.trench_id == ids(i), :), "frame");
    nexttile;
    yyaxis left
    hPrimary = stairs(t.frame, t.n_spots, "k-", "LineWidth", 1.5); hold on
    hMatched = stairs(t.frame, t.("n_" + comparison), "-", "Color", [0.2 0.5 1]);
    ylabel("spots in cell");
    yyaxis right
    hYfp = plot(t.frame, t.cell_median_reporter, "-", "Color", [0.9 0.6 0]); ylabel("cell reporter");
    o = onset(onset.trench_id == ids(i), :);
    if ~isnan(o.onset_frame), xline(o.onset_frame, "r-", "LineWidth", 1.5); end
    if ~isnan(o.python_v0_first_punctum_frame), xline(o.python_v0_first_punctum_frame, "m--"); end
    title(sprintf("Trench %d", ids(i))); xlim([1 max(frames.frame)]);
end
yyaxis left                                % legend handles that exist in every case
hOnset = plot(NaN, NaN, "r-", "LineWidth", 1.5); hV0 = plot(NaN, NaN, "m--");
lg = legend([hPrimary hMatched hYfp hOnset hV0], ["spots (" + primary + ")", "spots (" + comparison + ")", "cell reporter median", "onset (provisional)", "Python v0 first punctum"], ...
            "Interpreter", "none", "Orientation", "horizontal");
lg.Layout.Tile = "south";
exportgraphics(f, fullfile(docFolder, "puncta_counts_over_time.png"), "Resolution", 100);
close(f);
end


function writeMethodComparison(spots, frames, onset, methods, primary, docFolder)
f = figure("Visible", "off", "Position", [0 0 1500 450]); theme(f, "light");
tiledlayout(f, 1, 3, "TileSpacing", "compact");
nexttile;
totals = arrayfun(@(m) sum(frames.("n_" + m)), methods);
bar(categorical(methods, methods), totals); ylabel("spots in cells (all trench-frames)"); title("Detections per method");
nexttile;
p = spots(spots.method == primary & spots.in_cell, :);
histogram(p.n_other_methods_agree, -0.5:1:5.5);
xlabel("other methods detecting the same spot"); ylabel(primary + " spots"); title("Agreement with the primary detector", "Interpreter", "none");
nexttile; hold on
for m = methods
    plot(onset.trench_id, onset.("onset_frame_" + m), "o-", "DisplayName", m);
end
plot(onset.trench_id, onset.python_v0_first_punctum_frame, "k*", "MarkerSize", 10, "DisplayName", "Python v0");
xlabel("trench"); ylabel("onset frame (provisional rule)"); title("Onset by method");
legend("Interpreter", "none", "Location", "eastoutside");
exportgraphics(f, fullfile(docFolder, "method_comparison.png"), "Resolution", 100);
close(f);
end


function writeBeforeAfter(context, characterization, settings, primarySpots, docFolder)
% Raw | filtered (detector response) | raw with detections, for the trench-frame with most spots.
delete(fullfile(docFolder, "before_after_*.png"));          % figures from earlier runs
counts = groupsummary(primarySpots(primarySpots.in_cell, :), ["trench_id", "frame"]);
counts = sortrows(counts, "GroupCount", "descend");
for c = 1:min(2, height(counts))
    s = context.stacks([context.stacks.trench_id] == counts.trench_id(c));
    k = find(s.frames == counts.frame(c));
    image = double(s.image(:, :, k));
    [~, response] = detect_puncta(image, s.lumenMask, settings);
    d = primarySpots(primarySpots.trench_id == counts.trench_id(c) & primarySpots.frame == counts.frame(c), :);
    f = figure("Visible", "off", "Position", [0 0 700 1000]); theme(f, "light");
    tiledlayout(f, 1, 3, "TileSpacing", "tight");
    nexttile; imshow(image, prctile(image(:), [1 99.8])); title("raw reporter");
    nexttile; imshow(response, prctile(response(:), [1 99.9])); title("detector response");
    nexttile; imshow(image, prctile(image(:), [1 99.8])); hold on
    rowPos = d.row; colPos = d.col;
    plot(colPos(d.persistent), rowPos(d.persistent), "o", "Color", [0.1 0.9 0.1], "MarkerSize", 10, "LineWidth", 1.2);
    plot(colPos(~d.persistent), rowPos(~d.persistent), "o", "Color", [1 0.6 0], "MarkerSize", 10, "LineWidth", 1.2);
    title("detections");
    sgtitle(sprintf("Trench %d, frame %d (%s): green = also in a neighbouring frame, orange = this frame only", ...
            counts.trench_id(c), counts.frame(c), settings.method), "Interpreter", "none", "FontSize", 9);
    exportgraphics(f, fullfile(docFolder, sprintf("before_after_trench%02d_frame%02d.png", counts.trench_id(c), counts.frame(c))), "Resolution", 110);
    close(f);
end
end


function writeReport(out, context, settings, source, methods, primary, comparison, docFolder)
spots = out.spots; frames = out.frames; onset = out.onset;
p = spots(spots.method == primary & spots.in_cell, :);
settingRows = strings(0, 1);
for m = methods
    s = settings.(m);
    settingRows(end+1) = sprintf("| %s | %.0f | %.0f | %.2f | %s |", m, s.sigmaUm * 1000, s.minSeparationUm * 1000, s.threshold, source.(m)); %#ok<AGROW>
end
onsetRows = compose("| %d | %s | %s | %s | %d | %s | %d | %s |", onset.trench_id, fmt(onset.onset_frame), ...
    fmt(onset.("onset_frame_" + comparison)), fmt(onset.python_v0_first_punctum_frame), onset.max_spots, ...
    fmt(onset.first_cell_signal_lost_frame), onset.intermittent_frames, onset.python_v0_outcomes);
bothOnset = ~isnan(onset.onset_frame) & ~isnan(onset.python_v0_first_punctum_frame);
parts = {
"# Puncta detection (" + context.movieName + ")"
"Generated " + string(datetime("now", "Format", "yyyy-MM-dd HH:mm")) + " by `src/pipeline/stage_detect_puncta.m`."
""
"**What kind of result is this?** Spot positions and intensities are MEASURED. Whether a spot is a biological punctum, and the onset frames below, are UNVALIDATED PREDICTIONS until a person reviews them (review_puncta). The onset rule is provisional (config `puncta.onset`)."
""
"## Settings"
sprintf("Primary detector: **%s**. Spots are searched within %.1f µm of the trench centre line and counted when inside the reporter-bright cell region (`in_cell`). Onset = first frame of >= %d consecutive frames with >= %d spot(s) in the cell.", primary, context.config.puncta.mask_half_width_um, context.config.puncta.onset.min_consecutive_frames, context.config.puncta.onset.min_spots)
"| method | sigma (nm) | min separation (nm) | threshold (noise SD) | source |"
"|---|---|---|---|---|"
settingRows
""
"## Summary"
sprintf("- %d reporter trenches x %d frames. Primary detector: %d spots inside cells (%d outside the cell region, kept and flagged).", numel(unique(frames.trench_id)), numel(unique(frames.frame)), height(p), nnz(spots.method == primary & ~spots.in_cell))
sprintf("- Agreement: %.0f%% of primary spots are also found by at least 2 other detectors; %.0f%% by none.", 100 * mean(p.n_other_methods_agree >= 2), 100 * mean(p.n_other_methods_agree == 0))
sprintf("- Temporal consistency: %.0f%% of primary spots have a spot within %.1f µm in the previous or next frame (drift-corrected).", 100 * mean(p.persistent), context.config.puncta.temporal_link_um)
sprintf("- Gaussian fit OK for %.0f%%; fitted sigma median %.0f nm; SNR median %.1f.", 100 * mean(p.fit_ok), 1000 * median(p.fit_sigma(p.fit_ok)) * context.um, median(p.snr, "omitnan"))
sprintf("- Onset found in %d of %d trenches. Where both exist, onset - Python v0 first punctum = %s frames (median %s).", nnz(~isnan(onset.onset_frame)), height(onset), strjoin(string(onset.onset_frame(bothOnset) - onset.python_v0_first_punctum_frame(bothOnset)), ", "), fmt(median(onset.onset_frame(bothOnset) - onset.python_v0_first_punctum_frame(bothOnset))))
""
"## Per trench (frames are 1-based; Python v0 frames converted from 0-based; - = none or no reference)"
"| trench | onset (" + primary + ") | onset (" + comparison + ") | Python v0 first punctum | max spots in a frame | cell signal first lost | one-frame-only frames | Python v0 outcomes |"
"|---|---|---|---|---|---|---|---|"
onsetRows
""
"## Uncertainty and flags"
sprintf("- One-frame-only spots (no spot nearby in adjacent frames): %d of %d primary spots in cells.", nnz(~p.persistent), height(p))
sprintf("- Spots found by the primary detector only: %d.", nnz(p.n_other_methods_agree == 0))
sprintf("- Spots with a failed or implausible Gaussian fit: %d.", nnz(~p.fit_ok))
sprintf("- Trench-frames where the cell signal dropped by > 50%% from the previous frame: %d (lysis, exit or segmentation: NOT classified).", nnz(frames.flag_cell_signal_lost))
sprintf("- Trench-frames with spots but none in the frames before and after: %d.", nnz(frames.flag_intermittent))
"- Cell assignment is per trench only (no cell IDs): a trench may hold several cells."
""
"## Files"
"- `tables/spots.csv` (every detector, every spot), `tables/trench_frames.csv`, `tables/trench_onset.csv` (columns: docs/data_dictionary.md); `cache/run.mat`"
"- Annotated videos: `videos/` (made by the videos stage)"
""
"![counts](puncta_counts_over_time.png)"
"![methods](method_comparison.png)"
};
lines = joinLines(parts);
files = dir(fullfile(docFolder, "before_after_*.png"));
for f = files'
    lines(end+1) = "![" + string(f.name) + "](" + string(f.name) + ")";  %#ok<AGROW>
end
writelines(lines, fullfile(docFolder, "report.md"));
end


function lines = joinLines(parts)
% Stack report pieces (strings or string arrays of any orientation) into one column.
parts = cellfun(@(x) reshape(string(x), [], 1), parts, "UniformOutput", false);
lines = vertcat(parts{:});
end


function text = fmt(values)
text = string(values);
text(ismissing(text) | isnan(values)) = "-";
end
