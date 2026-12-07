function tests = test_trench_detection
%TEST_TRENCH_DETECTION Trench detection checks against independent references and geometry.
%   Uses the saved "register" stage result of the example movie (skipped if absent).
%   References: an earlier Python pipeline's reporter trenches, DeLTA chamber exports.
%   sh scripts/run_matlab.sh "disp(table(runtests('tests/test_trench_detection.m')))"
tests = functiontests(localfunctions);
end


function setupOnce(testCase)
paths = test_data_paths();
saved = fullfile(paths.cacheFolder, "trenches.mat");
testCase.assumeTrue(isfile(saved), "run run_pipeline(""config/default_config.json"", Stages=""register"") first");
testCase.assumeTrue(isfile(paths.pythonRunInfo), "reference record (run_info.json) not available");
s = load(saved, "result");
testCase.TestData.trenches = s.result.trenches;
testCase.TestData.python = jsondecode(fileread(paths.pythonRunInfo));
testCase.TestData.deltaPattern = paths.deltaPattern;
end


function testReporterTrenchesAreExactlyPythons(testCase)
% Python v0 found 16 reporter-positive trenches; MATLAB must flag the same 16, one-to-one.
t = testCase.TestData.trenches;
pythonX = [testCase.TestData.python.trenches.x]';
[distance, index] = min(abs(t.x_center' - pythonX), [], 2);
verifyLessThanOrEqual(testCase, distance, 15);                       % same trench (pitch is 75 px)
verifyEqual(testCase, numel(unique(index)), numel(pythonX));          % one-to-one
verifyEqual(testCase, sort(t.trench_id(index)), sort(t.trench_id(t.has_reporter_signal)));
end


function testRegularPitch(testCase)
% Trenches are evenly spaced; a missed or extra trench would show as a 2x or 0.5x gap.
spacing = diff(testCase.TestData.trenches.x_center);
verifyLessThan(testCase, max(abs(spacing / median(spacing) - 1)), 0.1);
end


function testEmptyTrenchesKept(testCase)
t = testCase.TestData.trenches;
verifyGreaterThan(testCase, nnz(~t.has_reporter_signal), 0);
end


function testMouthIsConsistent(testCase)
% The mouth is a device edge: within ±10 px of the median in every trench.
y = testCase.TestData.trenches.y_mouth;
verifyLessThanOrEqual(testCase, max(abs(y - median(y))), 10);
end


function testMatchesDeltaSampleRun(testCase)
% the "sample_mat_10" DeLTA export of the example movie (narrow crops, same rotation)
files = struct("folder", {}, "name", {});
if testCase.TestData.deltaPattern ~= "", files = dir(testCase.TestData.deltaPattern); end
files = files(contains({files.folder}, "sample_mat_10"));
testCase.assumeNotEmpty(files, "DeLTA sample_mat_10 export not available");
content = load(fullfile(files(1).folder, files(1).name), "proc");
chambers = double(content.proc.chambers);
deltaX = chambers(:, 1) + chambers(:, 3) / 2;
distance = min(abs(testCase.TestData.trenches.x_center' - deltaX), [], 2);
verifyLessThanOrEqual(testCase, distance, 10);
end
