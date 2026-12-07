function [persistent_, nearestPrevious, nearestNext] = link_puncta_in_time(spots, maxDistancePx)
%LINK_PUNCTA_IN_TIME Is each spot also seen in the previous or next frame at about the same place?
%   [persistent_, nearestPrevious, nearestNext] = link_puncta_in_time(spots, maxDistancePx)
%
%   spots   table with trench_id, frame, x_registered, y_registered (drift-corrected, so a
%           punctum that stays in place keeps its coordinates)
%   persistent_       true if a spot of the same trench lies within maxDistancePx in frame-1
%                     or frame+1
%   nearestPrevious/Next  distance (px) to the nearest spot in the previous/next frame (Inf if none)
%   Used to FLAG one-frame detections (possible noise) — they are never deleted.

n = height(spots);
nearestPrevious = inf(n, 1); nearestNext = inf(n, 1);
for i = 1:n
    same = spots.trench_id == spots.trench_id(i);
    for step = [-1 1]
        other = same & spots.frame == spots.frame(i) + step;
        if ~any(other), continue, end
        d = min(hypot(spots.x_registered(other) - spots.x_registered(i), ...
                      spots.y_registered(other) - spots.y_registered(i)));
        if step < 0, nearestPrevious(i) = d; else, nearestNext(i) = d; end
    end
end
persistent_ = nearestPrevious <= maxDistancePx | nearestNext <= maxDistancePx;
end
