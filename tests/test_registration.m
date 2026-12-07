function tests = test_registration
%TEST_REGISTRATION Drift estimation and coordinate checks with known answers.
%   sh scripts/run_matlab.sh "disp(table(runtests('tests/test_registration.m')))"
%   Uses frames of the example movie (skipped if absent).
tests = functiontests(localfunctions);
end


function setupOnce(testCase)
paths = test_data_paths();
testCase.assumeTrue(isfile(paths.moviePath), "example movie not available");
testCase.TestData.movie = open_movie(paths.moviePath);
testCase.TestData.config = load_config();
end


function teardownOnce(testCase)
if isfield(testCase.TestData, "movie"), close_movie(testCase.TestData.movie); end   % setup may have been skipped
end


function testRecoversKnownShift(testCase)
% Shift frame 1 by a known sub-pixel amount; every method must recover it within 0.2 px.
reference = double(read_plane(testCase.TestData.movie, 1, "Phase", Rows=1900:2950));
band = find_trench_band(reference, 0.5);
known = [6.4, -3.7];
shifted = imtranslate(reference, known, "linear", "FillValues", median(reference(:)));
for method = ["profile", "phasecorr", "normxcorr"]
    estimate = estimate_drift(reference, shifted, band, method, 55, 55);
    verifyEqual(testCase, estimate, known, "AbsTol", 0.2, method);
end
end


function testCoordinateRoundTrip(testCase)
registration.drift = table([1; 2], [0; 7.25], [0; -3.5], 'VariableNames', ["frame", "dx", "dy"]);
[xr, yr] = to_raw_coordinates(registration, [100 200], [50 60], 2);
[x, y] = to_registered_coordinates(registration, xr, yr, 2);
verifyEqual(testCase, [x; y], [100 200; 50 60], "AbsTol", 1e-12);
verifyEqual(testCase, [xr; yr], [107.25 207.25; 46.5 56.5], "AbsTol", 1e-12);
end


function testReadRegisteredFollowsDrift(testCase)
% With an integer drift, the registered crop must equal the raw crop at the shifted place.
m = testCase.TestData.movie;
registration = struct("drift", table([1; 2], [0; 5], [0; -4], 'VariableNames', ["frame", "dx", "dy"]), "position", 1);
crop = read_registered(m, registration, 2, "TaYFP", 2101:2200, 501:550);
raw = double(read_plane(m, 2, "TaYFP", Rows=2097:2196, Columns=506:555));
verifyEqual(testCase, crop, raw, "AbsTol", 1e-9);
end
