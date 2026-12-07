function results = stage_benchmark_detectors(config)
%STAGE_BENCHMARK_DETECTORS Pipeline stage "benchmark": synthetic truth, parameter search, test.
%   results = stage_benchmark_detectors(config)    (needs "register" and "characterize")
%
%   1. Synthetic data (exact ground truth): puncta with known position, size and brightness
%      are injected, with photon noise, into REAL frames assumed to be spot-free (config
%      puncta.synthetic.spot_free_frames), and into 'model' backgrounds (smoothed frame +
%      simulated noise, spot-free by construction). Conditions: SNR range, sizes from the
%      diffraction limit to ~3x, close pairs (overlap), spots at the cell edge, illumination
%      gradient. CALIBRATION = alternate reporter trenches (1st, 3rd, ...) with one seed;
%      TEST = the other trenches with another seed. Never mixed.
%   2. Parameter search on CALIBRATION (real backgrounds): for every detector, spot sigma x
%      minimum separation x threshold. Pick the highest F1 among settings whose detection rate
%      in the calibration spot-free frames is below the configured cap.
%   3. Evaluate the picked settings once on TEST: precision, recall, F1, false positives,
%      localization error, counting error; recall per SNR and condition; automatic (elbow)
%      thresholds; detections in the untouched spot-free test frames.
%   4. check_spot_free_frames: where the tuned detectors still fire in the spot-free frames.
%
%   Outputs: cache/tuned_parameters.json (read by the "detect" stage);
%            reports/03_benchmark/ (report.md, figures, benchmark_*.csv).
%   These are SIMULATED results: they show how well each detector recovers spots of known
%   shape in this noise, not that it finds biological puncta correctly.

arguments
    config struct
end
context = analysis_context(config);
characterization = load(fullfile(context.cacheFolder, "characterization.mat"));
puncta = context.config.puncta; S = puncta.synthetic; um = context.um;
docFolder = fullfile(context.reportFolder, "03_benchmark");
if ~isfolder(docFolder), mkdir(docFolder); end
measuredSigmaUm = characterization.measuredSigmaUm;
methods = ["matched", "ncc", "log", "log_multiscale", "dog", "localbg"];
grid = puncta.parameter_grid;
thresholds = grid.thresholds(1):grid.thresholds(3):grid.thresholds(2);
matchPx = S.match_distance_um / um;

% --- 1. synthetic datasets -----------------------------------------------------------------
calibrationStacks = context.stacks(1:2:end);
testStacks = context.stacks(2:2:end);
data.calibration = makeDataset(calibrationStacks, S, S.seed, "real", characterization.noiseModel, um);
data.test = makeDataset(testStacks, S, S.seed + 1, "real", characterization.noiseModel, um);
data.testModel = makeDataset(testStacks, S, S.seed + 2, "model", characterization.noiseModel, um);
fprintf("synthetic images: calibration %d (%d spots), test %d (%d spots)\n", ...
        numel(data.calibration), sum(arrayfun(@(d) height(d.truth), data.calibration)), ...
        numel(data.test), sum(arrayfun(@(d) height(d.truth), data.test)));

% untouched assumed spot-free frames (stand-in negative control), split like the synthetic data
spotFreeCalibration = makeDataset(calibrationStacks, S, 0, "none", [], um);
spotFreeTest = makeDataset(testStacks, S, 0, "none", [], um);

% --- 2. parameter search on calibration ----------------------------------------------------
search = table();
for method = methods
    for factor = grid.sigma_factors(:)'
        for separationUm = grid.min_separation_um(:)'
            settings = detection_settings(context, characterization, method, factor * measuredSigmaUm, ...
                                      separationUm, thresholds(1));
            counts = evaluateAllThresholds(data.calibration, settings, thresholds, matchPx);
            counts.spot_free_per_100um2 = spotFreeRate(spotFreeCalibration, settings, thresholds, um);
            counts.method = repmat(method, height(counts), 1);
            counts.sigma_um = repmat(factor * measuredSigmaUm, height(counts), 1);
            counts.min_separation_um = repmat(separationUm, height(counts), 1);
            search = [search; counts];                                    %#ok<AGROW>
        end
    end
    fprintf("searched %s\n", method);
end
search = movevars(search, ["method", "sigma_um", "min_separation_um"], "Before", 1);
writetable(search, fullfile(docFolder, "benchmark_calibration_search.csv"));

selected = table();
for method = methods
    rows = search(search.method == method, :);
    allowed = rows.spot_free_per_100um2 <= grid.max_false_per_100um2_cell;
    if any(allowed)
        rows = rows(allowed, :);
    else                                     % nothing meets the cap: least false detections
        rows = rows(rows.spot_free_per_100um2 == min(rows.spot_free_per_100um2), :);
    end
    best = max(rows.f1);
    rows = rows(rows.f1 >= best - 1e-9, :);
    rows = sortrows(rows, "threshold", "descend");                 % tie: the stricter threshold
    selected = [selected; rows(1, :)];                                    %#ok<AGROW>
end

% --- 3. held-out evaluation ----------------------------------------------------------------
evaluation = table(); perSpot = table(); curves = table(); elbow = table(); negative = table();
for i = 1:height(selected)
    s = selected(i, :);
    settings = detection_settings(context, characterization, s.method, s.sigma_um, s.min_separation_um, s.threshold);
    for split = ["test", "testModel"]
        [metrics, spots] = evaluateDataset(data.(split), settings, matchPx, true);
        metrics.method = s.method; metrics.split = split;
        evaluation = [evaluation; struct2table(metrics, "AsArray", true)];  %#ok<AGROW>
        if split == "test"
            spots.method = repmat(s.method, height(spots), 1);
            perSpot = [perSpot; spots];                                   %#ok<AGROW>
        end
    end
    % threshold sensitivity on test (same sigma and separation)
    lowSettings = settings; lowSettings.threshold = thresholds(1);
    curve = evaluateAllThresholds(data.test, lowSettings, thresholds, matchPx);
    curve.method = repmat(s.method, height(curve), 1);
    curves = [curves; curve];                                             %#ok<AGROW>
    % automatic per-image (elbow) threshold
    elbowMetrics = evaluateElbow(data.test, lowSettings, thresholds, matchPx);
    elbowMetrics.method = s.method;
    elbow = [elbow; struct2table(elbowMetrics, "AsArray", true)];         %#ok<AGROW>
    % untouched assumed spot-free TEST frames: every detection is a false positive IF the assumption holds
    nDetections = arrayfun(@(d) height(detect_puncta(d.image, d.mask, settings)), spotFreeTest);
    areaUm2 = arrayfun(@(d) nnz(d.cellMask) * um^2, spotFreeTest);
    negative = [negative; table(s.method, numel(spotFreeTest), sum(nDetections), mean(nDetections), ...
                sum(nDetections) / sum(areaUm2) * 100, ...
                'VariableNames', ["method", "images", "detections", "per_image", "per_100um2_cell"])]; %#ok<AGROW>
end
evaluation = movevars(evaluation, ["method", "split"], "Before", 1);

% --- save ------------------------------------------------------------------------------------
tuned = struct();
for i = 1:height(selected)
    tuned.(selected.method(i)) = struct("sigma_um", selected.sigma_um(i), ...
        "min_separation_um", selected.min_separation_um(i), "threshold", selected.threshold(i), ...
        "calibration_f1", selected.f1(i));
end
tuned.x_source = "stage_benchmark_detectors, calibration split, max F1; measured spot sigma " + ...
                 sprintf("%.3f um", measuredSigmaUm) + "; created " + string(datetime("now"));
writelines(jsonencode(tuned, "PrettyPrint", true), fullfile(context.cacheFolder, "tuned_parameters.json"));
writetable(selected, fullfile(docFolder, "benchmark_selected.csv"));
writetable(evaluation, fullfile(docFolder, "benchmark_test.csv"));
writetable(perSpot, fullfile(docFolder, "benchmark_test_spots.csv"));
writetable(curves, fullfile(docFolder, "benchmark_test_threshold_curves.csv"));
writetable(elbow, fullfile(docFolder, "benchmark_test_elbow.csv"));
writetable(negative, fullfile(docFolder, "benchmark_spot_free_frames.csv"));
truthAll = vertcat(data.test.truth);
writetable(truthAll, fullfile(docFolder, "benchmark_test_truth.csv"));
results = struct("selected", selected, "evaluation", evaluation, "elbow", elbow, ...
                 "negative", negative, "search", search, "curves", curves, "perSpot", perSpot);
writeFigures(results, data, context, docFolder, characterization);
writeReport(results, data, context, docFolder, characterization);
fprintf("Report: %s\n", fullfile(docFolder, "report.md"));
check_spot_free_frames(config);
end


%% ================================================================== synthetic data
function dataset = makeDataset(stacks, S, seed, kind, noiseModel, um)
% kind: "real" (inject into the frame), "model" (inject into smoothed frame + simulated noise),
%       "none" (the untouched frame, no spots: stand-in negative control)
stream = RandStream("mt19937ar", "Seed", seed);
dataset = struct("image", {}, "mask", {}, "cellMask", {}, "truth", {}, "trench", {}, "frame", {}, "gradient", {});
sigmaRangePx = S.sigma_range_um / um;
for s = stacks
    for k = S.spot_free_frames(:)'
        background = double(s.image(:, :, k));
        valid = s.lumenMask & ~isnan(background);
        filled = background; filled(~valid) = median(background(valid));
        smooth = imgaussfilt(filled, 3);
        cellMask = placementRegion(smooth, s.lumenMask);
        if nnz(cellMask) < 500, continue, end                 % no cell in this frame
        item = struct("image", background, "mask", valid, "cellMask", cellMask, ...
                      "truth", emptyTruth(), "trench", s.trench_id, "frame", k, "gradient", false);
        if kind ~= "none"
            if kind == "model"
                base = imgaussfilt(filled, 2);
                noiseSd = sqrt(max(noiseModel.gain * base + noiseModel.offset, 1));
                background = base + noiseSd .* randn(stream, size(base));
                background(~valid) = NaN;
            end
            truth = placeSpots(cellMask, smooth, S, sigmaRangePx, noiseModel, stream);
            truth.trench = repmat(s.trench_id, height(truth), 1);
            truth.frame = repmat(k, height(truth), 1);
            image = inject_synthetic_puncta(fillmissing(background, "constant", 0), truth, noiseModel, stream);
            image(~valid) = NaN;
            if rand(stream) < 0.5                                  % illumination gradient
                ramp = linspace(1 - S.illumination_gradient / 2, 1 + S.illumination_gradient / 2, size(image, 1))';
                image = image .* ramp;
                item.gradient = true;
            end
            truth.gradient = repmat(item.gradient, height(truth), 1);
            item.image = image; item.truth = truth;
        end
        dataset(end+1) = item;                                                %#ok<AGROW>
    end
end
end


function cellMask = placementRegion(smooth, lumenMask)
% Where synthetic spots may be placed: smoothed YFP above the Otsu level (eroded 1 px). Only
% frames with a cell (>= 500 px) are used, so the empty-trench case of find_cell_region cannot occur.
values = smooth(lumenMask);
level = graythresh(rescale(values));
cellMask = lumenMask & smooth > min(values) + level * range(values);
cellMask = imerode(cellMask, strel("disk", 1));
end


function truth = emptyTruth()
truth = table('Size', [0 7], 'VariableTypes', ["double", "double", "double", "double", "double", "string", "double"], ...
              'VariableNames', ["row", "col", "amplitude", "sigma", "snr", "condition", "group"]);
end


function truth = placeSpots(cellMask, smooth, S, sigmaRangePx, noiseModel, stream)
% Random spots inside the cell: isolated, close pairs, and spots near the cell edge.
distanceInside = bwdist(~cellMask);
interior = find(distanceInside > 3);
edge = find(distanceInside >= 1 & distanceInside <= 3);
truth = emptyTruth();
n = S.spots_per_image; group = 0; attempts = 0;
while height(truth) < n && attempts < 500
    attempts = attempts + 1;
    u = rand(stream);
    sigma = sigmaRangePx(1) + rand(stream) * diff(sigmaRangePx);
    if u < S.pair_fraction
        condition = "pair"; pool = interior;
    elseif u < S.pair_fraction + S.edge_fraction
        condition = "edge"; pool = edge;
    else
        condition = "isolated"; pool = interior;
    end
    if isempty(pool), continue, end
    [r, c] = ind2sub(size(cellMask), pool(randi(stream, numel(pool))));
    r = r + rand(stream) - 0.5; c = c + rand(stream) - 0.5;
    % keep away from existing spots (pairs are placed together below)
    if ~isempty(truth) && min(hypot(truth.row - r, truth.col - c)) < 6 * sigmaRangePx(2), continue, end
    positions = [r c];
    if condition == "pair"
        d = (S.pair_distance_sigmas(1) + rand(stream) * diff(S.pair_distance_sigmas)) * sigma;
        angle = 2 * pi * rand(stream);
        second = [r + d * sin(angle), c + d * cos(angle)];
        rr = round(second(1)); cc = round(second(2));
        if rr < 1 || cc < 1 || rr > size(cellMask, 1) || cc > size(cellMask, 2) || ~cellMask(rr, cc), continue, end
        positions = [positions; second];                                    %#ok<AGROW>
    end
    group = group + 1;
    for p = 1:size(positions, 1)
        local = smooth(round(positions(p, 1)), round(positions(p, 2)));
        noiseSd = sqrt(max(noiseModel.gain * local + noiseModel.offset, 1));
        snr = exp(log(S.snr_range(1)) + rand(stream) * log(S.snr_range(2) / S.snr_range(1)));
        truth = [truth; {positions(p, 1), positions(p, 2), snr * noiseSd, sigma, snr, condition, group}]; %#ok<AGROW>
    end
end
end


%% ================================================================== evaluation
function rate = spotFreeRate(dataset, settings, thresholds, um)
% Detections per 100 um^2 of cell in untouched spot-free frames, for every threshold.
scores = [];
area = 0;
for d = dataset
    spots = detect_puncta(d.image, d.mask, settings);
    scores = [scores; spots.score];                                       %#ok<AGROW>
    area = area + nnz(d.cellMask) * um^2;
end
rate = arrayfun(@(t) nnz(scores >= t), thresholds(:)) / area * 100;
end


function counts = evaluateAllThresholds(dataset, settings, thresholds, matchPx)
% Detect once at the lowest threshold, then score every threshold (raising the threshold only
% removes weaker peaks, so this equals re-detecting at each threshold).
tp = zeros(numel(thresholds), 1); fp = tp; fn = tp;
for d = dataset
    spots = detect_puncta(d.image, d.mask, settings);
    truthRC = [d.truth.row, d.truth.col];
    for t = 1:numel(thresholds)
        kept = spots.score >= thresholds(t);
        m = match_detections(truthRC, [spots.row(kept), spots.col(kept)], matchPx);
        tp(t) = tp(t) + m.tp; fp(t) = fp(t) + m.fp; fn(t) = fn(t) + m.fn;
    end
end
precision = tp ./ max(tp + fp, 1); recall = tp ./ max(tp + fn, 1); f1 = 2 * tp ./ max(2 * tp + fp + fn, 1);
counts = table(thresholds(:), tp, fp, fn, precision, recall, f1, ...
               'VariableNames', ["threshold", "tp", "fp", "fn", "precision", "recall", "f1"]);
end


function [metrics, perSpot] = evaluateDataset(dataset, settings, matchPx, fit)
tp = 0; fp = 0; fn = 0; peakErrors = []; fitErrors = []; countErrors = []; trueCounts = [];
perSpot = table();
for d = dataset
    spots = detect_puncta(d.image, d.mask, settings);
    truthRC = [d.truth.row, d.truth.col];
    m = match_detections(truthRC, [spots.row, spots.col], matchPx);
    tp = tp + m.tp; fp = fp + m.fp; fn = fn + m.fn;
    countErrors(end+1) = m.countError;                                   %#ok<AGROW>
    trueCounts(end+1) = height(d.truth);                                  %#ok<AGROW>
    found = d.truth;
    found.detected = m.truthMatched;
    perSpot = [perSpot; found];                                           %#ok<AGROW>
    if fit && m.tp > 0
        % localization error of matched spots: integer peak vs Gaussian-fit centre
        costs = hypot(truthRC(:, 1) - spots.row', truthRC(:, 2) - spots.col');
        costs(costs > matchPx) = 1e6;
        pairs = matchpairs(costs, matchPx);
        pairs = pairs(costs(sub2ind(size(costs), pairs(:, 1), pairs(:, 2))) <= matchPx, :);
        measured = measure_puncta(d.image, spots(pairs(:, 2), :), mean(settings.sigmaPx), settings.noiseModel);
        peakErrors = [peakErrors; hypot(truthRC(pairs(:, 1), 1) - spots.row(pairs(:, 2)), ...
                                        truthRC(pairs(:, 1), 2) - spots.col(pairs(:, 2)))]; %#ok<AGROW>
        ok = measured.fit_ok;
        fitErrors = [fitErrors; hypot(truthRC(pairs(ok, 1), 1) - measured.fit_row(ok), ...
                                      truthRC(pairs(ok, 1), 2) - measured.fit_col(ok))];      %#ok<AGROW>
    end
end
metrics = struct("tp", tp, "fp", fp, "fn", fn, "precision", tp / max(tp + fp, 1), ...
    "recall", tp / max(tp + fn, 1), "f1", 2 * tp / max(2 * tp + fp + fn, 1), ...
    "fp_per_image", fp / numel(dataset), ...
    "localization_peak_px", mean(peakErrors), "localization_fit_px", mean(fitErrors), ...
    "count_error_mean", mean(countErrors), "count_error_abs_mean", mean(abs(countErrors)), ...
    "true_spots_per_image", mean(trueCounts), "threshold", settings.threshold);
end


function metrics = evaluateElbow(dataset, settings, thresholds, matchPx)
tp = 0; fp = 0; fn = 0; picked = [];
for d = dataset
    spots = detect_puncta(d.image, d.mask, settings);
    t = elbow_threshold(spots.score, thresholds);
    if isnan(t), t = thresholds(end); end
    picked(end+1) = t;                                                    %#ok<AGROW>
    kept = spots.score >= t;
    m = match_detections([d.truth.row, d.truth.col], [spots.row(kept), spots.col(kept)], matchPx);
    tp = tp + m.tp; fp = fp + m.fp; fn = fn + m.fn;
end
metrics = struct("precision", tp / max(tp + fp, 1), "recall", tp / max(tp + fn, 1), ...
                 "f1", 2 * tp / max(2 * tp + fp + fn, 1), "median_threshold", median(picked), ...
                 "threshold_iqr", iqr(picked));
end


%% ================================================================== figures and report
function writeFigures(results, data, context, docFolder, characterization)
methods = results.selected.method;
colors = lines(numel(methods));

f = figure("Visible", "off", "Position", [0 0 1500 450]); theme(f, "light");
tiledlayout(f, 1, 3, "TileSpacing", "compact");
nexttile; hold on
for i = 1:numel(methods)
    c = results.curves(results.curves.method == methods(i), :);
    plot(c.threshold, c.f1, "-", "Color", colors(i, :), "LineWidth", 1.5);
    xline(results.selected.threshold(i), ":", "Color", colors(i, :));
end
xlabel("threshold (noise units)"); ylabel("F1 (test)"); title("Threshold sensitivity (held-out test)");
legend(methods, "Location", "southoutside", "NumColumns", 3, "Interpreter", "none");
nexttile; hold on
for i = 1:numel(methods)
    c = results.curves(results.curves.method == methods(i), :);
    plot(c.recall, c.precision, "-", "Color", colors(i, :), "LineWidth", 1.5);
end
xlabel("recall"); ylabel("precision"); title("Precision-recall over thresholds (test)"); xlim([0 1]); ylim([0 1]);
nexttile; hold on
edges = [1 2 3 4 6 8 12];
for i = 1:numel(methods)
    s = results.perSpot(results.perSpot.method == methods(i), :);
    bin = discretize(s.snr, edges);
    recall = accumarray(bin(~isnan(bin)), s.detected(~isnan(bin)), [numel(edges) - 1, 1], @mean, NaN);
    plot(sqrt(edges(1:end-1) .* edges(2:end)), recall, "o-", "Color", colors(i, :), "LineWidth", 1.5);
end
set(gca, "XScale", "log"); xlabel("injected SNR"); ylabel("recall (test)"); title("Recall vs spot SNR"); ylim([0 1]);
exportgraphics(f, fullfile(docFolder, "benchmark_curves.png"), "Resolution", 110);
close(f);

% one example test image with truth and the primary method's detections
primary = string(context.config.puncta.method);
s = results.selected(results.selected.method == primary, :);
settings = detection_settings(context, characterization, primary, s.sigma_um, s.min_separation_um, s.threshold);
d = data.test(1);
spots = detect_puncta(d.image, d.mask, settings);
f = figure("Visible", "off", "Position", [0 0 500 900]); theme(f, "light");
imshow(d.image, prctile(d.image(:), [1 99.8]), "InitialMagnification", "fit"); hold on
plot(d.truth.col, d.truth.row, "o", "MarkerSize", 12, "Color", [0 0.8 0], "LineWidth", 1.2);
plot(spots.col, spots.row, "+", "MarkerSize", 9, "Color", [1 0.2 0.2], "LineWidth", 1.2);
title(sprintf("Test example (trench %d, frame %d): green = injected, red = %s", d.trench, d.frame, primary), "Interpreter", "none");
exportgraphics(f, fullfile(docFolder, "benchmark_example.png"), "Resolution", 110);
close(f);
end


function writeReport(results, data, context, docFolder, characterization)
S = context.config.puncta.synthetic;
sel = results.selected; ev = results.evaluation; el = results.elbow; neg = results.negative;
nCal = numel(data.calibration); nTest = numel(data.test);
lines = [
"# Synthetic benchmark and parameter selection (" + context.movieName + ")"
"Generated " + string(datetime("now", "Format", "yyyy-MM-dd HH:mm")) + " by `src/pipeline/stage_benchmark_detectors.m`."
""
"> **SIMULATED results.** These numbers say how well each detector recovers Gaussian spots of known position and brightness in this movie's real noise and backgrounds. They are not evidence that the detector finds biological puncta correctly; that needs human review (review_puncta)."
""
"## Synthetic data"
sprintf("- Backgrounds: frames %s of the reporter trenches (ASSUMED spot-free, visual check only), %d calibration images (trenches %s) and %d test images (trenches %s). Seeds %d (calibration), %d (test), %d (test, model backgrounds).", strjoin(string(S.spot_free_frames), ","), nCal, strjoin(string(unique([data.calibration.trench])), ","), nTest, strjoin(string(unique([data.test.trench])), ","), S.seed, S.seed + 1, S.seed + 2)
sprintf("- %d spots per image inside cells: SNR %g-%g (log-uniform), sigma %.0f-%.0f nm (measured puncta: median %.0f nm), %.0f%% in close pairs (%.1f-%.0f sigma apart), %.0f%% within 3 px of the cell edge, half the images with a +/-%.0f%% illumination gradient. Photon noise added with the measured gain (%.1f counts/e-).", S.spots_per_image, S.snr_range(1), S.snr_range(2), S.sigma_range_um(1) * 1000, S.sigma_range_um(2) * 1000, characterization.measuredSigmaUm * 1000, 100 * S.pair_fraction, S.pair_distance_sigmas(1), S.pair_distance_sigmas(2), 100 * S.edge_fraction, 100 * S.illumination_gradient / 2, characterization.noiseModel.gain)
sprintf("- A detection is correct if it is paired one-to-one with an injected spot within %.0f nm (%.1f px).", S.match_distance_um * 1000, S.match_distance_um / context.um)
""
"## Selected parameters (calibration split)"
sprintf("Rule: highest calibration F1 among settings with at most %.2f detections per 100 µm² of cell in the calibration spot-free frames (config `parameter_grid.max_false_per_100um2_cell`).", context.config.puncta.parameter_grid.max_false_per_100um2_cell)
"| method | sigma (nm) | min separation (nm) | threshold (noise SD) | calibration F1 | calibration spot-free rate (/100 µm²) |"
"|---|---|---|---|---|---|"
compose("| %s | %.0f | %.0f | %.2f | %.3f | %.2f |", sel.method, sel.sigma_um * 1000, sel.min_separation_um * 1000, sel.threshold, sel.f1, sel.spot_free_per_100um2)
""
"## Held-out test (never used for selection)"
"| method | backgrounds | precision | recall | F1 | false pos. / image | localization, peak (px) | localization, fit (px) | count error / image (true ~" + sprintf("%.0f", mean(ev.true_spots_per_image)) + ") |"
"|---|---|---|---|---|---|---|---|---|"
compose("| %s | %s | %.3f | %.3f | **%.3f** | %.2f | %.2f | %.2f | %+.2f (abs %.2f) |", ev.method, replace(ev.split, ["testModel", "test"], ["model", "real"]), ev.precision, ev.recall, ev.f1, ev.fp_per_image, ev.localization_peak_px, ev.localization_fit_px, ev.count_error_mean, ev.count_error_abs_mean)
""
"### Recall by condition (test, real backgrounds)"
conditionTable(results.perSpot)
""
"### Automatic per-image threshold (elbow of the spot-count curve, Big-FISH)"
"| method | precision | recall | F1 | median threshold picked | IQR |"
"|---|---|---|---|---|---|"
compose("| %s | %.3f | %.3f | %.3f | %.2f | %.2f |", el.method, el.precision, el.recall, el.f1, el.median_threshold, el.threshold_iqr)
""
"### Untouched spot-free TEST frames (stand-in negative control)"
"Every detection here is a false positive **if** the frames really contain no puncta (assumption, not verified)."
"| method | images | detections | per image | per 100 µm² of cell |"
"|---|---|---|---|---|"
compose("| %s | %d | %d | %.2f | %.2f |", neg.method, neg.images, neg.detections, neg.per_image, neg.per_100um2_cell)
""
"![curves](benchmark_curves.png)"
"![example](benchmark_example.png)"
];
writelines(lines, fullfile(docFolder, "report.md"));
end


function lines = conditionTable(perSpot)
methods = unique(perSpot.method, "stable");
conditions = ["isolated", "pair", "edge"];
lines = ["| method | isolated | pair | edge | no gradient | gradient | SNR < 3 | SNR 3-6 | SNR > 6 |"; "|---|---|---|---|---|---|---|---|---|"];
for m = methods'
    s = perSpot(perSpot.method == m, :);
    r = arrayfun(@(c) mean(s.detected(s.condition == c)), conditions);
    g = [mean(s.detected(~s.gradient)), mean(s.detected(s.gradient))];
    snr = [mean(s.detected(s.snr < 3)), mean(s.detected(s.snr >= 3 & s.snr <= 6)), mean(s.detected(s.snr > 6))];
    lines(end+1) = sprintf("| %s | %.2f | %.2f | %.2f | %.2f | %.2f | %.2f | %.2f | %.2f |", m, r, g, snr); %#ok<AGROW>
end
end
