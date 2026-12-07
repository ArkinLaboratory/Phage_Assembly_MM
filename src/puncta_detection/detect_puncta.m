function [spots, response, noise] = detect_puncta(image, mask, settings)
%DETECT_PUNCTA Find candidate puncta in one image: filter, threshold in noise units, separate.
%   [spots, response, noise] = detect_puncta(image, mask, settings)
%
%   image     raw counts (2-D, NaN allowed outside the field of view)
%   mask      logical, where spots may be reported (e.g. the trench lumen)
%   settings  struct with fields
%       method              see apply_spot_filter
%       sigmaPx             spot sigma (vector for log_multiscale)
%       backgroundSigmaPx   background scale for dog / localbg
%       threshold           minimum score, in noise units
%       minSeparationPx     two spots closer than this: keep the stronger one
%       noiseModel          from estimate_noise_model, or [] (no variance stabilization)
%
%   Score = (response - median) / robust SD of the response inside the mask, where robust SD
%   = 1.4826 * median absolute deviation (MAD). Spots are rare, so the median and MAD describe
%   the background-only response; a score of 5 means "5 noise SDs above typical".
%
%   spots (table): row, col (crop pixel of the response peak), response, score, method.
%   response: filtered image; noise: [median, robustSD] of the response in the mask.
%   Photometry and sub-pixel positions come from measure_puncta (on the raw image).

arguments
    image (:,:) double
    mask (:,:) logical
    settings struct
end
valid = mask & ~isnan(image);
filled = image;
filled(isnan(filled)) = median(image(valid), "omitnan");
stabilized = stabilize_variance(filled, settings.noiseModel);
response = apply_spot_filter(stabilized, settings.method, settings.sigmaPx, settings.backgroundSigmaPx);

center = median(response(valid));
robustSd = 1.4826 * median(abs(response(valid) - center));
noise = [center, robustSd];
score = (response - center) / robustSd;

% local maxima above threshold, inside the mask
peaks = imregionalmax(response) & valid & score >= settings.threshold;
[row, col] = find(peaks);
order = sortrows([score(peaks), row, col], -1);

% greedy separation: strongest first, drop any later peak within minSeparationPx of a kept one
keep = false(size(order, 1), 1);
for i = 1:size(order, 1)
    if ~any(keep)
        keep(i) = true;
        continue
    end
    kept = order(keep, 2:3);
    if min(hypot(kept(:, 1) - order(i, 2), kept(:, 2) - order(i, 3))) >= settings.minSeparationPx
        keep(i) = true;
    end
end
order = order(keep, :);
index = sub2ind(size(response), order(:, 2), order(:, 3));
spots = table(order(:, 2), order(:, 3), response(index), order(:, 1), ...
              repmat(string(settings.method), size(order, 1), 1), ...
              'VariableNames', ["row", "col", "response", "score", "method"]);
end
