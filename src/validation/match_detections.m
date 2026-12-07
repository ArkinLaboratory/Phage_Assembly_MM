function result = match_detections(truthRC, detectedRC, maxDistancePx)
%MATCH_DETECTIONS One-to-one matching of detected spots to true spots (optimal assignment).
%   result = match_detections(truthRC, detectedRC, maxDistancePx)
%
%   truthRC, detectedRC  n x 2 [row col]
%   A detection matches a true spot if they are paired by the minimum-total-distance
%   assignment (matchpairs) and are at most maxDistancePx apart. Each spot matches at most once.
%
%   result: tp, fp, fn, precision, recall, f1, localizationError (mean distance of matches, px),
%           countError (detected - true), truthMatched (logical per true spot),
%           detectedMatched (logical per detection), distances (per match)

truthMatched = false(size(truthRC, 1), 1);
detectedMatched = false(size(detectedRC, 1), 1);
distances = zeros(0, 1);
if ~isempty(truthRC) && ~isempty(detectedRC)
    cost = sqrt((truthRC(:, 1) - detectedRC(:, 1)').^2 + (truthRC(:, 2) - detectedRC(:, 2)').^2);
    cost(cost > maxDistancePx) = 1e6;
    pairs = matchpairs(cost, maxDistancePx);           % unmatched cost = maxDistancePx
    good = cost(sub2ind(size(cost), pairs(:, 1), pairs(:, 2))) <= maxDistancePx;
    pairs = pairs(good, :);
    truthMatched(pairs(:, 1)) = true;
    detectedMatched(pairs(:, 2)) = true;
    distances = cost(sub2ind(size(cost), pairs(:, 1), pairs(:, 2)));
end
tp = nnz(truthMatched); fp = nnz(~detectedMatched); fn = nnz(~truthMatched);
precision = tp / max(tp + fp, 1);
recall = tp / max(tp + fn, 1);
f1 = 2 * tp / max(2 * tp + fp + fn, 1);
result = struct("tp", tp, "fp", fp, "fn", fn, "precision", precision, "recall", recall, "f1", f1, ...
                "localizationError", mean(distances), "countError", size(detectedRC, 1) - size(truthRC, 1), ...
                "truthMatched", truthMatched, "detectedMatched", detectedMatched, "distances", distances);
end
