function files = stage_make_videos(config)
%STAGE_MAKE_VIDEOS Pipeline stage "videos": annotated videos of the detections (needs "detect").
%   files = stage_make_videos(config)
%
%   videos/overview_all_reporter_trenches.mp4   every reporter-positive trench side by side
%   videos/focus_trenches.mp4                   a few trenches enlarged, raw next to detections
%                                               (config.video.focus_trenches)
%   All annotations are algorithm-generated, not human-verified.
context = analysis_context(config);
saved = load(fullfile(context.cacheFolder, "run.mat"), "spots", "run");
primarySpots = saved.spots(saved.spots.method == saved.run.primary, :);
files = [generate_overview_video(context, primarySpots); generate_annotated_video(config)];
fprintf("Videos:\n%s\n", strjoin("  " + files, newline));
end
