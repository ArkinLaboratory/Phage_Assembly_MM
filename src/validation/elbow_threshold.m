function [threshold, counts] = elbow_threshold(scores, grid)
%ELBOW_THRESHOLD Automatic threshold at the "elbow" of the spot-count curve (Big-FISH method).
%   [threshold, counts] = elbow_threshold(scores, grid)
%
%   scores  scores of all candidate peaks (noise units); grid: thresholds to try (ascending)
%   As the threshold rises, the number of noise peaks falls steeply and then levels off where
%   only real spots remain. On log(count) vs threshold, the elbow is the point farthest from
%   the straight line joining the first and last points (Imbert et al. 2022, Big-FISH,
%   automated_threshold_setting). Returns NaN if fewer than 3 grid points have any spots.

counts = arrayfun(@(t) nnz(scores >= t), grid);
use = counts > 0;
if nnz(use) < 3
    threshold = NaN;
    return
end
x = grid(use); y = log(counts(use));
x = (x - x(1)) / (x(end) - x(1)); y = (y - y(end)) / max(y(1) - y(end), eps);
% distance of each point from the line through the first and last points
lineDirection = [x(end) - x(1), y(end) - y(1)] / hypot(x(end) - x(1), y(end) - y(1));
offsets = [x(:) - x(1), y(:) - y(1)];
distance = abs(offsets(:, 1) * lineDirection(2) - offsets(:, 2) * lineDirection(1));
[~, k] = max(distance);
thresholds = grid(use);
threshold = thresholds(k);
end
