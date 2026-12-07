function image = read_plane(movie, frame, channel, options)
%READ_PLANE Read one image plane, or part of it, with its original pixel values.
%   image = read_plane(movie, frame, channel)
%   image = read_plane(movie, frame, "Phase", Position=2)
%   image = read_plane(movie, frame, "TaYFP", Rows=2000:2800, Columns=1:600)
%
%   frame, channel, Z and Position are 1-based. channel may be an index or a channel name.
%   Rows/Columns read only that rectangle from disk (contiguous ranges), which keeps memory
%   low for large movies. No scaling or type conversion is applied.

arguments
    movie struct
    frame (1,1) double {mustBeInteger, mustBePositive}
    channel
    options.Z (1,1) double {mustBeInteger, mustBePositive} = 1
    options.Position (1,1) double {mustBeInteger, mustBePositive} = 1
    options.Rows double = []
    options.Columns double = []
end

position = movie.positions(options.Position);
channel = channelIndex(movie, channel);
if frame > position.nFrames
    error("read_plane:frame", "Frame %d requested; position %d has %d frames.", frame, options.Position, position.nFrames);
end

rows = options.Rows;     if isempty(rows), rows = 1:position.sizeY; end
columns = options.Columns; if isempty(columns), columns = 1:position.sizeX; end
rows = rows(rows >= 1 & rows <= position.sizeY);
columns = columns(columns >= 1 & columns <= position.sizeX);

movie.reader.setSeries(options.Position - 1);
planeIndex = movie.reader.getIndex(options.Z - 1, channel - 1, frame - 1) + 1;
image = bfGetPlane(movie.reader, planeIndex, columns(1), rows(1), numel(columns), numel(rows));
end


function index = channelIndex(movie, channel)
if isstring(channel) || ischar(channel)
    index = find(movie.channelNames == string(channel), 1);
    if isempty(index)
        error("read_plane:noChannel", "No channel named %s. Channels: %s", ...
            channel, strjoin(movie.channelNames, ", "));
    end
else
    index = channel;
end
end
