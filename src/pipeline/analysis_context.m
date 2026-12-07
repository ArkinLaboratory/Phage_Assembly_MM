function context = analysis_context(config)
%ANALYSIS_CONTEXT What the puncta stages share: settings, folders, trench results, trench crops.
%   context = analysis_context(config)          (config from load_config)
%
%   Requires the "register" stage (stage_register_and_find_trenches) to have run for the movie
%   in config.paths.input_movie. The raw reporter crops of the reporter-positive trenches are a
%   cached stage ("reporter_stacks"), so later stages do not re-read the movie.
%
%   context fields
%     config, moviePath, movieName
%     cacheFolder, tableFolder, reportFolder, videoFolder, reviewFolder   (see output_folder)
%     registration, trenches (all), reporter (reporter-positive trenches), um (pixel size, µm)
%     movieInfo       metadata from open_movie (no file handle)
%     emissionNm, theorySigmaUm, theorySigmaPx   diffraction-limited spot size
%     stacks          struct array from read_trench_stacks, raw counts stored as single

arguments
    config struct
end
context.config = config;
context.moviePath = project_path(config.paths.input_movie);
[~, context.movieName] = fileparts(context.moviePath);
context.cacheFolder = output_folder(config, context.movieName, "cache");
context.tableFolder = output_folder(config, context.movieName, "tables");
context.reportFolder = output_folder(config, context.movieName, "reports");
context.videoFolder = output_folder(config, context.movieName, "videos");
context.reviewFolder = output_folder(config, context.movieName, "review");
if ~isfile(fullfile(context.cacheFolder, "trenches.mat"))
    error("analysis_context:noTrenches", ...
          "No trench result for %s. Run the 'register' stage first: run_pipeline(config, Stages=""register"").", context.movieName);
end

registrationFile = load(fullfile(context.cacheFolder, "registration.mat"));
trenchFile = load(fullfile(context.cacheFolder, "trenches.mat"));
context.registration = registrationFile.result;
context.trenches = trenchFile.result.trenches;
manual = fullfile(context.tableFolder, "trenches_manual.csv");
if isfile(manual), context.trenches = readtable(manual, "TextType", "string"); end
context.reporter = context.trenches(context.trenches.has_reporter_signal == 1, :);
context.um = context.registration.pixelSizeUm;

movie = open_movie(context.moviePath);
cleanup = onCleanup(@() close_movie(movie));
context.movieInfo = rmfield(movie, intersect(fieldnames(movie), ["reader", "metadata"]));

% Diffraction-limited spot: Gaussian sigma ~ 0.21 * lambda / NA (Zhang, Zerubia & Olivo-Marin 2007)
reporterIndex = find(movie.channelNames == config.channels.reporter, 1);
if isempty(reporterIndex)
    error("analysis_context:noChannel", "Reporter channel '%s' not in the movie (channels: %s). Set channels.reporter in the config.", ...
          config.channels.reporter, strjoin(movie.channelNames, ", "));
end
lambda = movie.emissionWavelengthNm(reporterIndex);
if isnan(lambda)
    lambda = config.puncta.emission_wavelength_nm_if_missing;
    if isempty(lambda)
        error("analysis_context:noWavelength", ...
              "Emission wavelength not in the file; set puncta.emission_wavelength_nm_if_missing in the config.");
    end
end
context.emissionNm = lambda;
context.theorySigmaUm = 0.21 * lambda / 1000 / movie.objective.numericalAperture;
context.theorySigmaPx = context.theorySigmaUm / context.um;

maskHalfWidthPx = config.puncta.mask_half_width_um / context.um;
inputs = struct("movieSha256", movie.sha256, "drift", context.registration.drift, ...
                "trenches", context.reporter, "channel", config.channels.reporter, ...
                "maskHalfWidthPx", maskHalfWidthPx);
context.stacks = run_stage("reporter_stacks", context.cacheFolder, inputs, ...
    @() asSingle(read_trench_stacks(movie, context.registration, context.reporter, ...
                 config.channels.reporter, MaskHalfWidthPx=maskHalfWidthPx)));
end


function stacks = asSingle(stacks)
% Raw counts are integers below 2^24, so single precision stores them exactly (half the memory).
for i = 1:numel(stacks), stacks(i).image = single(stacks(i).image); end
end
