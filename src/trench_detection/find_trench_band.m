function band = find_trench_band(phase, threshold)
%FIND_TRENCH_BAND Rows spanned by the trenches: [mouthRow closedEndRow].
%   band = find_trench_band(phaseImage, 0.5)
%
%   In phase contrast the trench walls are bright vertical lines, so rows that cross the
%   trenches vary strongly from column to column. The band is the first to last row whose
%   across-column standard deviation exceeds threshold x its maximum.
%   Assumes vertical trenches (checked by the caller from the wall pattern).

arguments
    phase (:,:)
    threshold (1,1) double {mustBeInRange(threshold, 0, 1)} = 0.5
end
spread = std(double(phase(:, 1:4:end)), 0, 2);
rows = find(spread > threshold * max(spread));
band = [rows(1), rows(end)];
end
