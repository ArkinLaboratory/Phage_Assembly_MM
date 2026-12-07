function drift = estimate_drift(reference, moving, band, method, maxShiftPx, endWindowPx)
%ESTIMATE_DRIFT How far the device moved between two structure (phase) images, in pixels.
%   drift = estimate_drift(reference, moving, band, "profile", maxShiftPx, endWindowPx)
%
%   drift = [dx dy]: a feature at (x, y) in the reference is at (x + dx, y + dy) in the moving
%   image. To correct, move the image by -drift.
%
%   Only fixed device structure is used, never cells:
%     band         [firstRow lastRow] of the trench band (mouth to closed end), in the images given
%     method
%       "profile"    x from the wall pattern: column profile averaged over the band (1-D
%                    cross-correlation). y from the trench ends: row profile in windows around
%                    the mouth and the closed end. Each axis uses the structure that defines it.
%       "phasecorr"  MATLAB imregcorr (2-D phase correlation) on the whole band.
%       "normxcorr"  normxcorr2 of patches around the trench mouth and closed end, median of patches.
%     maxShiftPx   largest drift searched (profile, normxcorr)
%     endWindowPx  rows kept on each side of the mouth and closed end (profile y, normxcorr)

arguments
    reference (:,:)
    moving (:,:)
    band (1,2) double
    method (1,1) string {mustBeMember(method, ["profile", "phasecorr", "normxcorr"])}
    maxShiftPx (1,1) double = 60
    endWindowPx (1,1) double = 55
end
reference = double(reference);
moving = double(moving);

switch method
    case "profile"
        drift = [profileDriftX(reference, moving, band, maxShiftPx), ...
                 profileDriftY(reference, moving, band, maxShiftPx, endWindowPx)];
    case "phasecorr"
        rows = band(1):band(2);
        tform = imregcorr(moving(rows, :), reference(rows, :), "translation");
        drift = -tform.Translation;          % imregcorr returns the correction, not the drift
    case "normxcorr"
        drift = patchDrift(reference, moving, band, maxShiftPx, endWindowPx);
end
end


%% ------------------------------------------------------------------ profile method
function dx = profileDriftX(reference, moving, band, maxShift)
rows = band(1):band(2);
refProfile = wallProfile(reference(rows, :));
movProfile = wallProfile(moving(rows, :));
inner = (maxShift + 1):(numel(refProfile) - maxShift);   % columns valid for every shift
dx = bestShift(refProfile, movProfile, inner, maxShift);
end


function dy = profileDriftY(reference, moving, band, maxShift, window)
refProfile = edgeProfile(reference);
movProfile = edgeProfile(moving);
mouth = (band(1) - window):(band(1) + window);
closedEnd = (band(2) - window):(band(2) + window);
rows = [mouth, closedEnd];
rows = rows(rows > maxShift & rows <= numel(refProfile) - maxShift);
dy = bestShift(refProfile, movProfile, rows, maxShift);
end


function profile = wallProfile(image)
% Mean over rows, minus a slow trend: leaves the periodic bright-wall pattern.
profile = mean(image, 1);
profile = profile - movmedian(profile, 301);
end


function profile = edgeProfile(image)
% Mean over columns, then its derivative: peaks at the trench mouth and closed end.
profile = gradient(mean(image, 2)');
end


function shift = bestShift(reference, moving, indices, maxShift)
% Shift s that maximises the correlation of reference(i) with moving(i + s), sub-pixel.
shifts = -maxShift:maxShift;
score = zeros(size(shifts));
a = reference(indices);
a = a - mean(a);
for k = 1:numel(shifts)
    b = moving(indices + shifts(k));
    b = b - mean(b);
    score(k) = sum(a .* b) / sqrt(sum(a.^2) * sum(b.^2));
end
[~, k] = max(score);
shift = shifts(k) + parabolicOffset(score, k);
end


%% ------------------------------------------------------------------ patch method
function drift = patchDrift(reference, moving, band, maxShift, window)
% Patches straddling the mouth and the closed end at 4 positions across the image.
width = 400;
nColumns = size(reference, 2);
starts = round(linspace(maxShift + 1, nColumns - width - maxShift, 4));
centers = [band(1), band(2)];
drifts = [];
for row = centers
    for col = starts
        rows = (row - window):(row + window);
        cols = col:(col + width - 1);
        if rows(1) - maxShift < 1 || rows(end) + maxShift > size(reference, 1), continue, end
        template = reference(rows, cols);
        if std(template(:)) == 0, continue, end
        search = moving((rows(1) - maxShift):(rows(end) + maxShift), (cols(1) - maxShift):(cols(end) + maxShift));
        c = normxcorr2(template, search);
        c = c(numel(rows):end - numel(rows) + 1, width:end - width + 1);   % fully-overlapping positions only
        [~, index] = max(c(:));
        [r, k] = ind2sub(size(c), index);
        dy = r - 1 - maxShift + parabolicOffset(c(:, k)', r);
        dx = k - 1 - maxShift + parabolicOffset(c(r, :), k);
        drifts(end+1, :) = [dx, dy]; %#ok<AGROW>
    end
end
drift = median(drifts, 1);
end


%% ------------------------------------------------------------------ shared
function offset = parabolicOffset(values, k)
% Sub-pixel peak position from a parabola through the peak and its two neighbours.
if k <= 1 || k >= numel(values)
    offset = 0;
    return
end
left = values(k - 1); centre = values(k); right = values(k + 1);
denominator = left - 2 * centre + right;
if denominator == 0
    offset = 0;
else
    offset = 0.5 * (left - right) / denominator;
end
end
