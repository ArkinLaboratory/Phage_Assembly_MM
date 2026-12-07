function setup_project()
%SETUP_PROJECT Put Phage_Assembly_MM's code and Bio-Formats on the MATLAB path.
%   Run once per MATLAB session, from any folder:
%       run("<path to Phage_Assembly_MM>/setup_project.m")
%
%   Adds src/ (all subfolders), scripts/ and tests/ to the path, and Bio-Formats from
%   third_party/bfmatlab (not in git; get it with: sh scripts/fetch_bioformats.sh).

projectFolder = fileparts(mfilename("fullpath"));
bioformats = fullfile(projectFolder, "third_party", "bfmatlab");
if ~isfile(fullfile(bioformats, "bioformats_package.jar"))
    error("setup_project:noBioformats", ...
        "Bio-Formats not found in %s. Run 'sh scripts/fetch_bioformats.sh' in the project folder first.", bioformats);
end
addpath(projectFolder);
addpath(genpath(fullfile(projectFolder, "src")));
addpath(fullfile(projectFolder, "scripts"));
addpath(fullfile(projectFolder, "tests"));
addpath(bioformats);
bfCheckJavaPath();                    % adds bioformats_package.jar to the Java class path
bfInitLogging("WARN");                % hide Bio-Formats' debug messages, keep warnings
end
