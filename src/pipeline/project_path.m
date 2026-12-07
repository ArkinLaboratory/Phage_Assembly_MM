function path = project_path(varargin)
%PROJECT_PATH Absolute path inside the repository folder, wherever MATLAB was started from.
%   project_path("config", "default_config.json")  ->  "<repository>/config/default_config.json"
%   An argument that is already an absolute path is returned unchanged.
if nargin == 1 && isAbsolute(string(varargin{1}))
    path = string(varargin{1});
    return
end
pipelineFolder = fileparts(mfilename("fullpath"));         % <repository>/src/pipeline
repository = fileparts(fileparts(pipelineFolder));
path = string(fullfile(repository, varargin{:}));
end


function yes = isAbsolute(p)
yes = startsWith(p, "/") || startsWith(p, "~") || ~isempty(regexp(p, "^[A-Za-z]:[\\/]", "once"));
end
