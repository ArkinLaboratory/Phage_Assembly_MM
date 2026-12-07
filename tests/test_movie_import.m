function tests = test_movie_import
%TEST_MOVIE_IMPORT Movie import checks: the MATLAB reader agrees with independent references.
%   sh scripts/run_matlab.sh "disp(table(runtests('tests/test_movie_import.m')))"
%
%   References: an earlier, independent Python reader's record of the same movie (run_info.json
%   in config.paths.reference.python_v0_folder) and the system sha256 tool.
%   Skipped if the example movie or the reference record is not present.
tests = functiontests(localfunctions);
end


function setupOnce(testCase)
paths = test_data_paths();
testCase.assumeTrue(isfile(paths.moviePath), "example movie not available");
testCase.assumeTrue(isfile(paths.pythonRunInfo), "reference record (run_info.json) not available");
testCase.TestData.movie = open_movie(paths.moviePath);
testCase.TestData.python = jsondecode(fileread(paths.pythonRunInfo));
end


function teardownOnce(testCase)
if isfield(testCase.TestData, "movie"), close_movie(testCase.TestData.movie); end   % setup may have been skipped
end


function testChecksumMatchesPythonRecord(testCase)
verifyEqual(testCase, testCase.TestData.movie.sha256, string(testCase.TestData.python.sha256));
end


function testDimensionsMatchPython(testCase)
m = testCase.TestData.movie;
shapeTCYX = testCase.TestData.python.shape_TCYX(:)';
verifyEqual(testCase, [m.nFrames, m.nChannels, m.sizeY, m.sizeX], shapeTCYX);
verifyEqual(testCase, m.channelNames, string(testCase.TestData.python.channels(:)'));
end


function testPixelSizeMatchesPython(testCase)
verifyEqual(testCase, testCase.TestData.movie.pixelSizeUm(1), testCase.TestData.python.pixel_um, "RelTol", 1e-6);
end


function testFrameIntervalMatchesPython(testCase)
% Python read the CZI TimeStamps attachment; Bio-Formats reads per-plane DeltaT.
% They are different metadata fields, so agree to within a second, not exactly.
interval = median(diff(testCase.TestData.movie.frameTimesS(:, 1)));
verifyEqual(testCase, interval, testCase.TestData.python.frame_interval_s_median, "AbsTol", 1);
end


function testPositionsHaveOwnMetadata(testCase)
m = testCase.TestData.movie;
verifyNumElements(testCase, m.positions, m.nPositions);
verifyEqual(testCase, m.positions(1).sizeX, m.sizeX);
end


function testRegionReadEqualsCropOfFullRead(testCase)
m = testCase.TestData.movie;
full = read_plane(m, 5, "TaYFP");
part = read_plane(m, 5, "TaYFP", Rows=2001:2400, Columns=301:350);
verifyEqual(testCase, part, full(2001:2400, 301:350));
end


function testRawValuesUnchanged(testCase)
% uint16 and the 14-bit range: no scaling was applied.
image = read_plane(testCase.TestData.movie, 1, "Phase");
verifyClass(testCase, image, "uint16");
verifyLessThanOrEqual(testCase, max(image(:)), uint16(2^testCase.TestData.movie.bitsPerPixel - 1));
end
