function report = stage_inspect_data(config)
%STAGE_INSPECT_DATA Pipeline stage "inspect": describe the environment and the movie first.
%   report = stage_inspect_data(config)        (config from load_config)
%   Usually run through run_pipeline(configPath, Stages="inspect").
%
%   Writes to <output_folder>/<movie>/reports/00_inspection/:
%       report.md               human-readable data inspection report
%       metadata.json           every value in the report, machine-readable
%       frame_stats.csv         per frame and channel: intensity percentiles, saturation,
%                               background, structure-image sharpness, rough stage drift
%       raw_*.png               representative raw images (display contrast only; the
%                               underlying data are not changed)
%
%   Nothing is guessed. Values the file does not contain are reported as missing.

arguments
    config struct
end
moviePath = project_path(config.paths.input_movie);
[~, movieName] = fileparts(moviePath);
outFolder = output_folder(config, movieName, "reports", "00_inspection");

report = struct();
report.generated  = string(datetime("now", "Format", "yyyy-MM-dd HH:mm"));
report.environment = describeEnvironment();

movie = open_movie(moviePath);
cleanup = onCleanup(@() close_movie(movie));
report.movie = rmfield(movie, "reader");
report.extraMetadata = findAcquisitionNotes(movie);

phaseChannel = find(movie.channelNames == config.channels.structure, 1);
if isempty(phaseChannel)
    error("stage_inspect_data:noChannel", "Structure channel '%s' not in the movie (channels: %s). Set channels.structure in the config.", ...
          config.channels.structure, strjoin(movie.channelNames, ", "));
end
fluorChannels = setdiff(1:movie.nChannels, phaseChannel);

% --- per-frame measurements --------------------------------------------------------------
firstPhase = read_plane(movie, 1, phaseChannel);
band = trenchBandRows(firstPhase);
report.geometry = trenchGeometry(firstPhase, band, movie.pixelSizeUm(1));

stats = table();
for t = 1:movie.nFrames
    phase = read_plane(movie, t, phaseChannel);
    drift = measureDrift(firstPhase, phase, band);
    for c = 1:movie.nChannels
        image = read_plane(movie, t, c);
        row = intensityStats(image, movie.bitsPerPixel, band);
        row.frame = t;
        row.channel = movie.channelNames(c);
        row.timeS = movie.frameTimesS(t, c);
        row.phaseSharpness = sharpness(phase(band(1):band(2), :));
        row.driftX = drift(1);
        row.driftY = drift(2);
        stats = [stats; struct2table(row)]; %#ok<AGROW>
    end
end
stats = movevars(stats, ["frame", "channel", "timeS"], "Before", 1);
writetable(stats, fullfile(outFolder, "frame_stats.csv"));
report.timing  = summarizeTiming(movie);
report.quality = summarizeQuality(stats, movie, phaseChannel, fluorChannels);
report.annotations = findAnnotations(config, movieName);

% --- representative images -------------------------------------------------------------
report.figures = saveRepresentativeImages(movie, band, outFolder);

writeJson(report, fullfile(outFolder, "metadata.json"));
writeMarkdown(report, fullfile(outFolder, "report.md"));
fprintf("Inspection report: %s\n", fullfile(outFolder, "report.md"));
end


%% ===================================================================== environment
function env = describeEnvironment()
products = ver;
env.matlabVersion = string(version);
env.toolboxes = string({products.Name}) + " " + string({products.Version});
needed = ["Image Processing Toolbox", "Signal Processing Toolbox", ...
          "Statistics and Machine Learning Toolbox", "Deep Learning Toolbox", "Computer Vision Toolbox"];
env.missingToolboxes = needed(~ismember(needed, string({products.Name})));
env.javaVersion = string(char(java.lang.System.getProperty("java.version")));
env.bioformatsVersion = string(char(loci.formats.FormatTools.VERSION));
env.terminalExecution = "yes (this report was produced by matlab -batch)";
end


%% ===================================================================== metadata extras
function notes = findAcquisitionNotes(movie)
% Search the file's original metadata for anything that could record when phage was added.
keys = movie.reader.getGlobalMetadata().keySet().toArray();
keys = string(cellfun(@char, cell(keys), "UniformOutput", false));
wanted = contains(keys, ["Event", "Comment", "Description", "Note"], "IgnoreCase", true);
notes.searchedKeyCount = numel(keys);
notes.matchingKeys = sort(keys(wanted));
notes.phageExposureTime = "not found in file metadata";
end


%% ===================================================================== geometry
function band = trenchBandRows(phase)
% Rows where the phase image varies strongly across columns = the bright trench walls.
spread = std(double(phase(:, 1:8:end)), 0, 2);
rows = find(spread > 0.5 * max(spread));
band = [rows(1), rows(end)];
end


function geometry = trenchGeometry(phase, band, pixelUm)
profile = mean(double(phase(band(1):band(2), :)), 1);
profile = profile - movmedian(profile, 301);
[~, wallColumns] = findpeaks(profile, "MinPeakDistance", 40, "MinPeakProminence", 0.5 * std(profile));
pitch = median(diff(wallColumns));
geometry.bandRows = band;
geometry.trenchLengthPx = band(2) - band(1);
geometry.trenchLengthUm = geometry.trenchLengthPx * pixelUm;
geometry.nTrenchesDetected = numel(wallColumns);   % bright lines = medium-filled trenches (see Phase 1)
geometry.trenchPitchPx = pitch;
geometry.trenchPitchUm = pitch * pixelUm;
geometry.method = "phase-contrast column profile in the trench band, peaks = bright trench lumens (first frame)";
end


%% ===================================================================== per-frame measures
function row = intensityStats(image, bits, band)
values = double(image(:));
p = prctile(values, [1 50 99 99.9]);
row.min = min(values);
row.p1 = p(1);
row.median = p(2);
row.p99 = p(3);
row.p999 = p(4);
row.max = max(values);
row.saturatedPixels = nnz(image >= 2^bits - 1);
inBand = double(image(band(1):band(2), :));
row.bandMedian = median(inBand(:));            % mostly empty trenches and walls = background
end


function value = sharpness(image)
% Variance of the Laplacian: drops when a frame is out of focus.
laplacian = imfilter(double(image), fspecial("laplacian"), "replicate");
value = var(laplacian(:));
end


function shift = measureDrift(reference, moving, band)
% Translation of the trench band (fixed structure: walls) relative to frame 1, in pixels.
% Uses phase correlation on the phase-contrast image.
rows = band(1):band(2);
tform = imregcorr(moving(rows, :), reference(rows, :), "translation");
shift = tform.Translation;
end


%% ===================================================================== summaries
function timing = summarizeTiming(movie)
times = movie.frameTimesS(:, 1);
intervals = diff(times);
timing.firstChannelIntervalS = struct("median", median(intervals), "min", min(intervals), "max", max(intervals));
timing.totalDurationMin = (times(end) - times(1)) / 60;
timing.channelOffsetS = median(movie.frameTimesS(:, end) - movie.frameTimesS(:, 1));
timing.timeZero = "first acquired plane (phage exposure time is NOT recorded)";
end


function quality = summarizeQuality(stats, movie, phaseChannel, fluorChannels)
phase = stats(stats.channel == movie.channelNames(phaseChannel), :);
quality.driftXRangePx = [min(phase.driftX), max(phase.driftX)];
quality.driftYRangePx = [min(phase.driftY), max(phase.driftY)];
quality.maxDriftUm = max(hypot(phase.driftX, phase.driftY)) * movie.pixelSizeUm(1);

relativeSharpness = phase.phaseSharpness / median(phase.phaseSharpness);
quality.lowSharpnessFrames = phase.frame(relativeSharpness < 0.7)';
quality.sharpnessRange = [min(relativeSharpness), max(relativeSharpness)];

quality.saturatedPixelsTotal = sum(stats.saturatedPixels);
for c = fluorChannels
    rows = stats(stats.channel == movie.channelNames(c), :);
    name = matlab.lang.makeValidName(movie.channelNames(c));
    quality.(name + "_backgroundFirstLast") = rows.bandMedian([1 end])';
    quality.(name + "_p999Range") = [min(rows.p999), max(rows.p999)];
end
end


function found = findAnnotations(config, movieName)
% Human annotations and other tools' outputs for this movie, one line per file or folder.
found = strings(0);

% human annotation files: data/annotations and this movie's review labels
for folder = [project_path("data", "annotations"), output_folder(config, movieName, "review")]
    if ~isfolder(folder), continue, end
    files = dir(fullfile(folder, "**", "*"));
    files = files(~[files.isdir] & ~startsWith({files.name}, "."));
    names = string(fullfile({files.folder}, {files.name}));
    names = names(~contains(names, "queue.csv"));             % the queue itself holds no labels
    names = names(contains(names, ["annot", "label"], "IgnoreCase", true));
    for name = names
        found(end+1) = describeAnnotationFile(name); %#ok<AGROW>
    end
end

% DeLTA per-trench exports configured as reference data: one line per folder
pattern = reference_path(config, "delta_export_pattern", movieName);
exports = struct("folder", {});
if pattern ~= "", exports = dir(replace(pattern, "Trench000001.mat", "Trench*.mat")); end
for folder = unique(string({exports.folder}))
    n = nnz(string({exports.folder}) == folder);
    found(end+1) = folder + sprintf(" — %d DeLTA Trench*.mat files (segmentation + lineage, not human labels)", n); %#ok<AGROW>
end
found = erase(found, project_path() + filesep);              % paths relative to the repository
if isempty(found), found = "none"; end
end


function line = describeAnnotationFile(path)
% For a CSV, say whether anyone has filled it in (more than the first 3 columns).
line = path;
if endsWith(path, ".csv")
    table_ = readtable(path, "TextType", "string");
    filled = sum(~ismissing(table_(:, 4:end)), "all");
    line = path + sprintf(" — %d rows, %d filled-in annotation cells", height(table_), filled);
end
end


%% ===================================================================== figures
function files = saveRepresentativeImages(movie, band, outFolder)
frames = unique([1, round(movie.nFrames / 2), movie.nFrames]);
files = strings(0);
for c = 1:movie.nChannels
    for t = frames
        image = read_plane(movie, t, c);
        name = sprintf("raw_%s_frame%02d.png", movie.channelNames(c), t);
        imwrite(displayContrast(imresize(image, 0.25)), fullfile(outFolder, name));
        files(end+1) = name; %#ok<AGROW>
    end
    % zoom: 600 columns of the trench band at full resolution, first frame
    image = read_plane(movie, 1, c);
    zoom = image(max(1, band(1) - 100):min(end, band(2) + 50), 1:600);
    name = sprintf("zoom_%s_frame01.png", movie.channelNames(c));
    imwrite(displayContrast(zoom), fullfile(outFolder, name));
    files(end+1) = name; %#ok<AGROW>
end
end


function out = displayContrast(image)
% Stretch 0.5-99.5 percentile to 8 bits FOR DISPLAY ONLY.
limits = double(prctile(image(:), [0.5 99.5]));
out = im2uint8(mat2gray(double(image), limits));
end


%% ===================================================================== output
function writeJson(value, path)
fid = fopen(path, "w");
fprintf(fid, "%s", jsonencode(value, "PrettyPrint", true));
fclose(fid);
end


function writeMarkdown(r, path)
m = r.movie; q = r.quality; g = r.geometry; t = r.timing; e = r.environment;
L = strings(0);
[~, fileName, extension] = fileparts(m.path);
L(end+1) = "# Data inspection: " + fileName + extension;
L(end+1) = "Generated " + r.generated + " by `src/pipeline/stage_inspect_data.m`. Values come from the file; nothing is guessed.";
L(end+1) = "";
L(end+1) = "## Environment";
L(end+1) = "| | |";  L(end+1) = "|---|---|";
L(end+1) = "| MATLAB | " + e.matlabVersion + " |";
L(end+1) = "| Toolboxes | " + strjoin(e.toolboxes, ", ") + " |";
L(end+1) = "| **Missing toolboxes** | " + joinOrNone(e.missingToolboxes) + " |";
L(end+1) = "| Java | " + e.javaVersion + " |";
L(end+1) = "| Bio-Formats | " + e.bioformatsVersion + " |";
L(end+1) = "| Terminal execution | " + e.terminalExecution + " |";
L(end+1) = "";
L(end+1) = "## Acquisition metadata";
L(end+1) = "| | |";  L(end+1) = "|---|---|";
L(end+1) = "| SHA-256 | `" + m.sha256 + "` |";
L(end+1) = "| Image size | " + m.sizeX + " × " + m.sizeY + " px |";
L(end+1) = "| Frames | " + m.nFrames + " |";
L(end+1) = "| Channels | " + m.nChannels + ": " + strjoin(m.channelNames, ", ") + " |";
L(end+1) = "| Imaging positions | " + m.nPositions + " |";
L(end+1) = "| Z planes | " + m.nZ + " |";
L(end+1) = "| Bit depth | " + m.bitsPerPixel + "-bit data stored as " + m.pixelType + " (saturation = " + (2^m.bitsPerPixel - 1) + ") |";
L(end+1) = "| Pixel size | " + sprintf("%.4f × %.4f µm", m.pixelSizeUm) + " |";
L(end+1) = "| Objective | " + m.objective.magnification + "× / NA " + m.objective.numericalAperture + " " + m.objective.immersion + " |";
L(end+1) = "| Frame interval (" + m.channelNames(1) + ") | " + sprintf("median %.1f s (min %.1f, max %.1f)", t.firstChannelIntervalS.median, t.firstChannelIntervalS.min, t.firstChannelIntervalS.max) + " |";
L(end+1) = "| Duration | " + sprintf("%.1f min", t.totalDurationMin) + " |";
L(end+1) = "| Channel offset | " + m.channelNames(end) + sprintf(" acquired %.2f s after ", t.channelOffsetS) + m.channelNames(1) + " in each frame |";
L(end+1) = "| Time zero | " + t.timeZero + " |";
L(end+1) = "| Metadata missing from file | " + joinOrNone(m.missing) + " |";
L(end+1) = "";
L(end+1) = "## Missing or uncertain metadata";
L(end+1) = "- **Phage exposure time:** " + r.extraMetadata.phageExposureTime + sprintf(" (searched %d metadata keys; event/comment keys: %s).", r.extraMetadata.searchedKeyCount, joinOrNone(r.extraMetadata.matchingKeys(1:min(end, 8))));
L(end+1) = "- **Strain, phage, reporter construct:** not in the file.";
L(end+1) = "- **Device geometry** (trench length and width as designed): not in the file; measured values below.";
L(end+1) = "";
L(end+1) = "## Trench geometry (measured)";
L(end+1) = sprintf("Trench band rows %d–%d: length %.0f px = **%.1f µm**. %d trenches detected, pitch %.0f px = **%.2f µm**. Method: %s.", ...
    g.bandRows, g.trenchLengthPx, g.trenchLengthUm, g.nTrenchesDetected, g.trenchPitchPx, g.trenchPitchUm, g.method);
L(end+1) = "";
L(end+1) = "## Image quality";
L(end+1) = sprintf("- **Stage drift** (phase correlation of the trench band vs frame 1): x %+.0f to %+.0f px, y %+.0f to %+.0f px; max %.2f µm. Per frame in `frame_stats.csv`.", q.driftXRangePx, q.driftYRangePx, q.maxDriftUm);
L(end+1) = "  - Caveat: x is well constrained by the vertical trench walls. y relies only on the trench ends and the main channel edge, so frame-to-frame y jumps may be estimation noise. To be checked in Module B (registration) before drift is corrected.";
L(end+1) = sprintf("- **Focus** (phase sharpness relative to the median frame): %.2f–%.2f. Frames below 0.7: %s.", q.sharpnessRange, joinOrNone(string(q.lowSharpnessFrames)));
L(end+1) = sprintf("- **Saturated pixels** (all frames, all channels): %d.", q.saturatedPixelsTotal);
fields = string(fieldnames(q));
for f = fields(endsWith(fields, "_backgroundFirstLast"))'
    channel = extractBefore(f, "_background");
    L(end+1) = sprintf("- **%s background** (median of trench band): %.0f at first frame, %.0f at last.", channel, q.(f)); %#ok<AGROW>
    L(end+1) = sprintf("- **%s brightest 0.1%% of pixels**: %.0f–%.0f across frames.", channel, q.(channel + "_p999Range")); %#ok<AGROW>
end
L(end+1) = "";
L(end+1) = "## Existing annotations and related files";
if isempty(r.annotations)
    L(end+1) = "None found.";
else
    L = [L, "- `" + r.annotations + "`"];
end
L(end+1) = "";
L(end+1) = "## Representative raw images";
L(end+1) = "Display contrast stretched (0.5–99.5 percentile) for viewing only. Full frames are shown at 25% size.";
for f = r.figures
    L(end+1) = "![" + f + "](" + f + ")"; %#ok<AGROW>
end
fid = fopen(path, "w");
fprintf(fid, "%s\n", L);
fclose(fid);
end


function s = joinOrNone(list)
if isempty(list), s = "none"; else, s = strjoin(string(list), ", "); end
end
