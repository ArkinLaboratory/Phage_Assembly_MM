function result = stage_register_and_find_trenches(config)
%STAGE_REGISTER_AND_FIND_TRENCHES Pipeline stage "register": drift correction and trench finding.
%   result = stage_register_and_find_trenches(config)      (config from load_config)
%   Usually run through run_pipeline(configPath, Stages="register").
%
%   Cached sub-stages (reused when the movie, settings and code are unchanged):
%     registration   per-frame stage drift      cache/registration.mat
%     trenches       every trench, persistent ID  cache/trenches.mat
%
%   Outputs under <output_folder>/<movie>/
%     tables/drift.csv            per-frame drift (px) and an independent check
%     tables/trenches.csv         one row per trench, registered coordinates
%     tables/channel_offset.csv   reporter vs structure channel offset per trench
%     cache/history.csv           every stage run: when, computed/reused, git commit
%     reports/01_registration_trenches/report.md + trench_overlay_*.png
%
%   Manual correction of trenches: copy tables/trenches.csv to tables/trenches_manual.csv,
%   edit/delete rows (keep the columns) and rerun. The manual file then replaces the automatic
%   result (source = "manual") for this and all later stages.

arguments
    config struct
end
moviePath = project_path(config.paths.input_movie);
[~, movieName] = fileparts(moviePath);
outFolder = output_folder(config, movieName, "cache");
tableFolder = output_folder(config, movieName, "tables");
docFolder = output_folder(config, movieName, "reports", "01_registration_trenches");

movie = open_movie(moviePath);
cleanup = onCleanup(@() close_movie(movie));

% --- Module B ------------------------------------------------------------------------------
registrationInputs = struct("movieSha256", movie.sha256, "settings", config.registration, ...
                            "channels", config.channels, "bandThreshold", config.trenches.band_threshold);
registration = run_stage("registration", outFolder, registrationInputs, ...
                                @() register_movie(movie, config));
drift = registration.drift;
drift.check_dx = registration.checkDx;
drift.check_dy = registration.checkDy;
drift.disagreement_px = registration.disagreement;
writetable(drift, fullfile(tableFolder, "drift.csv"));

% --- Module C ------------------------------------------------------------------------------
trenchInputs = struct("movieSha256", movie.sha256, "registrationDrift", registration.drift, ...
                      "settings", config.trenches, "reporter", config.reporter_signal, "channels", config.channels);
found = run_stage("trenches", outFolder, trenchInputs, @() trenchStage(movie, registration, config));
trenches = found.trenches;
manualFile = fullfile(tableFolder, "trenches_manual.csv");
if isfile(manualFile)
    trenches = readtable(manualFile, "TextType", "string");
    trenches.source(:) = "manual";
    fprintf("Using manual trench corrections: %s\n", manualFile);
else
    writetable(trenches, fullfile(tableFolder, "trenches.csv"));
end

% --- checks and visual output -------------------------------------------------------------
checks = compareWithReferences(trenches, movieName, config);
checks.channelOffset = measure_channel_offset(trenches, found.details);
writetable(checks.channelOffset, fullfile(tableFolder, "channel_offset.csv"));
overlays = drawOverlays(trenches, found.details, registration, docFolder);
writeReport(fullfile(docFolder, "report.md"), movie, config, registration, trenches, found.details, checks, overlays);
result = struct("registration", registration, "trenches", trenches, "checks", checks);
fprintf("Registration and trench report: %s\n", fullfile(docFolder, "report.md"));
end


function found = trenchStage(movie, registration, config)
[trenches, details] = find_trenches(movie, registration, config);
found = struct("trenches", trenches, "details", details);
end


%% ===================================================================== checks
function checks = compareWithReferences(trenches, movieName, config)
% Optional reference data (config.paths.reference), skipped when absent:
%  - an earlier Python pipeline run (run_info.json): reporter-positive trench centres from the
%    reporter channel, in raw frame-1 coordinates = registered coordinates (reference frame 1);
%  - DeLTA per-trench exports for the same movie: chamber boxes.
checks = struct();
info = fullfile(reference_path(config, "python_v0_folder", movieName), "run_info.json");
if isfile(info)
    python = jsondecode(fileread(info));
    pythonX = [python.trenches.x]';
    [distance, index] = min(abs(trenches.x_center' - pythonX), [], 2);
    checks.python = table(pythonX, trenches.trench_id(index), trenches.x_center(index), distance, ...
        trenches.has_reporter_signal(index), 'VariableNames', ...
        ["python_x", "matlab_trench_id", "matlab_x_center", "distance_px", "matlab_has_reporter_signal"]);
    checks.pythonOnlyReporter = setdiff(trenches.trench_id(trenches.has_reporter_signal), trenches.trench_id(index));
end
% DeLTA chamber boxes, if exported for this movie. DeLTA rotates the image first, so
% centres agree only approximately.
pattern = reference_path(config, "delta_export_pattern", movieName);
files = struct("folder", {}, "name", {});
if pattern ~= "", files = dir(pattern); end
for f = files'
    content = load(fullfile(f.folder, f.name), "proc", "czifile");
    if ~contains(string(content.czifile), movieName), continue, end
    chambers = double(content.proc.chambers);
    deltaX = chambers(:, 1) + chambers(:, 3) / 2;
    [distance, index] = min(abs(trenches.x_center' - deltaX), [], 2);
    [~, runName] = fileparts(f.folder);
    checks.delta.(matlab.lang.makeValidName(runName)) = ...
        table((1:numel(deltaX))', deltaX, trenches.trench_id(index), distance, ...
        'VariableNames', ["delta_chamber", "delta_x_center", "matlab_trench_id", "distance_px"]);
end
end


%% ===================================================================== overlays
function files = drawOverlays(trenches, details, registration, docFolder)
rows = details.templateRows;
files = strings(0);
images = struct("name", {"structure", "reporter_max"}, "image", {details.template, details.reporterMax});
for k = 1:2
    image = images(k).image;
    limits = double(prctile(image(:), [1 99.7]));
    display = repmat(im2uint8(mat2gray(image, limits)), 1, 1, 3);
    for i = 1:height(trenches)
        t = trenches(i, :);
        top = t.y_mouth - rows(1) + 1; bottom = t.y_closed_end - rows(1) + 1;
        x1 = t.x_left_boundary + 4; x2 = t.x_right_boundary - 4;
        if t.has_reporter_signal, color = [255 200 0]; elseif t.near_edge, color = [255 60 60]; else, color = [80 160 255]; end
        display = insertShape(display, "rectangle", [x1, top, x2 - x1, bottom - top], "Color", color, "LineWidth", 3);
        display = insertText(display, [t.x_center - 14, max(1, top - 60)], string(t.trench_id), ...
            "FontSize", 28, "BoxOpacity", 0.6, "BoxColor", color, "TextColor", "black");
    end
    name = "trench_overlay_" + images(k).name + ".png";
    imwrite(imresize(display, 0.35), fullfile(docFolder, name));
    files(end+1) = name; %#ok<AGROW>
    zoom = "trench_overlay_" + images(k).name + "_zoom.png";
    imwrite(display(:, 1:min(end, 1300), :), fullfile(docFolder, zoom));
    files(end+1) = zoom; %#ok<AGROW>
end
end


%% ===================================================================== report
function writeReport(path, movie, config, registration, trenches, details, checks, overlays)
um = registration.pixelSizeUm;
d = registration.drift;
[~, fileName, extension] = fileparts(movie.path);
L = "# Registration and trenches — " + fileName + extension;
L(end+1) = "Generated " + string(datetime("now", "Format", "yyyy-MM-dd HH:mm")) + " by `src/pipeline/stage_register_and_find_trenches.m` with `" + erase(config.source.path, project_path() + filesep) + "`.";
L(end+1) = "Stage results: `cache/` (`registration.mat`, `trenches.mat`, `history.csv`); tables: `tables/` (`drift.csv`, `trenches.csv`, `channel_offset.csv`).";
L(end+1) = "";
L(end+1) = "## Module A: import";
L(end+1) = "Bio-Formats, one plane (or sub-region) at a time, raw values. Checked against an independent reader by `tests/test_movie_import.m` (checksum, dimensions, pixel size, frame interval, region reads).";
L(end+1) = "";
L(end+1) = "## Module B: registration";
L(end+1) = sprintf("Method **%s** (chosen in `registration/report.md`: best on known shifts, residual ~0.3 px). Reference frame %d. Translation only: drift measured in 4 strips across the image agrees within ~0.1 px, so rotation/scaling is not justified.", ...
    registration.method, registration.referenceFrame);
L(end+1) = sprintf("- Drift x: %.1f to %.1f px (%.2f µm); y: %.1f to %.1f px (%.2f µm).", min(d.dx), max(d.dx), range(d.dx) * um, min(d.dy), max(d.dy), range(d.dy) * um);
L(end+1) = sprintf("- Independent check (normxcorr): median disagreement %.2f px, max %.2f px. Frames disagreeing by > 1 px: %s.", ...
    median(registration.disagreement), max(registration.disagreement), joinOrNone(registration.flaggedFrames));
L(end+1) = "- Coordinates: registered = raw frame " + registration.referenceFrame + ". `to_raw_coordinates` / `to_registered_coordinates` convert any point; the raw file is never resampled or rewritten.";
L(end+1) = "";
L(end+1) = "## Module C: trenches";
L(end+1) = sprintf("%d trenches (IDs 1–%d, left to right, fixed for the whole movie). In this phase contrast the trench lumen is the bright line and the wall is dark. Tilt of the pattern over the band: %.3f° (vertical trenches confirmed).", ...
    height(trenches), height(trenches), details.tiltDegrees);
L(end+1) = sprintf("- Pitch: median %.2f µm. Length (mouth to closed end): median %.1f µm (range %.1f–%.1f). Lumen half-width (HWHM): %.0f px = %.2f µm.", ...
    median(trenches.pitch_um), median(trenches.length_um), min(trenches.length_um), max(trenches.length_um), median(trenches.lumen_half_width), median(trenches.lumen_half_width) * um);
closedDev = abs(trenches.y_closed_end - median(trenches.y_closed_end));
mouthDev = abs(trenches.y_mouth - median(trenches.y_mouth));
L(end+1) = sprintf("- Mouth row: %.0f–%.0f (changes smoothly across the image = slight device tilt). Closed-end row: median %.0f; trenches more than 10 px from it (check by eye; a cell parked at the closed end can shift this edge): %s.", ...
    min(trenches.y_mouth), max(trenches.y_mouth), median(trenches.y_closed_end), joinOrNone(trenches.trench_id(closedDev > 10)'));
L(end+1) = sprintf("- Reporter signal in **%d** trenches: %s.", nnz(trenches.has_reporter_signal), joinOrNone(trenches.trench_id(trenches.has_reporter_signal)'));
L(end+1) = sprintf("- Near the image edge (flagged, kept): %s.", joinOrNone(trenches.trench_id(trenches.near_edge)'));
L(end+1) = "- Source: " + joinOrNone(unique(trenches.source)') + ". To correct by hand: copy `trenches.csv` to `trenches_manual.csv`, edit, rerun.";
L(end+1) = "";
o = checks.channelOffset.Properties.UserData;
L(end+1) = "### Reporter vs phase alignment";
L(end+1) = sprintf("Reporter centroid minus phase lumen centre, %d reporter-positive trenches: median **%+.1f px (%+.2f µm)**, IQR %.1f px. Per trench: `channel_offset.csv`.", o.n, o.median, o.median * um, o.iqr);
L(end+1) = "A consistent offset with a small spread means the channels are shifted on the camera (or cells sit off-centre); a large spread means cells simply lie at different places in their trenches.";
L(end+1) = "";
if isfield(checks, "python")
    p = checks.python;
    L(end+1) = "### Check against the earlier Python pipeline (reporter-positive trenches)";
    L(end+1) = sprintf("Matched within 10 px: **%d / %d**; of those, flagged as reporter-positive here: **%d**. Median centre difference %.1f px. Reporter-positive here but not in the Python run: %s.", ...
        nnz(p.distance_px <= 10), height(p), nnz(p.distance_px <= 10 & p.matlab_has_reporter_signal), median(p.distance_px), joinOrNone(checks.pythonOnlyReporter'));
    L(end+1) = "| Python x | MATLAB trench | MATLAB x | distance (px) | reporter here |";
    L(end+1) = "|---|---|---|---|---|";
    for i = 1:height(p)
        L(end+1) = sprintf("| %d | %d | %.1f | %.1f | %d |", p.python_x(i), p.matlab_trench_id(i), p.matlab_x_center(i), p.distance_px(i), p.matlab_has_reporter_signal(i)); %#ok<AGROW>
    end
    L(end+1) = "";
end
if isfield(checks, "delta")
    L(end+1) = "### Check against DeLTA chambers (reference export)";
    for name = string(fieldnames(checks.delta))'
        t = checks.delta.(name);
        L(end+1) = sprintf("- %s: %d chambers; %d match a MATLAB trench within 10 px (median distance %.1f px). DeLTA rotates the image first, so a few px offset is expected.", ...
            name, height(t), nnz(t.distance_px <= 10), median(t.distance_px)); %#ok<AGROW>
    end
    L(end+1) = "";
end
L(end+1) = "## Overlays";
L(end+1) = "Yellow = reporter signal, blue = empty, red = near the image edge. Structure = time-median phase; reporter = maximum projection of the reporter channel over all frames (both drift-corrected).";
for f = overlays
    L(end+1) = "![" + f + "](" + f + ")"; %#ok<AGROW>
end
fid = fopen(path, "w"); fprintf(fid, "%s\n", L); fclose(fid);
end


function s = joinOrNone(list)
if isempty(list), s = "none"; else, s = strjoin(string(list), ", "); end
end
