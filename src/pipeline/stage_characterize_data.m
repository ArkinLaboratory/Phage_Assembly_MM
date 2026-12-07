function summary = stage_characterize_data(config)
%STAGE_CHARACTERIZE_DATA Pipeline stage "characterize": measure what puncta detection depends on.
%   summary = stage_characterize_data(config)      (needs the "register" stage)
%
%   Measured from the file and the pixels (nothing assumed unless marked ASSUMPTION):
%     image format, resolution, channel identity
%     noise model: variance = gain * mean + offset (camera gain is not in the file metadata)
%     background over time and across the field (illumination non-uniformity)
%     diffuse reporter intensity in cells over time (photobleaching + expression, confounded)
%     saturated pixels, drift (from the register stage)
%     size and brightness of isolated candidate puncta vs the diffraction limit
%   Outputs: cache/characterization.mat (noise model, measured spot sigma; used by later
%   stages); reports/02_characterization/ (report.md, figures, isolated_spots.csv).

arguments
    config struct
end
context = analysis_context(config);
config = context.config; um = context.um;
docFolder = fullfile(context.reportFolder, "02_characterization");
if ~isfolder(docFolder), mkdir(docFolder); end
stacks = context.stacks;
nFrames = numel(stacks(1).frames);
spotFree = config.puncta.synthetic.spot_free_frames;

% --- 1. noise model from the assumed spot-free frames -----------------------------------------
images = {}; masks = {};
for s = stacks
    for k = spotFree
        images{end+1} = double(s.image(:, :, k));                 %#ok<AGROW>
        masks{end+1} = true(size(s.lumenMask));                   %#ok<AGROW>
    end
end
noiseModel = estimate_noise_model(images, masks);
% check: after variance stabilization the noise SD should be ~1 at every brightness
stabilizedCheck = stabilizationCheck(images, noiseModel);

% --- 2. background and diffuse cell intensity over time ----------------------------------------
background = nan(numel(stacks), nFrames);     % PDMS wall pixels (box outside the lumen strip): never a cell
cellLevel = nan(numel(stacks), nFrames);      % median of cell pixels (Otsu on the smoothed crop)
saturated = 0; saturation = 2^context.movieInfo.bitsPerPixel - 1;
for i = 1:numel(stacks)
    for k = 1:nFrames
        image = double(stacks(i).image(:, :, k));
        values = image(stacks(i).lumenMask & ~isnan(image));
        background(i, k) = median(image(wallMask(stacks(i)) & ~isnan(image)));
        smooth = imgaussfilt(fillmissing(image, "constant", median(values)), 3);
        level = graythresh(rescale(smooth(stacks(i).lumenMask)));
        cutoff = min(smooth(stacks(i).lumenMask)) + level * range(smooth(stacks(i).lumenMask));
        inCell = stacks(i).lumenMask & smooth > cutoff;
        if nnz(inCell) > 200, cellLevel(i, k) = median(image(inCell)); end
        saturated = saturated + nnz(image >= saturation);
    end
end

% --- 3. illumination across the field: frame-1 lumen background of EVERY trench ---------------
movie = open_movie(context.moviePath);
cleanup = onCleanup(@() close_movie(movie));
allFrame1 = read_trench_stacks(movie, context.registration, context.trenches, ...
                                     config.channels.reporter, Frames=1, ...
                                     MaskHalfWidthPx=config.puncta.mask_half_width_um / um);
illumination = arrayfun(@(s) median(s.image(wallMask(s) & ~isnan(s.image))), allFrame1);
illuminationX = context.trenches.x_center;

% --- 4. isolated candidate puncta: size and brightness --------------------------------------
% Lenient multiscale LoG (scales from the diffraction limit to 3x) on every frame, then keep
% strong (score >= 8), isolated (no other candidate within 6 sigma) peaks with a good fit.
scalesPx = context.theorySigmaPx * [1 1.5 2 2.5 3];
detect = struct("method", "log_multiscale", "sigmaPx", scalesPx, "backgroundSigmaPx", NaN, ...
                "threshold", 4, "minSeparationPx", 2, "noiseModel", noiseModel);
candidates = table();
for i = 1:numel(stacks)
    for k = 1:nFrames
        image = double(stacks(i).image(:, :, k));
        spots = detect_puncta(image, stacks(i).lumenMask, detect);
        if isempty(spots), continue, end
        separation = squareform(pdist([spots.row spots.col]));
        separation(1:size(separation, 1) + 1:end) = inf;
        isolated = min(separation, [], 2) >= 6 * context.theorySigmaPx * 2;
        strong = spots(spots.score >= 8 & isolated, :);
        if isempty(strong), continue, end
        measured = measure_puncta(image, strong, 2 * context.theorySigmaPx, noiseModel, ...
                                        WindowSigmas=4, SigmaRange=[0.3 5]);
        measured.trench_id = repmat(stacks(i).trench_id, height(measured), 1);
        measured.frame = repmat(stacks(i).frames(k), height(measured), 1);
        candidates = [candidates; measured];                         %#ok<AGROW>
    end
end
good = candidates(candidates.fit_ok, :);
sigmaUm = good.fit_sigma * um;

% --- save + report ------------------------------------------------------------------------------
summary = struct("noiseModel", noiseModel, "stabilizedCheck", stabilizedCheck, ...
    "theorySigmaUm", context.theorySigmaUm, "measuredSigmaUm", median(sigmaUm), ...
    "measuredSigmaIqrUm", prctile(sigmaUm, [25 75]), "nIsolatedSpots", height(good), ...
    "background", background, "cellLevel", cellLevel, "saturatedPixels", saturated, ...
    "illumination", illumination, "illuminationX", illuminationX, "candidates", candidates, ...
    "created", string(datetime("now")), "config", config.puncta);
save(fullfile(context.cacheFolder, "characterization.mat"), "-struct", "summary");
writetable(good, fullfile(docFolder, "isolated_spots.csv"));
writeFigures(summary, context, docFolder, good);
writeReport(summary, context, docFolder, good);
fprintf("Report: %s\n", fullfile(docFolder, "report.md"));
end


%% ===================================================================== helpers
function mask = wallMask(stack)
% Columns of the trench box outside the lumen strip, between mouth and closed end: PDMS wall.
lumenColumns = any(stack.lumenMask, 1);
lumenRows = any(stack.lumenMask, 2);
mask = false(size(stack.lumenMask));
mask(lumenRows, ~lumenColumns) = true;
end


function check = stabilizationCheck(images, noiseModel)
% Noise SD of the stabilized image per intensity bin (should be ~1 everywhere).
means = []; diffs = [];
for k = 1:numel(images)
    z = stabilize_variance(images{k}, noiseModel);
    raw = imgaussfilt(images{k}, 3);
    d = z(2:end, :) - z(1:end-1, :);
    m = (raw(2:end, :) + raw(1:end-1, :)) / 2;
    ok = ~isnan(d);
    means = [means; m(ok)]; diffs = [diffs; d(ok)];                 %#ok<AGROW>
end
edges = prctile(means, linspace(1, 99, 11));
check = table('Size', [numel(edges) - 1, 2], 'VariableTypes', ["double", "double"], ...
              'VariableNames', ["mean_counts", "stabilized_sd"]);
for b = 1:numel(edges) - 1
    in = means >= edges(b) & means < edges(b + 1);
    check.mean_counts(b) = median(means(in));
    check.stabilized_sd(b) = 1.4826 * mad(diffs(in), 1) / sqrt(2);
end
end


function writeFigures(summary, context, docFolder, good)
um = context.um;
times = (context.stacks(1).frames - 1) * median(diff(context.movieInfo.frameTimesS(:, 1))) / 60;
f = figure("Visible", "off", "Position", [0 0 1500 900]); theme(f, "light");
tiledlayout(f, 2, 3, "TileSpacing", "compact");

nexttile; nm = summary.noiseModel;
plot(nm.binMean, nm.binVariance, "o"); hold on
plot(nm.binMean, nm.offset + nm.gain * nm.binMean, "-");
xlabel("local mean (counts)"); ylabel("noise variance (counts^2)");
title(sprintf("Noise model: var = %.2f x mean %+.0f  (R^2 %.3f)", nm.gain, nm.offset, nm.rSquared));

nexttile;
plot(summary.stabilizedCheck.mean_counts, summary.stabilizedCheck.stabilized_sd, "o-");
yline(1, "--"); ylim([0 2]);
xlabel("local mean (counts)"); ylabel("noise SD after stabilization"); title("Variance stabilization check");

nexttile;
plot(summary.illuminationX * um, summary.illumination, ".-");
xlabel("trench position x (µm)"); ylabel("background (counts)"); title("Background across the field, frame 1");

nexttile;
plot(times, summary.background', "Color", [0.7 0.7 0.7]); hold on
plot(times, median(summary.background, 1), "k", "LineWidth", 2);
xlabel("time (min)"); ylabel("counts"); title("Background (PDMS walls) over time");

nexttile;
plot(times, summary.cellLevel', "Color", [0.7 0.7 0.7]); hold on
plot(times, median(summary.cellLevel, 1, "omitnan"), "k", "LineWidth", 2);
xlabel("time (min)"); ylabel("counts"); title("Median reporter inside cells (bleaching + expression)");

nexttile;
histogram(good.fit_sigma * um * 1000, 30); hold on
xline(context.theorySigmaUm * 1000, "r--", "diffraction limit", "LabelVerticalAlignment", "middle");
xlabel("fitted spot sigma (nm)"); ylabel("isolated spots"); title(sprintf("Spot size (n = %d)", height(good)));
exportgraphics(f, fullfile(docFolder, "characterization.png"), "Resolution", 110);
close(f);

f = figure("Visible", "off", "Position", [0 0 1000 400]); theme(f, "light");
tiledlayout(f, 1, 2);
nexttile; histogram(log10(good.fit_integrated), 30); xlabel("log10 integrated spot intensity (counts)"); ylabel("spots");
title("Spot brightness (isolated, good fit)");
nexttile; histogram(good.snr, 30); xlabel("SNR (peak above local background / noise SD)"); ylabel("spots");
title("Spot SNR");
exportgraphics(f, fullfile(docFolder, "spot_brightness.png"), "Resolution", 110);
close(f);
end


function text = sizeSentence(ratio)
% Interpretation of measured spot size vs the diffraction limit (stated only when clear).
if ratio > 1.3
    text = sprintf("- Candidate puncta are %.1fx wider than a point source: extended assemblies and/or slightly out of focus. Detector sizes are tuned on the measured size, not the theoretical one.", ratio);
elseif ratio < 0.8
    text = sprintf("- Candidate puncta appear %.1fx NARROWER than the diffraction limit, which is physically implausible: check the pixel size, objective NA and emission wavelength in the metadata.", ratio);
else
    text = sprintf("- Candidate puncta are close to diffraction-limited (%.1fx the theoretical width).", ratio);
end
end


function writeReport(summary, context, docFolder, good)
m = context.movieInfo; um = context.um; nm = summary.noiseModel;
reporterIndex = find(m.channelNames == context.config.channels.reporter, 1);
times = context.stacks(1).frames;
lines = [
"# Data characterization (" + context.movieName + ")"
"Generated " + string(datetime("now", "Format", "yyyy-MM-dd HH:mm")) + " by `src/pipeline/stage_characterize_data.m`."
"Everything here is **measured** from the file or the pixels; nothing is assumed unless marked ASSUMPTION."
""
"## Format and resolution (from the file)"
"| | |"
"|---|---|"
sprintf("| Image | %d x %d px, %d frames, %d channels (%s) |", m.sizeX, m.sizeY, m.nFrames, m.nChannels, strjoin(m.channelNames, ", "))
sprintf("| Bit depth | %d-bit (%s); saturation at %d counts |", m.bitsPerPixel, m.pixelType, 2^m.bitsPerPixel - 1)
sprintf("| Pixel size | %.4f µm |", um)
sprintf("| Frame interval | %.1f s (median) |", median(diff(m.frameTimesS(:, 1))))
sprintf("| Reporter channel | %s, emission %.0f nm (file) |", context.config.channels.reporter, m.emissionWavelengthNm(reporterIndex))
sprintf("| Objective | %gx / NA %.2f %s |", m.objective.magnification, m.objective.numericalAperture, m.objective.immersion)
sprintf("| Diffraction-limited spot | sigma = 0.21 x %.0f nm / %.2f = **%.0f nm = %.2f px** |", context.emissionNm, m.objective.numericalAperture, context.theorySigmaUm * 1000, context.theorySigmaPx)
""
"## Noise"
sprintf("- Model `variance = gain x mean + offset`: **gain = %.2f counts per photo-electron**, offset = %.0f counts^2 (fit R^2 = %.3f, %d intensity bins).", nm.gain, nm.offset, nm.rSquared, numel(nm.binMean))
"- Camera gain is NOT in the file metadata, so it is measured from the data (vertical neighbour differences in the assumed spot-free frames). The camera's noise filter was off (file metadata), so the pixel noise is not smoothed by the camera."
sprintf("- After variance stabilization the noise SD is %.2f-%.2f across the intensity range (target 1.0), so thresholds in noise units mean the same in gaps and in bright cells.", min(summary.stabilizedCheck.stabilized_sd), max(summary.stabilizedCheck.stabilized_sd))
""
"## Background, illumination, bleaching, saturation, drift"
sprintf("- Background (median of the PDMS wall pixels beside each trench, median over reporter trenches): %.0f counts at frame %d, %.0f at frame %d.", median(summary.background(:, 1)), times(1), median(summary.background(:, end)), times(end))
sprintf("- Across the field (frame 1, all %d trenches): background %.0f-%.0f counts (%.0f%% variation; walls next to bright cells also pick up out-of-focus glow).", numel(summary.illumination), min(summary.illumination), max(summary.illumination), 100 * range(summary.illumination) / median(summary.illumination))
sprintf("- Median reporter inside cells: %.0f counts at frame %d, %.0f at frame %d (median over trenches with a cell). This mixes photobleaching with expression, growth, infection and cells leaving, so it is NOT a bleaching rate; judge the trend from the per-trench curves in the figure (sudden steps = cells lysing or leaving).", median(summary.cellLevel(:, 1), "omitnan"), times(1), median(summary.cellLevel(:, end), "omitnan"), times(end))
sprintf("- Saturated pixels in the reporter trenches, all frames: **%d**.", summary.saturatedPixels)
sprintf("- Drift: corrected by the register stage (x %.1f to %.1f px, y %.1f to %.1f px); spot crops follow it without interpolation.", min(context.registration.drift.dx), max(context.registration.drift.dx), min(context.registration.drift.dy), max(context.registration.drift.dy))
""
"## Spot size and brightness (isolated candidate puncta)"
sprintf("- %d isolated strong candidates (multiscale LoG, score >= 8, no neighbour within %.1f px, good Gaussian fit) from all reporter trenches and frames.", height(good), 12 * context.theorySigmaPx)
sprintf("- Fitted sigma: median **%.0f nm** (IQR %.0f-%.0f nm) = **%.1f x the diffraction limit** (%.0f nm).", summary.measuredSigmaUm * 1000, summary.measuredSigmaIqrUm * 1000, summary.measuredSigmaUm / context.theorySigmaUm, context.theorySigmaUm * 1000)
sizeSentence(summary.measuredSigmaUm / context.theorySigmaUm)
sprintf("- Brightness: integrated intensity median %.0f counts (IQR %.0f-%.0f); SNR median %.1f (IQR %.1f-%.1f).", median(good.fit_integrated), prctile(good.fit_integrated, 25), prctile(good.fit_integrated, 75), median(good.snr), prctile(good.snr, 25), prctile(good.snr, 75))
"- Caveat: candidates are whatever the detector found, not human-verified puncta; this describes spot-like features in the data."
""
"## Not available"
"- This stage describes one movie; differences between recordings need each movie analysed and compared."
"- Negative control: the pipeline has no input for a no-phage control movie. ASSUMPTION used instead: frames " + strjoin(string(context.config.puncta.synthetic.spot_free_frames), ", ") + " of the reporter trenches are spot-free (config puncta.synthetic.spot_free_frames; check visually)."
""
"![characterization](characterization.png)"
"![brightness](spot_brightness.png)"
];
writelines(lines, fullfile(docFolder, "report.md"));
end
