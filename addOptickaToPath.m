function addOptickaToPath(addPTB)
% adds opticka to path from an explicit whitelist of code folders, so
% documentation, tests, Java sources and the CI harness stay off the search
% path. Also ensures other related code folders are present. When you add a
% new code folder to the repository, add it to pathFolders below or its
% functions will not be found.

% in general we do not want to add PTB paths as this is done by
% SetupPsychToolbox, but for CI tasks it may be necessary to at least have
% PTB functions available even when not "fully" setup.
if ~exist('addPTB','var'); addPTB = false; end

tt				= tic;
mpath			= path;
mpath			= strsplit(mpath, pathsep);
opath			= fileparts(mfilename('fullpath'));

%> the test runner puts <repo>/tests on the path itself and it has to stay
%> there: when a class fails part way through a run MATLAB may need to
%> reload later test classes by name, and with tests/ stripped the runner
%> dies with "Unrecognized function or variable 'SomeTest'" instead of
%> reporting the real failure. Remember it was there and restore it below.
testsPath		= fullfile(opath,'tests');
hadTests		= any(strcmpi(mpath,testsPath) | ...
	strncmpi(mpath,[testsPath filesep],numel(testsPath)+1));

%remove any old paths
opathesc		= regexptranslate('escape',opath);
oldPath			= ~cellfun(@isempty,regexpi(mpath,opathesc));
if any(oldPath)
	rmpath(mpath{oldPath});
end

% add new paths from an explicit whitelist: only folders holding runtime
% code go on the path. Documentation (help/, docs/), Java sources and jars
% (stimuli/lib), the unit tests (tests/) and the CI harness (ci/) are
% deliberately excluded. Folders are listed relative to the repository root;
% the root itself holds optickaRoot, optickaTest and optickaBehaviourTest so
% it is added as well.
pathFolders		= [ ...
	"analysis"
	"calibration"
	"communication"
	fullfile("communication","omniplex")
	fullfile("communication","omniplex","nex")
	fullfile("communication","omniplex","ReadPLX")
	"core"
	"CoreProtocols"
	"data"
	"eyetracker"
	"stimuli"
	"tools"
	"ui"];

folderPath		= fullfile(opath,pathFolders);
qExist			= isfolder(folderPath); %> a partial checkout should not error
if any(~qExist)
	warning('addOptickaToPath:missingFolder', ...
		'Whitelisted folder(s) not found in %s: %s', ...
		opath, strjoin(cellstr(pathFolders(~qExist)), ', '));
end
addPath			= cellstr([string(opath); folderPath(qExist)]);
addpath(addPath{:}); %> addpath does not accept a string array

% Define the parent folder and the string array of optional project folder names
% If they exist in the same folder that opticka is stored, add them to
% path.
parentFolder = fileparts(opath); % Adjust this to your actual parent folder
folderNames = ["Palamedes", "CageLab-Code", "matlab-jzmq", "matmoteGO", "PTBSimia", "liblsl-Matlab"];
if addPTB; folderNames = [folderNames "Psychtoolbox"]; end

% Loop through each folder name
for i = 1:length(folderNames)
	% Construct the full path for each folder
	folderPath = fullfile(parentFolder, folderNames(i));

	% Check if the folder exists
	if isfolder(folderPath)
		if strcmp(folderNames(i), "Psychtoolbox")
			%> PTB is a third-party tree we cannot whitelist, so keep an
			%> exclusion list for the folders inside it that hold docs, tests,
			%> images or version control data
			pathExceptions = ["/.git" "/.github" "/.vscode" ...
				"/adio" "/arduino" "photodiode" "/+uix" ...
				"/+zmq" "/+uiextras" "/tests" "/images" "/resources" ...
				"/media" "/legacy" "/html" "/doc" "ci/"];
			ptbPaths = strsplit(genpath(folderPath),pathsep);
			qAdd	 = contains(ptbPaths,pathExceptions); % true where exceptions match
			addpath(ptbPaths{~qAdd});
			fprintf('Additionally added to path with subfolders: %s\n', folderPath);
		elseif strcmp(folderNames(i), "liblsl-Matlab")
			%> liblsl-Matlab keeps its lsl_* .m files at the root and the
			%> compiled mex files in bin/, both of which must be on the path
			addpath(folderPath);
			binPath = fullfile(folderPath, "bin");
			if isfolder(binPath); addpath(binPath); end
			fprintf('Additionally added to path: %s (+ bin)\n', folderPath);
		else
			% Add the folder to the MATLAB path
			addpath(folderPath);
			fprintf('Additionally added to path: %s\n', folderPath);
		end
	end
end

% Save the changes to the path for future sessions
savepath;

%> restore the test folder after savepath so it is available for this
%> session (the runner needs it) without being persisted to pathdef
if hadTests
	addpath(testsPath);
end

fprintf('--->>> Added opticka to the MATLAB path in %.1f ms...\n',toc(tt)*1000);

