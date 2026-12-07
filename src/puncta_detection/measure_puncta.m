function measured = measure_puncta(image, spots, sigmaPx, noiseModel, options)
%MEASURE_PUNCTA Photometry and 2-D Gaussian fit of each spot on the RAW image.
%   measured = measure_puncta(image, spots, sigmaPx, noiseModel)
%   measured = measure_puncta(..., WindowSigmas=3, SigmaRange=[0.5 4])
%
%   spots       table with row, col (from detect_puncta)
%   sigmaPx     expected spot sigma (sets the window and aperture sizes)
%   noiseModel  from estimate_noise_model (for the expected noise SD); [] = use the
%               background annulus SD instead
%
%   Added columns (intensities in raw counts; positions in crop pixels, sub-pixel):
%     peak_intensity        mean of the 3x3 pixels at the peak
%     local_background      median of an annulus just outside the spot (r = 3..4.5 sigma)
%     integrated_intensity  sum over a disk of radius 2.5 sigma minus local_background per pixel
%     snr                   (peak_intensity - local_background) / noise SD at the background
%     fit_row, fit_col      Gaussian centre
%     fit_amplitude, fit_sigma, fit_offset
%     fit_integrated        2*pi*amplitude*sigma^2 (total counts of the fitted spot)
%     fit_residual          RMS fit residual / expected noise SD (~1 for a good fit)
%     fit_ok                fit converged, width within SigmaRange * sigmaPx, centre within 2 px
%
%   Why a fit: it gives sub-pixel position and an independent width, and separates
%   spot-shaped peaks (good fit, sensible width) from noise or extended structures.

arguments
    image (:,:) double
    spots table
    sigmaPx (1,1) double
    noiseModel = []
    options.WindowSigmas (1,1) double = 3
    options.SigmaRange (1,2) double = [0.5 4]
end
n = height(spots);
cols = ["peak_intensity", "local_background", "integrated_intensity", "snr", "fit_row", "fit_col", ...
        "fit_amplitude", "fit_sigma", "fit_offset", "fit_integrated", "fit_residual"];
values = nan(n, numel(cols));
fitOk = false(n, 1);
r = ceil(options.WindowSigmas * sigmaPx);
[dx, dy] = meshgrid(-r:r);
distance = hypot(dx, dy);
aperture = distance <= 2.5 * sigmaPx;
annulus = distance >= 3 * sigmaPx & distance <= 4.5 * sigmaPx;
if ~any(annulus(:)), annulus = distance >= r - 1; end
model = @(p, xy) p(5) + p(1) * exp(-((xy(:, 1) - p(2)).^2 + (xy(:, 2) - p(3)).^2) / (2 * p(4)^2));
fitOptions = statset("MaxIter", 100, "TolFun", 1e-6, "TolX", 1e-6);
warningState = warning("off", "all");
restoreWarnings = onCleanup(@() warning(warningState));

for i = 1:n
    rows = spots.row(i) + (-r:r); colsIdx = spots.col(i) + (-r:r);
    if rows(1) < 1 || colsIdx(1) < 1 || rows(end) > size(image, 1) || colsIdx(end) > size(image, 2)
        continue                                     % too close to the crop edge to measure
    end
    window = image(rows, colsIdx);
    if any(isnan(window(:))), continue, end
    centre3 = window(r:r+2, r:r+2);
    background = median(window(annulus));
    if isempty(noiseModel)
        noiseSd = std(window(annulus));
    else
        noiseSd = sqrt(max(noiseModel.gain * background + noiseModel.offset, eps));
    end
    peak = mean(centre3(:));
    integrated = sum(window(aperture) - background);

    xy = [dx(:), dy(:)];
    start = [max(peak - background, 1), 0, 0, sigmaPx, background];
    fitRow = NaN; fitCol = NaN; p = nan(1, 5); residual = NaN; ok = false;
    try
        [p, res] = nlinfit(xy, window(:), model, start, fitOptions);
        p(4) = abs(p(4));
        residual = sqrt(mean(res.^2)) / noiseSd;
        fitCol = spots.col(i) + p(2); fitRow = spots.row(i) + p(3);
        ok = all(isfinite(p)) && p(1) > 0 ...
             && p(4) >= options.SigmaRange(1) * sigmaPx && p(4) <= options.SigmaRange(2) * sigmaPx ...
             && hypot(p(2), p(3)) <= 2;
    catch
    end
    values(i, :) = [peak, background, integrated, (peak - background) / noiseSd, fitRow, fitCol, ...
                    p(1), p(4), p(5), 2 * pi * p(1) * p(4)^2, residual];
    fitOk(i) = ok;
end
measured = [spots, array2table(values, 'VariableNames', cols), table(fitOk, 'VariableNames', "fit_ok")];
end
