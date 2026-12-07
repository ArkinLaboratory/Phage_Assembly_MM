function movie = open_movie(path)
%OPEN_MOVIE Open a microscopy file (e.g. Zeiss .czi) read-only, without loading the pixels.
%   movie = open_movie("data/raw/Classification_test.czi")
%
%   Returns a struct with everything read from the file's own metadata. Nothing is guessed:
%   a value the file does not contain is returned as NaN or "" and listed in movie.missing.
%
%   Pixels are read later, one plane at a time, with read_plane(movie, ...).
%   Call close_movie(movie) when done.
%
%   Fields
%     path, sha256        the file and its checksum (proves the raw file was not changed)
%     reader              Bio-Formats reader (Java object)
%     nPositions          number of imaging positions (Bio-Formats "series")
%     positions(p)        per position: sizeX, sizeY, nZ, nChannels, nFrames, pixelSizeUm,
%                         frameTimesS (nFrames x nChannels, seconds since the FIRST plane of the
%                         whole file, so positions share one clock)
%     sizeX ... frameTimesS   the same fields for position 1, for convenience
%     bitsPerPixel, pixelType
%     channelNames        1 x nChannels string (read from position 1)
%     emissionWavelengthNm, excitationWavelengthNm   1 x nChannels, NaN if not recorded
%     objective           struct: magnification, numericalAperture, immersion
%     missing             string list of metadata the file did not provide

arguments
    path (1,1) string
end
if ~isfile(path)
    error("open_movie:notFound", "File not found: %s", path);
end

reader = bfGetReader(char(path));
meta   = reader.getMetadataStore();

movie = struct();
movie.path        = string(path);
movie.sha256      = fileSha256(path);
movie.reader      = reader;
movie.nPositions  = reader.getSeriesCount();
movie.missing     = strings(0);

positions = struct([]);
for p = 1:movie.nPositions
    [positions, missing] = readPosition(reader, meta, p, positions);
    movie.missing = [movie.missing, missing];
end
% one clock for the whole file: time zero = earliest plane of any position
allTimes = [positions.frameTimesS];
if any(~isnan(allTimes(:)))
    zero = min(allTimes(:));
    for p = 1:movie.nPositions
        positions(p).frameTimesS = positions(p).frameTimesS - zero;
    end
end
movie.positions = positions;
for field = ["sizeX", "sizeY", "nZ", "nChannels", "nFrames", "pixelSizeUm", "frameTimesS"]
    movie.(field) = positions(1).(field);
end

reader.setSeries(0);
movie.bitsPerPixel = reader.getBitsPerPixel();
movie.pixelType   = string(char(loci.formats.FormatTools.getPixelTypeString(reader.getPixelType())));

% channel names
movie.channelNames = strings(1, movie.nChannels);
for c = 1:movie.nChannels
    name = meta.getChannelName(0, c - 1);
    if isempty(name)
        movie.missing(end+1) = sprintf("channel %d name", c);
    else
        movie.channelNames(c) = string(char(name));
    end
end
% emission / excitation wavelengths (nm), NaN where the file does not record them
movie.emissionWavelengthNm   = nan(1, movie.nChannels);
movie.excitationWavelengthNm = nan(1, movie.nChannels);
for c = 1:movie.nChannels
    movie.emissionWavelengthNm(c)   = lengthInNm(meta.getChannelEmissionWavelength(0, c - 1));
    movie.excitationWavelengthNm(c) = lengthInNm(meta.getChannelExcitationWavelength(0, c - 1));
end
movie.missing = unique(movie.missing, "stable");

% objective
movie.objective = struct("magnification", NaN, "numericalAperture", NaN, "immersion", "");
if meta.getInstrumentCount() > 0 && meta.getObjectiveCount(0) > 0
    movie.objective.magnification     = javaDouble(meta.getObjectiveNominalMagnification(0, 0));
    movie.objective.numericalAperture = javaDouble(meta.getObjectiveLensNA(0, 0));
    immersion = meta.getObjectiveImmersion(0, 0);
    if ~isempty(immersion), movie.objective.immersion = string(char(immersion.toString())); end
else
    movie.missing(end+1) = "objective";
end
end


function um = lengthInUm(lengthObject)
if isempty(lengthObject)
    um = NaN;
else
    um = lengthObject.value(ome.units.UNITS.MICROMETER).doubleValue();
end
end


function nm = lengthInNm(lengthObject)
if isempty(lengthObject)
    nm = NaN;
else
    nm = lengthObject.value(ome.units.UNITS.NANOMETER).doubleValue();
end
end


function value = javaDouble(javaNumber)
if isempty(javaNumber), value = NaN; else, value = javaNumber.doubleValue(); end
end


function hash = fileSha256(path)
% Streamed SHA-256, so large movies are never loaded whole into memory.
% The file is read in MATLAB (fread) and each chunk is passed to Java for hashing.
% (Do not let Java fill a MATLAB buffer: MATLAB passes arrays to Java by copy, so the
% MATLAB array would stay empty.)
digest = java.security.MessageDigest.getInstance("SHA-256");
fileId = fopen(path, "r");
cleanup = onCleanup(@() fclose(fileId));
while true
    chunk = fread(fileId, 2^24, "*int8");
    if isempty(chunk), break, end
    digest.update(chunk);
end
bytes = typecast(digest.digest(), "uint8");
hash  = string(lower(reshape(dec2hex(bytes, 2)', 1, [])));
end


function [positions, missing] = readPosition(reader, meta, p, positions)
% Sizes, pixel size and plane times of imaging position p (1-based).
missing = strings(0);
reader.setSeries(p - 1);
s = p - 1;                                         % OME metadata uses 0-based series ("Image") index
position.sizeX     = reader.getSizeX();
position.sizeY     = reader.getSizeY();
position.nZ        = reader.getSizeZ();
position.nChannels = reader.getSizeC();
position.nFrames   = reader.getSizeT();

position.pixelSizeUm = [lengthInUm(meta.getPixelsPhysicalSizeX(s)), lengthInUm(meta.getPixelsPhysicalSizeY(s))];
if any(isnan(position.pixelSizeUm))
    missing(end+1) = "physical pixel size";
end

position.frameTimesS = nan(position.nFrames, position.nChannels);
for plane = 0:meta.getPlaneCount(s) - 1
    deltaT = meta.getPlaneDeltaT(s, plane);
    if isempty(deltaT), continue, end
    t = meta.getPlaneTheT(s, plane).getValue() + 1;
    c = meta.getPlaneTheC(s, plane).getValue() + 1;
    position.frameTimesS(t, c) = deltaT.value(ome.units.UNITS.SECOND).doubleValue();
end
if all(isnan(position.frameTimesS), "all")
    missing(end+1) = "plane timestamps";
end
if isempty(positions), positions = position; else, positions(p) = position; end
end
