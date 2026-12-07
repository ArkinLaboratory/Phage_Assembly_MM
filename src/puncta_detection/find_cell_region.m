function [cellMask, cellLevel, wallLevel] = find_cell_region(image, lumenMask, minAboveWall)
%FIND_CELL_REGION YFP-bright cell region in one trench crop (no cell IDs: a trench may hold several).
%   [cellMask, cellLevel, wallLevel] = find_cell_region(image, lumenMask, minAboveWall)
%
%   Pixels inside the lumen strip whose smoothed (Gaussian, 3 px) YFP is
%     - above the Otsu level of the lumen strip (separates cell from gap), AND
%     - at least minAboveWall counts above the PDMS wall beside the trench (lumenMask rows,
%       non-lumen columns), so an EMPTY trench gives no cell: Otsu alone always splits.
%   Regions under 200 px are dropped. cellLevel = median raw YFP in the cell (NaN if none).
%   minAboveWall comes from config.puncta.cell_min_above_wall_counts.

valid = lumenMask & ~isnan(image);
filled = image; filled(~valid) = median(image(valid));
smooth = imgaussfilt(filled, 3);
values = smooth(lumenMask);
wall = false(size(lumenMask));
wall(any(lumenMask, 2), ~any(lumenMask, 1)) = true;
wallLevel = median(image(wall & ~isnan(image)));
cellMask = lumenMask & smooth > min(values) + graythresh(rescale(values)) * range(values) ...
           & smooth > wallLevel + minAboveWall;
cellMask = bwareaopen(cellMask, 200);
cellLevel = NaN;
if nnz(cellMask) >= 200, cellLevel = median(image(cellMask)); else, cellMask(:) = false; end
end
