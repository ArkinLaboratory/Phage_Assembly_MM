function onsetIndex = find_assembly_onset(counts, minSpots, minConsecutive)
%FIND_ASSEMBLY_ONSET First frame that starts a run of frames with enough spots (configurable rule).
%   onsetIndex = find_assembly_onset(counts, minSpots, minConsecutive)
%
%   counts          spots per frame, in frame order
%   onsetIndex      index into counts of the first frame of the first run of at least
%                   minConsecutive frames that each have >= minSpots spots; NaN if none.
%   PROVISIONAL rule: the biological definition of assembly onset has not been agreed yet,
%   so both numbers come from config.puncta.onset.

hit = counts(:)' >= minSpots;
run = 0;
onsetIndex = NaN;
for k = 1:numel(hit)
    if hit(k), run = run + 1; else, run = 0; end
    if run >= minConsecutive
        onsetIndex = k - minConsecutive + 1;
        return
    end
end
end
