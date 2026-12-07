function offset = measure_channel_offset(trenches, details)
%MEASURE_CHANNEL_OFFSET Horizontal offset between the reporter signal and the phase trench centres.
%   offset = measure_channel_offset(trenches, details)
%
%   For every trench with reporter signal: centroid of the reporter maximum projection across
%   the trench box (background removed) minus the phase lumen centre. If cells sit in the
%   middle of their trenches, a consistent non-zero value means the two channels are not
%   aligned on the camera; it is measured here, never assumed.
%
%   offset: table per trench (trench_id, offset_px) and, in offset.Properties.UserData,
%   the median and spread.

rows = details.templateRows;
image = details.reporterMax;
background = median(image, "all", "omitnan");
ids = trenches.trench_id(trenches.has_reporter_signal & ~trenches.near_edge);
values = nan(numel(ids), 1);
for k = 1:numel(ids)
    t = trenches(trenches.trench_id == ids(k), :);
    top = round(t.y_mouth - rows(1) + 1 + 0.15 * (t.y_closed_end - t.y_mouth));
    bottom = round(t.y_closed_end - rows(1) + 1 - 0.15 * (t.y_closed_end - t.y_mouth));
    cols = ceil(t.x_left_boundary):floor(t.x_right_boundary);
    profile = mean(image(top:bottom, cols), 1, "omitnan") - background;
    profile(profile < 0) = 0;
    values(k) = sum(cols .* profile) / sum(profile) - t.x_center;
end
offset = table(ids, values, 'VariableNames', ["trench_id", "offset_px"]);
offset.Properties.UserData = struct("median", median(values), "iqr", iqr(values), "n", numel(values));
end
