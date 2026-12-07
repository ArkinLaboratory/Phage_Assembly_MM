function evaluation = evaluate_registration_methods(config)
%EVALUATE_REGISTRATION_METHODS Compare drift-estimation methods and measure residual error.
%   evaluation = evaluate_registration_methods(config)        (config from load_config)
%   Part of run_validation; not needed for a normal analysis.
%
%   Three methods (see estimate_drift) are run on every frame against the reference frame.
%   Evidence used to choose between them:
%     1. Known shifts: frame 1 shifted by known sub-pixel amounts; how well does each method
%        recover them? (the only test with a true answer)
%     2. Agreement between methods on the real frames, and with DeLTA's own drift estimate
%        (reference export, if configured) as an outside reference.
%     3. Residual error: after correcting with each method, re-measure the drift on the
%        corrected frames, and track one trench wall (x) and the trench mouth (y) over time.
%
%   Writes to <output_folder>/<movie>/reports/validation_registration/:
%     drift_by_method.csv, known_shift_test.csv, residuals.csv, drift_by_strip.csv, report.md, *.png

arguments
    config struct
end
moviePath = project_path(config.paths.input_movie);
[~, movieName] = fileparts(moviePath);
outFolder = output_folder(config, movieName, "reports", "validation_registration");
movie = open_movie(moviePath);
cleanup = onCleanup(@() close_movie(movie));
um = movie.pixelSizeUm(1);
maxShift = round(config.registration.max_shift_um / um);
window = round(config.registration.end_window_um / um);
structure = config.channels.structure;
methods = ["profile", "phasecorr", "normxcorr"];

% --- read only the rows needed: trench band plus search margins -----------------------------
fullFirst = read_plane(movie, config.registration.reference_frame, structure);
band = find_trench_band(fullFirst, config.trenches.band_threshold);
margin = maxShift + window + 5;
rows = max(1, band(1) - margin):min(movie.sizeY, band(2) + margin);
localBand = band - rows(1) + 1;
frames = zeros(numel(rows), movie.sizeX, movie.nFrames);
for t = 1:movie.nFrames
    frames(:, :, t) = read_plane(movie, t, structure, Rows=rows);
end
reference = frames(:, :, config.registration.reference_frame);

% --- 1. known shifts ----------------------------------------------------------------------
rng(1);
known = [round(-maxShift/2 + maxShift * rand(12, 2), 2); 0 0];
knownRows = table();
for k = 1:height(known)
    shifted = imtranslate(reference, known(k, :), "linear", "FillValues", median(reference(:)));
    for m = methods
        estimate = estimate_drift(reference, shifted, localBand, m, maxShift, window);
        knownRows = [knownRows; table(m, known(k,1), known(k,2), estimate(1), estimate(2), ...
            'VariableNames', ["method", "trueDx", "trueDy", "dx", "dy"])]; %#ok<AGROW>
    end
end
knownRows.errorDx = knownRows.dx - knownRows.trueDx;
knownRows.errorDy = knownRows.dy - knownRows.trueDy;
writetable(knownRows, fullfile(outFolder, "known_shift_test.csv"));

% --- 2. real frames: every method -----------------------------------------------------------
drift = table();
for t = 1:movie.nFrames
    for m = methods
        d = estimate_drift(reference, frames(:, :, t), localBand, m, maxShift, window);
        drift = [drift; table(t, m, d(1), d(2), 'VariableNames', ["frame", "method", "dx", "dy"])]; %#ok<AGROW>
    end
end
delta = deltaDrift(config, movieName);
if ~isempty(delta)
    drift = [drift; table((1:height(delta))', repmat("delta_export", height(delta), 1), delta(:,1), delta(:,2), ...
        'VariableNames', ["frame", "method", "dx", "dy"])];
end
writetable(drift, fullfile(outFolder, "drift_by_method.csv"));

% --- 3. residual after correction -------------------------------------------------------------
[referenceWall, referenceMouth] = landmarks(reference, localBand, NaN, NaN);
residuals = table();
for m = methods
    d = drift(drift.method == m, :);
    for t = 1:movie.nFrames
        corrected = imtranslate(frames(:, :, t), -[d.dx(t), d.dy(t)], "linear", "FillValues", median(reference(:)));
        reDx = estimate_drift(reference, corrected, localBand, "profile", maxShift, window);
        reNx = estimate_drift(reference, corrected, localBand, "normxcorr", maxShift, window);
        [wallX, mouthY] = landmarks(corrected, localBand, referenceWall, referenceMouth);
        residuals = [residuals; table(m, t, reDx(1), reDx(2), reNx(1), reNx(2), wallX, mouthY, ...
            'VariableNames', ["method", "frame", "residualDxProfile", "residualDyProfile", ...
                              "residualDxNormxcorr", "residualDyNormxcorr", "wallX", "mouthY"])]; %#ok<AGROW>
    end
end
writetable(residuals, fullfile(outFolder, "residuals.csv"));

% --- 4. is one shift per frame enough? drift in 4 vertical strips across the image ---------
strips = rigidityCheck(reference, frames, localBand, maxShift, window);
writetable(strips, fullfile(outFolder, "drift_by_strip.csv"));

evaluation = summarize(knownRows, drift, residuals, methods, um);
e = evaluation;
e.strips = strips;
evaluation = e;
plotDrift(drift, um, outFolder);
writeReport(evaluation, fullfile(outFolder, "report.md"), movieName, maxShift, window, um);
fprintf("Registration evaluation: %s\n", fullfile(outFolder, "report.md"));
end


%% ===================================================================== helpers
function drift = deltaDrift(config, movieName)
% DeLTA's own per-frame XY drift (reference export), if configured. DeLTA's sign convention is
% not documented in the file; it is reported as stored and compared up to sign.
drift = [];
pattern = reference_path(config, "delta_export_pattern", movieName);
files = struct("folder", {}, "name", {});
if pattern ~= "", files = dir(pattern); end
for f = files'
    content = load(fullfile(f.folder, f.name), "proc", "czifile");
    if contains(string(content.czifile), movieName)
        drift = double(content.proc.XYdrift);
        return
    end
end
end


function strips = rigidityCheck(reference, frames, band, maxShift, window)
% Drift measured separately in 4 strips (left to right). If the device only translates,
% all strips give the same drift; a spread growing with distance would mean rotation/scaling.
nColumns = size(reference, 2);
edges = round(linspace(1, nColumns + 1, 5));
strips = table();
for t = 1:size(frames, 3)
    row = table(t, 'VariableNames', "frame");
    for k = 1:4
        cols = edges(k):edges(k+1) - 1;
        d = estimate_drift(reference(:, cols), frames(:, cols, t), band, "profile", maxShift, window);
        row.("dx_strip" + k) = d(1);
        row.("dy_strip" + k) = d(2);
    end
    strips = [strips; row]; %#ok<AGROW>
end
end


function [wallX, mouthY] = landmarks(image, band, nearWall, nearMouth)
% Independent check: position of ONE trench wall (column-profile peak) and of the trench
% mouth (row-profile gradient peak), sub-pixel. With nearWall/nearMouth = NaN the wall nearest
% the image centre and the strongest mouth edge are chosen (reference frame); otherwise the
% peak within 20 px of the reference position is followed, so the same wall is tracked.
columnProfile = mean(image(band(1):band(2), :), 1);
columnProfile = columnProfile - movmedian(columnProfile, 301);
if isnan(nearWall), nearWall = numel(columnProfile) / 2; end
search = round(nearWall) + (-20:20);
[~, x] = max(columnProfile(search));
x = search(x);
wallX = x + subpixel(columnProfile, x);

rowGradient = abs(gradient(mean(image, 2)'));
if isnan(nearMouth), nearMouth = band(1); end
search = max(2, round(nearMouth) - 20):min(numel(rowGradient) - 1, round(nearMouth) + 20);
[~, y] = max(rowGradient(search));
y = search(y);
mouthY = y + subpixel(rowGradient, y);
end


function offset = subpixel(values, k)
if k <= 1 || k >= numel(values), offset = 0; return, end
d = values(k-1) - 2*values(k) + values(k+1);
if d == 0, offset = 0; else, offset = 0.5 * (values(k-1) - values(k+1)) / d; end
end


function e = summarize(known, drift, residuals, methods, um)
e = struct();
for m = methods
    k = known(known.method == m, :);
    r = residuals(residuals.method == m, :);
    e.(m).knownRmsErrorPx = [rms(k.errorDx), rms(k.errorDy)];
    e.(m).knownMaxErrorPx = [max(abs(k.errorDx)), max(abs(k.errorDy))];
    e.(m).residualRmsPx = [rms(r.residualDxNormxcorr), rms(r.residualDyNormxcorr)];
    e.(m).wallXStdPx = std(r.wallX);
    e.(m).mouthYStdPx = std(r.mouthY);
    d = drift(drift.method == m, :);
    e.(m).driftRangePx = [min(d.dx) max(d.dx) min(d.dy) max(d.dy)];
    e.(m).frameToFrameYStepPx = median(abs(diff(d.dy)));
end
e.agreement = table();
for i = 1:numel(methods)
    for j = i+1:numel(methods)
        a = drift(drift.method == methods(i), :);
        b = drift(drift.method == methods(j), :);
        e.agreement = [e.agreement; table(methods(i) + " vs " + methods(j), rms(a.dx - b.dx), rms(a.dy - b.dy), ...
            'VariableNames', ["pair", "rmsDifferenceDxPx", "rmsDifferenceDyPx"])];
    end
end
if any(drift.method == "delta_export")
    delta = drift(drift.method == "delta_export", :);
    for m = methods
        a = drift(drift.method == m, :);
        n = min(height(a), height(delta));
        bestX = min(rms(a.dx(1:n) - delta.dx(1:n)), rms(a.dx(1:n) + delta.dx(1:n)));
        bestY = min(rms(a.dy(1:n) - delta.dy(1:n)), rms(a.dy(1:n) + delta.dy(1:n)));
        e.agreement = [e.agreement; table(m + " vs DeLTA (best sign)", bestX, bestY, ...
            'VariableNames', ["pair", "rmsDifferenceDxPx", "rmsDifferenceDyPx"])]; %#ok<AGROW>
    end
end
e.pixelUm = um;
end


function plotDrift(drift, um, outFolder)
figure("Visible", "off", "Position", [0 0 900 500]);
names = unique(drift.method, "stable");
for axisIndex = 1:2
    subplot(2, 1, axisIndex); hold on
    for m = names'
        d = drift(drift.method == m, :);
        if axisIndex == 1, y = d.dx; else, y = d.dy; end
        plot(d.frame, y, "-o", "MarkerSize", 3, "DisplayName", m);
    end
    labels = ["dx (px)", "dy (px)"];
    ylabel(labels(axisIndex));
    grid on
end
xlabel("frame");
legend("Location", "bestoutside");
sgtitle(sprintf("Drift relative to frame 1 (1 px = %.3f µm)", um));
exportgraphics(gcf, fullfile(outFolder, "drift_by_method.png"), "Resolution", 120);
close(gcf);
end


function writeReport(e, path, movieName, maxShift, window, um)
L = "# Registration evaluation: " + movieName;
L(end+1) = "Generated by `src/validation/evaluate_registration_methods.m`. Search range ±" + maxShift + " px; end window ±" + window + sprintf(" px; 1 px = %.4f µm.", um);
L(end+1) = "";
L(end+1) = "## 1. Known shifts (true answer known): error in px";
L(end+1) = "| method | RMS error x | RMS error y | max error x | max error y |";
L(end+1) = "|---|---|---|---|---|";
for m = ["profile", "phasecorr", "normxcorr"]
    L(end+1) = sprintf("| %s | %.2f | %.2f | %.2f | %.2f |", m, e.(m).knownRmsErrorPx, e.(m).knownMaxErrorPx); %#ok<AGROW>
end
L(end+1) = "";
L(end+1) = "## 2. Real frames";
L(end+1) = "| method | dx range (px) | dy range (px) | median frame-to-frame y step (px) |";
L(end+1) = "|---|---|---|---|";
for m = ["profile", "phasecorr", "normxcorr"]
    L(end+1) = sprintf("| %s | %.1f to %.1f | %.1f to %.1f | %.2f |", m, e.(m).driftRangePx, e.(m).frameToFrameYStepPx); %#ok<AGROW>
end
L(end+1) = "";
L(end+1) = "Agreement (RMS difference over frames, px):";
L(end+1) = "| pair | x | y |";
L(end+1) = "|---|---|---|";
for i = 1:height(e.agreement)
    L(end+1) = sprintf("| %s | %.2f | %.2f |", e.agreement.pair(i), e.agreement.rmsDifferenceDxPx(i), e.agreement.rmsDifferenceDyPx(i)); %#ok<AGROW>
end
L(end+1) = "";
L(end+1) = "![drift](drift_by_method.png)";
L(end+1) = "";
L(end+1) = "## 3. Residual after correcting with each method (px)";
L(end+1) = "Re-measured with normxcorr on the corrected frames, plus the frame-to-frame spread of one trench wall (x) and the trench mouth (y). Smaller = steadier.";
L(end+1) = "| corrected with | residual RMS x | residual RMS y | wall x std | mouth y std |";
L(end+1) = "|---|---|---|---|---|";
for m = ["profile", "phasecorr", "normxcorr"]
    L(end+1) = sprintf("| %s | %.2f | %.2f | %.2f | %.2f |", m, e.(m).residualRmsPx, e.(m).wallXStdPx, e.(m).mouthYStdPx); %#ok<AGROW>
end
L(end+1) = "";
L(end+1) = "## 4. Is one shift per frame enough? Drift in 4 strips, left to right";
s = e.strips;
dxStrips = [s.dx_strip1 s.dx_strip2 s.dx_strip3 s.dx_strip4];
dyStrips = [s.dy_strip1 s.dy_strip2 s.dy_strip3 s.dy_strip4];
dxSpread = max(dxStrips, [], 2) - min(dxStrips, [], 2);
dySpread = max(dyStrips, [], 2) - min(dyStrips, [], 2);
L(end+1) = sprintf("Spread between strips (max - min, per frame): x median %.2f px, max %.2f px; y median %.2f px, max %.2f px.", ...
    median(dxSpread), max(dxSpread), median(dySpread), max(dySpread));
leftRightDy = s.dy_strip4 - s.dy_strip1;
L(end+1) = sprintf("Right-minus-left y drift (a rotation would make this vary with time): %.2f to %.2f px, i.e. up to %.3f degrees over the image width.", ...
    min(leftRightDy), max(leftRightDy), atand(max(abs(leftRightDy)) / (0.75 * 4096)));
fid = fopen(path, "w"); fprintf(fid, "%s\n", L); fclose(fid);
end
