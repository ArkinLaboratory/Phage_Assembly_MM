function tests = test_puncta_detection
%TEST_PUNCTA_DETECTION Puncta detection: known-answer tests on synthetic images, plus real-data checks.
%   sh scripts/run_matlab.sh "disp(table(runtests('tests/test_puncta_detection.m')))"
%   Most tests use synthetic images with known answers and need no data. The last two use the
%   example movie and its pipeline results and are skipped when those are absent.
tests = functiontests(localfunctions);
end


%% ---------------------------------------------------------------- noise model
function testNoiseModelRecoversGain(testCase)
% Vertical stripes of different brightness, Poisson photons x gain 4 + read noise 3 counts.
stream = RandStream("mt19937ar", "Seed", 1); previous = RandStream.setGlobalStream(stream);
restore = onCleanup(@() RandStream.setGlobalStream(previous));
gain = 4; readNoise = 3;
truth = repmat(kron(linspace(50, 1500, 30), ones(1, 20)), 400, 1);
image = gain * poissrnd(truth / gain) + readNoise * randn(size(truth));
model = estimate_noise_model({image}, {true(size(image))});
verifyEqual(testCase, model.gain, gain, "RelTol", 0.1);
verifyEqual(testCase, model.offset, readNoise^2, "AbsTol", 30);
end


function testStabilizationGivesUnitNoise(testCase)
stream = RandStream("mt19937ar", "Seed", 2); previous = RandStream.setGlobalStream(stream);
restore = onCleanup(@() RandStream.setGlobalStream(previous));
model = struct("gain", 4, "offset", 9);
for level = [60 300 1500]
    image = 4 * poissrnd(level / 4 * ones(200)) + 3 * randn(200);
    z = stabilize_variance(image, model);
    verifyEqual(testCase, std(z(:)), 1, "AbsTol", 0.06, sprintf("level %d", level));
end
end


%% ---------------------------------------------------------------- detection + measurement
function testMeasureSpotsFitsNoiseFreeGaussian(testCase)
[x, y] = meshgrid(1:61, 1:61);
image = 100 + 500 * exp(-((x - 30.3).^2 + (y - 31.6).^2) / (2 * 2.5^2));
spots = table(32, 30, 'VariableNames', ["row", "col"]);
m = measure_puncta(image, spots, 2.5, []);
verifyTrue(testCase, m.fit_ok);
verifyEqual(testCase, [m.fit_row m.fit_col m.fit_sigma m.fit_amplitude m.fit_offset], ...
            [31.6 30.3 2.5 500 100], "AbsTol", 1e-3);
verifyEqual(testCase, m.fit_integrated, 2 * pi * 500 * 2.5^2, "RelTol", 1e-4);
end


function testEveryDetectorFindsClearSpots(testCase)
% Flat background with photon noise, 6 well separated SNR-15 spots: all detectors, no extras.
[image, truth, model] = syntheticImage(15, 7);
mask = true(size(image));
for method = ["matched", "ncc", "log", "log_multiscale", "dog", "localbg"]
    sigma = 2.5; if method == "log_multiscale", sigma = 2.5 * [0.6 1 1.6]; end
    settings = struct("method", method, "sigmaPx", sigma, "backgroundSigmaPx", 7, ...
                      "threshold", 5, "minSeparationPx", 4, "noiseModel", model);
    spots = detect_puncta(image, mask, settings);
    m = match_detections([truth.row truth.col], [spots.row spots.col], 2);
    verifyEqual(testCase, [m.tp m.fp m.fn], [height(truth) 0 0], method);
end
end


function testFitLocalizationIsSubpixel(testCase)
[image, truth, model] = syntheticImage(15, 8);
settings = struct("method", "matched", "sigmaPx", 2.5, "backgroundSigmaPx", 7, ...
                  "threshold", 5, "minSeparationPx", 4, "noiseModel", model);
spots = detect_puncta(image, true(size(image)), settings);
measured = measure_puncta(image, spots, 2.5, model);
m = match_detections([truth.row truth.col], [measured.fit_row measured.fit_col], 2);
verifyLessThan(testCase, m.localizationError, 0.35);
end


function testNoSpotsInPureNoise(testCase)
[~, ~, model] = syntheticImage(15, 9);
stream = RandStream("mt19937ar", "Seed", 10); previous = RandStream.setGlobalStream(stream);
restore = onCleanup(@() RandStream.setGlobalStream(previous));
image = 4 * poissrnd(200 / 4 * ones(300)) + 3 * randn(300);
settings = struct("method", "matched", "sigmaPx", 2.5, "backgroundSigmaPx", 7, ...
                  "threshold", 5, "minSeparationPx", 4, "noiseModel", model);
verifyEmpty(testCase, detect_puncta(image, true(size(image)), settings));
end


function testDetectionIsDeterministic(testCase)
% Same image + same settings -> identical spots and measurements (no hidden randomness).
[image, ~, model] = syntheticImage(8, 11);
settings = struct("method", "matched", "sigmaPx", 2.5, "backgroundSigmaPx", 7, ...
                  "threshold", 4, "minSeparationPx", 4, "noiseModel", model);
first = measure_puncta(image, detect_puncta(image, true(size(image)), settings), 2.5, model);
second = measure_puncta(image, detect_puncta(image, true(size(image)), settings), 2.5, model);
verifyEqual(testCase, first, second);
end


function testInjectionIsReproducible(testCase)
model = struct("gain", 4, "offset", 9);
truth = table([20; 40], [20; 30], [300; 200], [2; 3], 'VariableNames', ["row", "col", "amplitude", "sigma"]);
a = inject_synthetic_puncta(100 * ones(60), truth, model, RandStream("mt19937ar", "Seed", 5));
b = inject_synthetic_puncta(100 * ones(60), truth, model, RandStream("mt19937ar", "Seed", 5));
c = inject_synthetic_puncta(100 * ones(60), truth, model, RandStream("mt19937ar", "Seed", 6));
verifyEqual(testCase, a, b);
verifyNotEqual(testCase, a, c);
verifyEqual(testCase, a(20, 20) - 100, 300, "AbsTol", 4 * sqrt(4 * 300));   % peak ~ amplitude
end


%% ---------------------------------------------------------------- scoring helpers
function testMatchSpotsCounts(testCase)
truthRC = [10 10; 50 50; 90 90];
detected = [11 10; 50 52.5; 200 200];
m = match_detections(truthRC, detected, 2);
verifyEqual(testCase, [m.tp m.fp m.fn], [1 2 2]);
verifyEqual(testCase, m.localizationError, 1, "AbsTol", 1e-12);
m = match_detections(truthRC, detected, 3);
verifyEqual(testCase, [m.tp m.fp m.fn], [2 1 1]);
end


function testElbowFindsKnee(testCase)
% Many weak noise peaks (scores 2-4) and 20 strong spots (scores 9-12): elbow between them.
noise = 2 + 2 * rand(RandStream("mt19937ar", "Seed", 3), 2000, 1);
spots = linspace(9, 12, 20)';
threshold = elbow_threshold([noise; spots], 2:0.25:15);
verifyGreaterThanOrEqual(testCase, threshold, 3.5);
verifyLessThanOrEqual(testCase, threshold, 9);
end


function testOnsetRule(testCase)
verifyEqual(testCase, find_assembly_onset([0 1 0 0 2 3 1 0], 1, 2), 5);
verifyEqual(testCase, find_assembly_onset([0 1 0 0 2 3 1 0], 1, 1), 2);
verifyEqual(testCase, find_assembly_onset([0 1 0 0 2 3 1 0], 3, 1), 6);
verifyTrue(testCase, isnan(find_assembly_onset([0 1 0 1 0], 1, 2)));
end


function testLinkSpotsInTime(testCase)
spots = table([1; 1; 1; 1; 2], [3; 4; 4; 9; 4], [10; 10.5; 40; 10; 10], [100; 100.4; 100; 100; 100], ...
              'VariableNames', ["trench_id", "frame", "x_registered", "y_registered"]);
persistent_ = link_puncta_in_time(spots, 2);
verifyEqual(testCase, persistent_', [true true false false false]);
end


function testCellRegionIgnoresEmptyTrench(testCase)
stream = RandStream("mt19937ar", "Seed", 4); previous = RandStream.setGlobalStream(stream);
restore = onCleanup(@() RandStream.setGlobalStream(previous));
lumen = false(400, 60); lumen(:, 15:45) = true;
empty = 60 + 8 * randn(400, 60);
verifyEqual(testCase, nnz(find_cell_region(empty, lumen, 150)), 0);
withCell = empty; withCell(100:300, 22:38) = withCell(100:300, 22:38) + 500;
mask = find_cell_region(withCell, lumen, 150);
verifyGreaterThan(testCase, nnz(mask(100:300, 22:38)), 0.8 * 201 * 17);
verifyEqual(testCase, nnz(mask(1:80, :)), 0);
end


%% ---------------------------------------------------------------- real data (skipped if absent)
function testTrenchStackPixelsAreRaw(testCase)
% A crop pixel must equal the raw image pixel at rawRow0/rawCol0: no interpolation.
paths = test_data_paths();
testCase.assumeTrue(isfile(paths.moviePath) && isfile(fullfile(paths.cacheFolder, "trenches.mat")), ...
                    "example movie or its register-stage results missing");
registration = load(fullfile(paths.cacheFolder, "registration.mat")).result;
trenches = load(fullfile(paths.cacheFolder, "trenches.mat")).result.trenches;
movie = open_movie(paths.moviePath);
cleanup = onCleanup(@() close_movie(movie));
frame = 30;
stack = read_trench_stacks(movie, registration, trenches(9, :), paths.reporter, Frames=frame);
raw = double(read_plane(movie, frame, paths.reporter, Rows=stack.rawRow0 + (0:9), Columns=stack.rawCol0 + (0:9)));
verifyEqual(testCase, stack.image(1:10, 1:10), raw);
% the crop column of the trench centre maps back to the trench centre in registered coordinates
[x, ~] = to_registered_coordinates(registration, stack.rawCol0 + (trenches.x_center(9) - stack.cols(1)), ...
                              stack.rawRow0 + 100, frame);
% (registered = crop position - the sub-pixel part of the drift, which crops do not interpolate)
verifyEqual(testCase, double(x), double(trenches.x_center(9)) - stack.residualDx, "AbsTol", 1e-4);
end


function testReviewToolRecordsKeys(testCase)
paths = test_data_paths();
testCase.assumeTrue(isfile(paths.reviewQueue), "run the pipeline up to the review_queue stage first");
fig = review_puncta("automated_test", Visible="off");
cleanup = onCleanup(@() close(fig));
labelsFile = fig.UserData.labelsFile;
if isfile(labelsFile), delete(labelsFile); end
removeFile = onCleanup(@() delete(labelsFile));
ui = fig.UserData;
ui.press("a");                    % accept (if the first case has a detection)
ui.press("m"); ui.click(50, 30);  % add a missed punctum
ui.press("n");                    % finish case 1
labels = readtable(labelsFile, "TextType", "string");
verifyTrue(testCase, any(labels.item == "missing" & labels.row == 50 & labels.col == 30));
verifyTrue(testCase, any(labels.item == "case" & labels.label == "finished" & labels.case_id == ui.queue.case_id(1)));
verifyEqual(testCase, ui.caseIndex(), 2);
end


%% ---------------------------------------------------------------- helpers
function [image, truth, model] = syntheticImage(snr, seed)
% 6 spots (sigma 2.5 px) on a flat background of 200 counts, gain 4, read noise 3.
stream = RandStream("mt19937ar", "Seed", seed);
model = struct("gain", 4, "offset", 9);
noiseSd = sqrt(model.gain * 200 + model.offset);
truth = table([40.3; 40.7; 100.2; 100.5; 160.4; 160.6], [40.4; 120.2; 60.8; 150.1; 40.5; 120.3], ...
              repmat(snr * noiseSd, 6, 1), repmat(2.5, 6, 1), 'VariableNames', ["row", "col", "amplitude", "sigma"]);
previous = RandStream.setGlobalStream(stream);
background = model.gain * poissrnd(200 / model.gain * ones(200, 170)) + 3 * randn(200, 170);
RandStream.setGlobalStream(previous);
image = inject_synthetic_puncta(background, truth, model, stream);
end
