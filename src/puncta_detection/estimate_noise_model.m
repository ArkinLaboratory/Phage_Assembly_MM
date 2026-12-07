function model = estimate_noise_model(images, masks)
%ESTIMATE_NOISE_MODEL Camera + photon noise model, variance = gain * mean + offset, from the data.
%   model = estimate_noise_model(images, masks)
%
%   images   cell array of raw images (counts); masks: matching logical masks (pixels to use)
%
%   Why: a camera pixel that collects N photo-electrons reads g*N + dark level + read noise.
%   Photon (Poisson) noise then makes the variance grow linearly with the mean:
%       var(I) = gain * I + offset
%   gain (counts per photo-electron) and offset (read noise^2 - gain * dark level) are not in
%   the file metadata, so they are measured here ("photon transfer" from a single image).
%
%   How: cells and trenches are vertical, so neighbouring pixels in the same COLUMN see almost
%   the same true intensity. Half the variance of the vertical pixel-to-pixel difference is the
%   noise variance. Pixel pairs are binned by their local mean intensity (Gaussian blur, 3 px),
%   the robust variance (MAD) is taken per bin, and a robust straight line is fitted.
%
%   model: gain, offset, binMean, binVariance, binCount, rSquared, method

arguments
    images cell
    masks cell
end
means = []; diffs = [];
for k = 1:numel(images)
    image = images{k};
    valid = masks{k} & ~isnan(image);
    filled = image; filled(isnan(filled)) = median(image(valid));
    smooth = imgaussfilt(filled, 3);
    d = filled(2:end, :) - filled(1:end-1, :);            % vertical neighbours
    m = (smooth(2:end, :) + smooth(1:end-1, :)) / 2;
    ok = valid(2:end, :) & valid(1:end-1, :);
    means = [means; m(ok)]; diffs = [diffs; d(ok)];        %#ok<AGROW>
end

% Equal-count bins over the 1st-99th percentile of mean intensity.
edges = unique(prctile(means, linspace(1, 99, 26)));
binMean = []; binVariance = []; binCount = [];
for b = 1:numel(edges) - 1
    in = means >= edges(b) & means < edges(b + 1);
    if nnz(in) < 200, continue, end
    binMean(end+1, 1) = median(means(in));                              %#ok<AGROW>
    binVariance(end+1, 1) = (1.4826 * mad(diffs(in), 1))^2 / 2;          %#ok<AGROW>
    binCount(end+1, 1) = nnz(in);                                        %#ok<AGROW>
end
coefficients = robustfit(binMean, binVariance);       % [offset; gain]
fitted = coefficients(1) + coefficients(2) * binMean;
rSquared = 1 - sum((binVariance - fitted).^2) / sum((binVariance - mean(binVariance)).^2);

model = struct("gain", coefficients(2), "offset", coefficients(1), ...
               "binMean", binMean, "binVariance", binVariance, "binCount", binCount, ...
               "rSquared", rSquared, ...
               "method", "vertical neighbour differences, MAD per intensity bin, robust linear fit");
end
