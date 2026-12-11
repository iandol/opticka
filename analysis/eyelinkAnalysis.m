% ========================================================================
%> @brief eyelinkAnalysis offers a set of methods to load, parse & plot raw EDF files. It
%> understands opticka trials (where EDF messages TRIALID start a trial and TRIAL_RESULT
%> ends a trial by default) so can parse eye data and plot it for trial groups.
%> You can also manually find microsaccades, and perform ROI/TOI filtering on the eye
%> movements.
%>
%> BINOCULAR SUPPORT: eyeUsed selects which eye(s) are analysed, using the EyeLink
%> identifiers LEFT_EYE (0), RIGHT_EYE (1) or BINOCULAR (2, the default). For a
%> binocular EDF both eyes are parsed into gxL/gyL/paL and gxR/gyR/paR, the
%> per-eye fixation and saccade events into fixationsL/fixationsR and
%> saccadesL/saccadesR (binocular EDFs contain one event per eye), and
%> microsaccades are detected per eye with the coincident events pooled by
%> binsacc/saccpar. The summary fields (gx, gy, pa, fixations, saccades) follow
%> the primary eye, LEFT unless only the right eye was recorded, so existing
%> analysis code keeps working unchanged.
%>
%> Copyright ©2014-2022 Ian Max Andolina — released: LGPL3, see LICENCE.md
% ========================================================================
classdef eyelinkAnalysis < analysisCore
	% eyelinkAnalysis offers a set of methods to load, parse & plot raw EDF files.
	properties
		%> file name
		file char									= ''
		%> directory
		dir char									= ''
		%> eye(s) to analyse, using the EyeLink eye identifiers:
		%> 0 = LEFT_EYE, 1 = RIGHT_EYE and 2 = BINOCULAR. BINOCULAR is
		%> the default: both eyes are analysed when the EDF contains both,
		%> falling back to the single recorded eye for monocular EDFs.
		%>
		%> The summary trial fields (gx, gy, pa, fixations, saccades)
		%> follow the left eye when both eyes are analysed (the right eye
		%> when only the right eye was recorded), while the per-eye fields
		%> (gxL/gxR, gyL/gyR, fixationsL/fixationsR, ...) always carry
		%> both eyes.
		eyeUsed double								= 2
		%> which EDF message contains the trial start tag
		trialStartMessageName char					= 'TRIALID'
		%> which EDF message contains the variable name or value
		variableMessageName char					= 'TRIALID'
		%> the EDF message name to start measuring stimulus presentation,
		%> and this is the 0 time in the analysis by default, can be
		%> overridden by send SYNCTIME or rtOverrideMessage
		rtStartMessage char							= 'END_FIX'
		%> EDF message name to end the stimulus presentation or subject repsonse
		rtEndMessage char							= 'END_RT'
		%> EDF message name to signal end of the trial, also parses a passed number, so
		%> e.g. "TRIAL_RESULT -1" sets the trial.result to -1, these are used to label trials
		%> as correct, incorrect, breakfix etc.
		trialEndMessage char						= 'TRIAL_RESULT'
		%> override the rtStart time with a custom message?
		rtOverrideMessage char						= 'SYNCTIME'
		%> minimum saccade distance in degrees
		minSaccadeDistance double					= 1.0
		%> relative velocity threshold
		VFAC double									= 5
		%> minimum saccade duration
		MINDUR double								= 2  %equivalent to 6 msec at 500Hz sampling rate  (cf E&R 2006)
		%> the temporary experiement structure which contains the eyePos recorded from opticka
		tS struct
		%> exclude incorrect trials when indexing (trials contain an idx and correctedIdx value and you can use either)
		excludeIncorrect logical					= false
		%> region of interest?
		ROI double									= [ ]
		%> time of interest?
		TOI double									= [ ]
		%> verbose output?
		verbose										= false
		%> screen resolution
		pixelsPerCm double							= 32
		%> screen distance
		distance double								= 57.3
		%> conversion pupil size to mm? true/false | calibration value | measured
		%> diameter
		useDiameter = {false, 9250, 8}
		%> screen resolution
		resolution									= [ 1920 1080 ]
		%> NystromHolmqvist2010 saccade classifier parameters struct
		ETparams
		%TRIAL_RESULT message values, optional but tags trials with these identifiers.
		correctValue double							= 1
		incorrectValue double						= -5
		breakFixValue double						= -1
	end

	properties (Hidden = true)
		%occasionally we have some trials in the EDF not in the plx, this prunes them out
		trialsToPrune double						= []
		%> these are used for spikes spike saccade time correlations
		rtLimits double
		rtDivision double
		%> trial list from the saved behavioural data, used to fix trial name bug in old files
		trialOverride struct
		%> screen X center in pixels
		xCenter double								= 640
		%> screen Y center in pixels
		yCenter double								= 512
		%>57.3 bug override
		override573									= false
		%> downsample the data for plotting
		downSample logical							= true
		excludeTrials								= []
	end

	properties (SetAccess = private, GetAccess = public)
		%> have we parsed the EDF yet?
		isParsed logical							= false
		%> eye(s) physically present in the EDF, using the EyeLink eye
		%> identifiers: 0 = LEFT_EYE, 1 = RIGHT_EYE, 2 = BINOCULAR
		%> (both eyes recorded) or -1 if not yet known.
		eyeAvailable double							= -1
		%> eye(s) actually analysed, after resolving eyeUsed against
		%> eyeAvailable: 0 = LEFT_EYE, 1 = RIGHT_EYE or 2 = BINOCULAR
		eyeUsedResolved double						= -1
		%> sample rate
		sampleRate double							= 250
		%> raw data
		raw struct
		%> inidividual trials
		trials struct
		%> eye data parsed into invdividual variables
		vars struct
		%> the trial variable identifier, negative values were breakfix/incorrect trials
		trialList double
		%> correct trials indices
		correct struct								= struct()
		%> breakfix trials indices
		breakFix struct								= struct()
		%> incorrect trials indices
		incorrect struct							= struct()
		%> unknown trials indices
		unknown struct								= struct()
		%> the display dimensions parsed from the EDF
		display double
		%> other display info parsed from the EDF
		otherinfo struct							= struct()
		%> for some early EDF files, there is no trial variable ID so we
		%> recreate it from the other saved data
		needOverride logical						= false;
		%>ROI info
		ROIInfo
		%>TOI info
		TOIInfo
		%> does the trial variable list match the other saved data?
		validation struct
	end

	properties (Dependent = true, SetAccess = private)
		%> pixels per degree calculated from pixelsPerCm and distance
		ppd
	end

	properties (Constant, Hidden = true)
		EVENT_TYPES = struct('STARTPARSE', 1, ... 	% /* these only have time and eye data */
			'ENDPARSE', 2, ...
			'BREAKPARSE', 10, ...
			'STARTBLINK', 3, ...    % /* and by "read" data item */
			'ENDBLINK', 4, ...    % /* all use IEVENT format */
			'STARTSACC', 5, ...
			'ENDSACC', 6, ...
			'STARTFIX', 7, ...
			'ENDFIX', 8, ...
			'FIXUPDATE', 9, ...
			'STARTSAMPLES', int16(15), ...  % /* start of events in block */
			'ENDSAMPLES', int16(16), ...  % /* end of samples in block */
			'STARTEVENTS', int16(17), ...  % /* start of events in block */
			'ENDEVENTS', int16(18), ...  % /* end of events in block */
			'MESSAGEEVENT', int16(24), ...  % /* user-definable text or data */
			'BUTTONEVENT', int16(25), ...  % /* button state change */
			'INPUTEVENT', int16(28), ...  % /* change of input port */
			'LOST_DATA_EVENT', hex2dec('3F'));   %/* NEW: Event flags gap in data stream */
		RECORDING_STATES    = struct('START', 1, 'END', 0);
		%> EyeLink eye identifiers, exactly as defined in eye_data.h and
		%> returned by Eyelink('EyeAvailable'). They are 0-based, so the
		%> MATLAB row index into a per-eye array (FSAMPLE.gx) is eye + 1.
		%> Note that RECORDINGS.eye uses a different 1-based encoding:
		%> 1 = LEFT, 2 = RIGHT, 3 = BOTH.
		EYES                = struct('LEFT', 0, 'RIGHT', 1, 'BINOCULAR', 2);
		%> human readable eye names, index with eye + 1
		EYE_NAMES           = {'LEFT','RIGHT','BINOCULAR'};
		PUPIL               = struct('AREA', 0, 'DIAMETER', 1);
		MISSING_DATA_VALUE  = -32768;
		%> the EDF API does not always use MISSING_DATA for gaze that was
		%> never tracked: some recordings return ~1e8 (the ASC shows '.'),
		%> with pupil 0. Any coordinate beyond this is treated as missing —
		%> real gaze is in screen pixels, nowhere near 1e7.
		NO_DATA_LIMIT       = 1e7;
	end

	properties (SetAccess = private, GetAccess = private)
		%> pixels per degree calculated from pixelsPerCm and distance (cache)
		ppd_
		%> allowed properties passed to object upon construction
		allowedProperties = {'correctValue', 'incorrectValue', 'breakFixValue', ...
			'trialStartMessageName', 'variableMessageName', 'trialEndMessage', 'file', 'dir', ...
			'verbose', 'pixelsPerCm', 'distance', 'xCenter', 'yCenter', 'rtStartMessage', 'minSaccadeDistance', ...
			'rtEndMessage', 'trialOverride', 'rtDivision', 'rtLimits', 'tS', 'ROI', 'TOI', 'VFAC', 'MINDUR',...
			'baselineWindow','measureRange','plotRange','eyeUsed','useDiameter','resolution'}
		trialsTemplate = {'variable','variableMessageName','idx','correctedIndex','time',...
			'times','gx','gy','hx','hy','pa',...
			'gxL','gyL','paL','hxL','hyL','gxR','gyR','paR','hxR','hyR',...
			'rt','rtoverride','fixations','nfix','saccades','nsacc','saccadeTimes',...
			'fixationsL','fixationsR','saccadesL','saccadesR','nfixL','nfixR','nsaccL','nsaccR',...
			'firstSaccade','uuid','result','correct','breakFix','incorrect','unknown',...
			'messages','sttime','entime','totaltime','startsampletime','endsampletime',...
			'timeRange','rtstarttime','rtstarttimeOLD','rtendtime','synctime','deltaT',...
			'rttime','msacc','msaccL','msaccR','sampleSaccades',...
			'microSaccades','microSaccadesL','microSaccadesR','radius','radiusL','radiusR',...
			'dataL','dataR','binocSaccades','monocularL','monocularR'}
	end

	methods
		% ===================================================================
		%> @brief
		%>
		% ===================================================================
		function me = eyelinkAnalysis(varargin)
			args = optickaCore.addDefaults(varargin,struct('name','eyelinkAnal',...
				'measureRange',[-0.4 1],'plotRange',[-0.5 1],...
				'baselineWindow',[]));
			me = me@analysisCore(args); %superclass constructor
			me.parseArgs(args, me.allowedProperties);

			if isempty(me.file) || isempty(me.dir)
				[f,p]=uigetfile('*.edf','Load EDF File:');
				if ischar(f); me.file = f; me.dir = p; end
			end
			me.ppd; %cache our initial ppd_
			x = which('defaultParameters.m');
			if isempty(x)
				warning('Please add NystromHolmqvist2010 to the path for full functionality!')
			else
				p = fileparts(x);
				addpath(genpath([p filesep 'function_library']));
				addpath(genpath([p filesep 'post-process']));
			end
			if isempty(me.ETparams) && ~isempty(which('defaultParameters.m'))
				me.ETparams = defaultParameters;
				me.ETparams.extraCut             = [0 0];
				me.ETparams.qInterpMissingPos    = true;
				me.ETparams.cutPosTraceMode      = 1;
				me.ETparams.cutVelTraceMode      = 1;
				me.ETparams.cutSaccadeSkipWindow = 1;
				me.ETparams.samplingFreq = me.sampleRate;
				me.ETparams.screen.resolution              = [ me.resolution(1) me.resolution(2) ];
				me.ETparams.screen.size                    = [ me.resolution(1)/me.pixelsPerCm/100 me.resolution(2)/me.pixelsPerCm/100 ];
				me.ETparams.screen.viewingDist             = me.distance/100;
				me.ETparams.screen.dataCenter              = [ me.resolution(1)/2 me.resolution(2)/2 ];
				me.ETparams.screen.subjectStraightAhead    = [ me.resolution(1)/2 me.resolution(2)/2 ];
				me.ETparams.data.alsoStoreComponentDerivs  = true;
				me.ETparams.data.detrendWithMedianFilter   = true;
				me.ETparams.data.applySaccadeTemplate      = true;
				me.ETparams.data.minDur                    = 100;
				me.ETparams.fixation.doClassify            = true;
				me.ETparams.blink.replaceWithInterp        = true;
				me.ETparams.blink.replaceVelWithNan        = true;
			end
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function setRaw(me, raw)
		%> @fn setRaw
		%> @brief inject an edfmex-style data structure instead of reading
		%> an EDF file. Useful to re-analyse cached data or to unit test
		%> the parser with synthetic data.
		%>
		%> @param raw structure with FSAMPLE, FEVENT, RECORDINGS and HEADER
		% ===================================================================
			if ~isstruct(raw) || ~isfield(raw,'FSAMPLE') || ~isfield(raw,'FEVENT')
				warning('eyelinkAnalysis:setRaw', 'raw must contain FSAMPLE and FEVENT');
				return
			end
			me.raw = raw;
			me.isParsed = false;
			me.eyeAvailable = -1;
			me.eyeUsedResolved = -1;
			normaliseSentinels(me);
			if isfield(me.raw,'RECORDINGS') && ~isempty(me.raw.RECORDINGS) ...
					&& isnumeric(me.raw.RECORDINGS(1).sample_rate)
				me.sampleRate = double(me.raw.RECORDINGS(1).sample_rate);
			end
			detectAvailableEyes(me);
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function load(me,force)
			if ~exist('force','var');force=false;end
			if isempty(me.file)
				warning('No EDF file specified...');
				return
			end
			tmain = tic;
			if isempty(me.raw) || force == true
				oldpath = pwd;
				cd(me.dir)
				%> edfmex used to copy the name it is given into a fixed-size
				%> buffer, aborting MATLAB ("stack smashing detected") for long
				%> paths. The mex shipped here was rebuilt from patched upstream
				%> source (UT-VisionMotionDecision/edfmex, see CHANGELOG), but
				%> older binaries are not, so hand a long name to a short
				%> symlink: O(1) and it never copies a large EDF
				fname = me.file;
				tmpFile = '';
				if numel(fname) > 90
					%> the link target must be absolute: a relative target
					%> resolves against /tmp, not the current folder
					srcPath = fullfile(me.dir,fname);
					if exist(srcPath,'file') ~= 2; srcPath = fname; end
					tmpFile = [tempname '.edf'];
					if isunix
						ok = system(sprintf('ln -sf "%s" "%s"', srcPath, tmpFile)) == 0;
					else
						ok = copyfile(srcPath, tmpFile);
					end
					if ok
						fname = tmpFile;
					else
						tmpFile = '';
					end
				end
				me.raw = edfmex(fname);
				if ~isempty(tmpFile)
					%> keep the real name in the returned structure
					if isfield(me.raw,'FILENAME'); me.raw.FILENAME = me.file; end
					delete(tmpFile);
				end
				normaliseSentinels(me);
				if isfield(me.raw,'RECORDINGS') && ~isempty(me.raw.RECORDINGS) ...
						&& isnumeric(me.raw.RECORDINGS(1).sample_rate)
					me.sampleRate = double(me.raw.RECORDINGS(1).sample_rate);
				end
				%> work out which eye(s) this EDF contains and resolve
				%> the requested eyeUsed against what is available
				detectAvailableEyes(me);
				convertPupil(me);
				fprintf('\n');
				cd(oldpath)
			end
			fprintf('<strong>:#:</strong> Loading Raw EDF Data took <strong>%.2f secs</strong>\n',toc(tmain));
		end

		% ===================================================================
		%> @brief convert pupil area to an estimated diameter in mm using
		%> the calibration values in me.useDiameter. Only real pupil values
		%> are converted: MISSING_DATA (-32768) and zero pupil samples
		%> during a blink are left untouched, otherwise sqrt() would return
		%> complex numbers.
		% ===================================================================
		function convertPupil(me)
			if isempty(me.useDiameter) || ~me.useDiameter{1}
				return
			end
			if ~isfield(me.raw,'FSAMPLE') || ~isfield(me.raw.FSAMPLE,'pa')
				return
			end
			fprintf('<strong>:#:</strong> Correcting pupil size using %.2f for a artificial size of %.2fmm\n', ...
				me.useDiameter{2}, me.useDiameter{3});
			pa = double(me.raw.FSAMPLE.pa);
			ok = pa > 0;
			pa(ok) = analysisCore.pupilConversion(pa(ok), me.useDiameter{2}, me.useDiameter{3});
			me.raw.FSAMPLE.pa = pa;
		end

		% ===================================================================
		%> @brief replace the EDF API's no-data sentinel with MISSING_DATA
		%>
		%> Gaze the tracker never acquired is not always returned as
		%> MISSING_DATA (-32768): some recordings carry ~1e8 for the x and y
		%> of both eyes (the ASC converter prints '.' for the same samples)
		%> with a pupil of 0. Left alone those values become astronomical
		%> pixel coordinates and poison means, standard deviations and the
		%> velocity computation, so they are mapped onto MISSING_DATA which
		%> every downstream stage already understands.
		% ===================================================================
		function normaliseSentinels(me)
			if ~isfield(me.raw,'FSAMPLE'); return; end
			flds = {'gx','gy','hx','hy'};
			for i = 1:numel(flds)
				if ~isfield(me.raw.FSAMPLE,flds{i}); continue; end
				v = double(me.raw.FSAMPLE.(flds{i}));
				bad = abs(v) > me.NO_DATA_LIMIT;
				if any(bad(:))
					v(bad) = me.MISSING_DATA_VALUE;
					me.raw.FSAMPLE.(flds{i}) = v;
				end
			end
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function parseSimple(me)
			if isempty(me.raw); me.load(); end
			me.isParsed = false;
			tmain = tic;
			parseEvents(me);
			parseAsVars(me);
			if isempty(me.trials)
				warning('---> eyelinkAnalysis.parseSimple: Could not parse trials, only raw data available!');
				me.isParsed = false;
			else
				me.isParsed = true;
			end
			fprintf('Simple Parsing of EDF Trials took <strong>%.2f secs</strong>\n',toc(tmain));
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function parse(me)
			if isempty(me.raw); me.load(); end
			me.isParsed = false;
			tmain = tic;
			parseEvents(me);
			if ~isempty(me.trialsToPrune)
				me.pruneTrials(me.trialsToPrune);
			end
			parseAsVars(me);
			parseSecondaryEyePos(me);
			parseFixationPositions(me);
			parseSaccades(me);
			me.isParsed = true;
			fprintf('\tOverall Parsing of EDF Trials took <strong>%.2f secs</strong>\n',toc(tmain));
		end

		% ===================================================================
		%> @brief parse saccade related data
		%>
		%> @param
		%> @return
		% ===================================================================
		function parseSaccades(me)
			parseROI(me);
			parseTOI(me);
			computeMicrosaccades(me);
			computeFullSaccades(me);
		end

		% ===================================================================
		%> @brief remove trials from correct list that did not use a rt start or end message
		%>
		%> @param
		%> @return
		% ===================================================================
		function pruneNonRTTrials(me)
			for i = 1:length(me.trials)
				if isnan(me.trials(i).rtstarttime) || isnan(me.trials(i).rtendtime)
					me.trials(i).correct = false;
					me.trials(i).incorrect = true;
				end
			end
			me.correct.idx = find([me.trials.correct] == true);
			me.correct.saccTimes = [me.trials(me.correct.idx).firstSaccade];
			tr = [me.trials(me.correct.idx).timeRange];
			tr = reshape(tr,[2,length(me.correct.idx)])';
			me.correct.timeRange = tr;
			me.incorrect.idx = find([me.trials.incorrect] == true);
			me.incorrect.saccTimes = [me.trials(me.incorrect.idx).firstSaccade];
		end

		% ===================================================================
		%> @brief update correct index list
		%>
		%> @param
		%> @return
		% ===================================================================
		function updateCorrectIndex(me,idx)
			if max(idx) > length(me.trials)
				warning('Your custom index exceeds the number of trials!')
				return
			end
			if min(idx) < 1
				warning('Your custom index includes values less than 1!')
				return
			end

			me.correct.idx = idx;
			me.correct.saccTimes = [me.trials(me.correct.idx).firstSaccade];
			tr = [me.trials(me.correct.idx).timeRange];
			tr = reshape(tr,[2,length(me.correct.idx)])';
			me.correct.timeRange = tr;
			me.correct.isCustomIdx = true;

			for i = me.correct.idx
				me.trials(i).correct = true;
				me.trials(i).incorrect = false;
			end
		end

		% ===================================================================
		%> @brief prunetrials -- very rarely (n=1) we lose a trial strobe in the plexon data and
		%> thus when we try to align the plexon trial index and EDF trial index they are off-by-one,
		%> this function is used once the index of the trial is know to prune it out of the EDF data
		%> set and recalculate the indexes.
		%>
		%> @param
		%> @return
		% ===================================================================
		function pruneTrials(me,num)
			me.trials(num) = [];
			me.trialList(num) = [];
			me.correct.idx = find([me.trials.correct] == true);
			me.correct.saccTimes = [me.trials(me.correct.idx).firstSaccade];
			tr = [me.trials(me.correct.idx).timeRange];
			tr = reshape(tr,[2,length(me.correct.idx)])';
			me.correct.timeRange = tr;
			me.breakFix.idx = find([me.trials.breakFix] == true);
			me.breakFix.saccTimes = [me.trials(me.breakFix.idx).firstSaccade];
			me.incorrect.idx = find([me.trials.incorrect] == true);
			me.incorrect.saccTimes = [me.trials(me.incorrect.idx).firstSaccade];
			for i = num:length(me.trials)
				me.trials(i).correctedIndex = me.trials(i).correctedIndex - 1;
			end
			fprintf('Pruned %i trials from EDF trial data \n',num)
		end

		% ===================================================================
		%> @brief give a list of trials and it will plot both the raw eye position and the
		%> events
		%>
		%> @param
		%> @return
		% ===================================================================
		function plotRaw(me)
			if isempty(me.raw); return; end
			%> make sure we know which eye(s) this file contains
			if me.eyeAvailable < 0; detectAvailableEyes(me); else; resolveEye(me); end
			t = double(me.raw.FSAMPLE.time - me.raw.FSAMPLE.time(1));
			t = t / 1e3;
			%> FSAMPLE rows are 1 = LEFT_EYE, 2 = RIGHT_EYE
			gxL = double(me.raw.FSAMPLE.gx(me.EYES.LEFT + 1,:));
			gyL = double(me.raw.FSAMPLE.gy(me.EYES.LEFT + 1,:));
			paL = double(me.raw.FSAMPLE.pa(me.EYES.LEFT + 1,:));
			gxR = double(me.raw.FSAMPLE.gx(me.EYES.RIGHT + 1,:));
			gyR = double(me.raw.FSAMPLE.gy(me.EYES.RIGHT + 1,:));
			paR = double(me.raw.FSAMPLE.pa(me.EYES.RIGHT + 1,:));
			%> hide MISSING_DATA so the traces stay in a sensible range
			gxL(gxL == me.MISSING_DATA_VALUE) = NaN;
			gyL(gyL == me.MISSING_DATA_VALUE) = NaN;
			paL(paL == me.MISSING_DATA_VALUE) = NaN;
			gxR(gxR == me.MISSING_DATA_VALUE) = NaN;
			gyR(gyR == me.MISSING_DATA_VALUE) = NaN;
			paR(paR == me.MISSING_DATA_VALUE) = NaN;
			binoc = me.eyeAvailable == me.EYES.BINOCULAR;
			handle=figure('Name',me.raw.FILENAME,'Color',[1 1 1],'NumberTitle','off',...
				'Papertype','a4','PaperUnits','centimeters',...
				'PaperOrientation','landscape');
			figpos(1,[0.95 0.75],1,'%');
			p = tiledlayout(4,1,'TileSpacing','compact','Padding','compact');
			ax(1) = nexttile;
			plot(t,gxL,'k'); hold on;
			if binoc; plot(t,gxR,'r'); legend({'LEFT','RIGHT'}); end
			axis tight
			title(me.raw.FILENAME,'Interpreter','none')
			ylabel('X Position');
			ax(2) = nexttile;
			plot(t,gyL,'k'); hold on;
			if binoc; plot(t,gyR,'r'); end
			axis tight
			ylabel('Y Position');
			ax(3) = nexttile;
			plot(t,paL,'k'); hold on;
			if binoc; plot(t,paR,'r'); end
			axis tight
			ylabel('Pupil');
			xlabel('Time (s)');
			ax(4) = nexttile;
			box on;
			ylim(ax(4),[0 20]);
			ylabel('Messages')
			linkaxes(ax,'x');
			for i = 1:length(me.raw.FEVENT)
				x = double(me.raw.FEVENT(i).sttime - me.raw.FSAMPLE.time(1)) / 1e3;
				yy = 20 * rand;
				text(x,yy,{me.raw.FEVENT(i).codestring,me.raw.FEVENT(i).message},'FontSize',5);
			end
		end

		% ===================================================================
		%> @brief give a list of trials and it will plot both the raw eye position and the
		%> events
		%>
		%> @param
		%> @return
		% ===================================================================
		function handle = plot(me,select,type,seperateVars,name,handle)
			% plot(me,select,type,seperateVars,name,handle)
			if ~exist('select','var') || ~isnumeric(select); select = []; end
			if ~exist('type','var') || isempty(type); type = 'all'; end
			if ~exist('seperateVars','var') || ~islogical(seperateVars); seperateVars = false; end
			if ~exist('name','var') || isempty(name)
				if isnumeric(select) && length(select) > 1
					name = ['opticka: ' me.file ' | Select: ' num2str(length(select)) ' trials'];
				else
					name = ['opticka: ' me.file ' | Select: ' num2str(select)];
				end
			end
			if ~exist('handle','var'); handle = []; end
			if isnumeric(select) && ~isempty(select)
				idx = select;
				type = '';
				idxInternal = false;
			else
				switch lower(type)
					case 'correct'
						idx = me.correct.idx;
					case 'breakfix'
						idx = me.breakFix.idx;
					case 'incorrect'
						idx = me.incorrect.idx;
					otherwise
						idx = 1:length(me.trials);
				end
				idxInternal = true;
			end
			idx = setdiff(idx, me.excludeTrials);
			if isempty(idx)
				fprintf('No trials were selected to plot...\n')
				return
			end
			if seperateVars == true && isempty(select)
				vars = unique([me.trials(idx).id]);
				for j = vars
					me.plot(j,type,false);
					drawnow;
				end
				return
			end
			if isempty(handle)
				handle=figure('Name',name,'Color',[1 1 1],'NumberTitle','off',...
					'Papertype','a4','PaperUnits','centimeters',...
					'PaperOrientation','landscape');
				figpos(1,[0.6 0.85],1,'%');
			end
			figure(handle);
			p = tiledlayout(3,2,'TileSpacing','compact','Padding','compact');
			
			a = 1;
			stdex = [];
			meanx = [];
			meany = [];
			stdey = [];
			sacc = [];
			xvals = [];
			yvals = [];
			tvals = {};
			medx = [];
			medy = [];
			early = 0;
			mS = [];

			if length(me.vars) > 1
				map = me.optimalColours(length(me.vars));
				for i = 1:length(me.vars)
					varidx(i) = str2num(me.vars(i).name);
				end
			else
				map = me.optimalColours(1);
				varidx(1) = 1;
			end

			if isempty(select)
				thisVarName = 'ALL';
			elseif length(select) > 1
				thisVarName = 'SELECTION';
			else
				thisVarName = ['VAR' num2str(select)];
			end

			maxv = 1;
			me.ppd;
			if ~isempty(me.TOI)
				t1 = me.TOI(1); t2 = me.TOI(2);
			else
				t1 = me.baselineWindow(1); t2 = me.baselineWindow(2);
			end

			for i = idx
				if idxInternal == true %we're using the eyelink index which includes incorrects
					f = i;
				elseif me.excludeIncorrect %we're using an external index which excludes incorrects
					f = find([me.trials.correctedIndex] == i);
				else
					f = find([me.trials.idx] == i);
				end
				if isempty(f); continue; end

				thisTrial = me.trials(f(1));
				tidx = find(varidx==thisTrial.variable);

				if thisTrial.variable == 1010 || isempty(me.vars) %early edf files were broken, 1010 signifies this
					c = rand(1,3);
				else
					c = map(tidx,:);
				end

				if isempty(select) || length(select) > 1 || ~isempty(intersect(select,idx))

				else
					continue
				end

				t = thisTrial.times / 1e3; %convert to seconds
				ix = find((t >= me.measureRange(1)) & (t <= me.measureRange(2)));
				ip = find((t >= me.plotRange(1)) & (t <= me.plotRange(2)));
				tm = t(ix);
				tp = t(ip);
				xa = thisTrial.gx / me.ppd_;
				ya = thisTrial.gy / me.ppd_;
				lim = 30; %max degrees in data
				xa(xa < -lim) = NaN; xa(xa > lim) = NaN; 
				ya(ya < -lim) = NaN; ya(ya > lim) = NaN;
				pupilAll = thisTrial.pa;
				
				%x = xa(ix);
				%y = ya(ix);
				%pupilMeasure = pupilAll(ix);
				
				xp = xa(ip);
				yp = ya(ip);
				pupilPlot = pupilAll(ip);
				
				if me.downSample && me.sampleRate > 500
					ds = floor(me.sampleRate/200);
					drop = circshift(logical(mod(1:length(tp), ds)), -(ds-1)); %downsample every N as less points to draw
					tp(drop) = [];
					xp(drop) = [];
					yp(drop) = [];
					pupilPlot(drop) = [];
				else
					drop = false(size(tp));
				end

				%> when both eyes were recorded, overlay the right eye as a
				%> dashed line in the same colour so the two traces can be
				%> compared directly
				if me.eyeAvailable == me.EYES.BINOCULAR
					xaR = thisTrial.gxR / me.ppd_;
					yaR = thisTrial.gyR / me.ppd_;
					xaR(xaR < -lim) = NaN; xaR(xaR > lim) = NaN;
					yaR(yaR < -lim) = NaN; yaR(yaR > lim) = NaN;
					xpR = xaR(ip);
					ypR = yaR(ip);
					pupilR = thisTrial.paR(ip);
					xpR(drop) = []; ypR(drop) = []; pupilR(drop) = [];
				else
					xpR = []; ypR = []; pupilR = [];
				end

				ax = nexttile(1);
				hold on;
				plot(xp, yp,'k-','Color',c,'LineWidth',1,'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable],'ButtonDownFcn', @clickMe);
				if ~isempty(xpR)
					%> right eye overlay for binocular files
					plot(xpR, ypR,'k--','Color',c,'LineWidth',0.75, ...
						'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable],'ButtonDownFcn', @clickMe);
				end
				if isfield(thisTrial,'microSaccades') & ~isnan(thisTrial.microSaccades) & ~isempty(thisTrial.microSaccades)
					for jj = 1: length(thisTrial.microSaccades)
						if thisTrial.microSaccades(jj) >= me.plotRange(1) && thisTrial.microSaccades(jj) <= me.plotRange(2)
							midx = me.findNearest(tp,thisTrial.microSaccades(jj));
							plot(xp(midx),yp(midx),'ko','Color',c,'MarkerSize',6,'MarkerEdgeColor',[0 0 0],...
								'MarkerFaceColor',c,'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable thisTrial.microSaccades(jj)],'ButtonDownFcn', @clickMe);
						end
					end
				end
				
				ax = nexttile(2);
				hold on;
				plot(tp,abs(xp),'k-','Color',c,'MarkerSize',3,'MarkerEdgeColor',c,...
					'MarkerFaceColor',c,'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable],'ButtonDownFcn', @clickMe);
				plot(tp,abs(yp),'k.-','Color',c,'MarkerSize',3,'MarkerEdgeColor',c,...
					'MarkerFaceColor',c,'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable],'ButtonDownFcn', @clickMe);
				if ~isempty(xpR)
					%> right eye overlay for binocular files
					plot(tp,abs(xpR),'--','Color',c,'LineWidth',0.75);
					plot(tp,abs(ypR),':','Color',c,'LineWidth',0.75);
				end
				maxv = max([maxv, max(abs(xp)), max(abs(yp))]) + 0.1;
				if isfield(thisTrial,'microSaccades') & ~isnan(thisTrial.microSaccades) & ~isempty(thisTrial.microSaccades)
					if any(thisTrial.microSaccades >= me.plotRange(1) & thisTrial.microSaccades <= me.plotRange(2))
						plot(thisTrial.microSaccades,-0.1,'ko','Color',c,'MarkerSize',4,'MarkerEdgeColor',[0 0 0],...
							'MarkerFaceColor',c,'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable],'ButtonDownFcn', @clickMe);
					end
				end

				ax = nexttile(5);
				hold on;
				for fix=1:length(thisTrial.fixations)
					f=thisTrial.fixations(fix);
					ti = double(f.time)/1e3; le = double(f.length)/1e3;
					if ti >= me.plotRange(1)-0.1 && ti+le <= me.plotRange(2)+0.1
						plot3([ti ti+le],[f.gstx f.genx],[f.gsty f.geny],'k-o',...
						'LineWidth',1,'MarkerSize',5,'MarkerEdgeColor',[0 0 0],...
						'MarkerFaceColor',c,'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable],...
						'ButtonDownFcn', @clickMe)
					end
				end
				for sac=1:length(thisTrial.saccades)
					s=thisTrial.saccades(sac);
					ti = double(s.time)/1e3; le = double(s.length)/1e3;
					if ti >= me.plotRange(1)-0.1 && ti+le <= me.plotRange(2)+0.1
						plot3([ti ti+le],[s.gstx s.genx],[s.gsty s.geny],'r-o',...
						'LineWidth',1.5,'MarkerSize',5,'MarkerEdgeColor',[1 0 0],...
						'MarkerFaceColor',c,'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable],...
						'ButtonDownFcn', @clickMe)
					end
				end
				
				ax = nexttile(6);
				hold on;
				plot(tp,pupilPlot,'Color',c, 'UserData',[thisTrial.idx thisTrial.correctedIndex thisTrial.variable],'ButtonDownFcn', @clickMe);
				if ~isempty(pupilR)
					%> right eye pupil for binocular files
					plot(tp,pupilR,'--','Color',c,'LineWidth',0.75);
				end
				
				idxt = find(t >= t1 & t <= t2);

				tvals{a} = t(idxt);
				xvals{a} = xa(idxt);
				yvals{a} = ya(idxt);
				if isfield(thisTrial,'firstSaccade') && thisTrial.firstSaccade > 0
					sacc = [sacc double(thisTrial.firstSaccade)/1e3];
				end
				meanx = [meanx mean(xa(idxt))];
				meany = [meany mean(ya(idxt))];
				medx = [medx median(xa(idxt))];
				medy = [medy median(ya(idxt))];
				stdex = [stdex std(xa(idxt))];
				stdey = [stdey std(ya(idxt))];

				udt = [thisTrial.idx thisTrial.correctedIndex thisTrial.variable];
				
				ax = nexttile(3);
				hold on;
				plot(meanx(end), meany(end),'ko','Color',c,'MarkerSize',6,'MarkerEdgeColor',[0 0 0],...
					'MarkerFaceColor',c,'UserData', udt,'ButtonDownFcn', @clickMe);

				ax = nexttile(4);
				hold on;
				plot3(meanx(end), meany(end),a,'ko','Color',c,'MarkerSize',6,'MarkerEdgeColor',[0 0 0],...
					'MarkerFaceColor',c,'UserData', udt,'ButtonDownFcn', @clickMe);
				a = a + 1;

			end

			display = me.display / me.ppd_;

			ah = nexttile(1);
			ah = gca; ah.ButtonDownFcn = @spawnMe;
			ah.DataAspectRatio = [1 1 1];
			axis equal;
			axis ij;
			grid on;
			box on;
			axis(round([-display(1)/2 display(1)/2 -display(2)/2 display(2)/2]));
			title(ah,[thisVarName upper(type) ': X vs. Y Eye Position']);
			xlabel(ah,'X Deg');
			ylabel(ah,'Y Deg');

			ah = nexttile(2);
			ah = gca; ah.ButtonDownFcn = @spawnMe;
			grid on;
			box on;
			axis tight;
			if maxv > 10; maxv = 10; end
			axis([me.plotRange(1) me.plotRange(2) -0.2 maxv*2])
			ti=sprintf('ABS Mean/SD %.2f - %.2f s: X=%.2f / %.2f | Y=%.2f / %.2f', t1,t2,...
				mean(abs(meanx)), mean(abs(stdex)), ...
				mean(abs(meany)), mean(abs(stdey)));
			ti2 = sprintf('ABS Median/SD %.2f - %.2f s: X=%.2f / %.2f | Y=%.2f / %.2f', t1,t2,median(abs(medx)), median(abs(stdex)), ...
				median(abs(medy)), median(abs(stdey)));
			h=title(sprintf('X & Y(dot) Position vs. Time\n%s\n%s', ti,ti2));
			set(h,'BackgroundColor',[1 1 1]);
			xlabel(ah,'Time (s)');
			ylabel(ah,'Degrees');

			ah = nexttile(5);
			ah = gca; ah.ButtonDownFcn = @spawnMe;
			grid on;
			box on;
			axis([me.plotRange(1) me.plotRange(2) -10 10 -10 10]);
			view([35 20]);
			set(gca,'PlotBoxAspectRatio',[2 1 1])
			xlabel(ah,'Time (ms)');
			ylabel(ah,'X Position');
			zlabel(ah,'Y Position');
			[mn,er] = me.stderr(sacc,'SD');
			%> median(...,'omitnan') is base MATLAB; nanmedian needs the
			%> Statistics toolbox, which the CI runner does not license
			md = median(sacc,'omitnan');
			h=title(sprintf('%s %s: Saccades (red) & Fixation (black) | First Saccade mean/median: %.2f / %.2f +- %.2f SD [%.2f <> %.2f]',...
				thisVarName,upper(type),mn,md,er,min(sacc),max(sacc)));
			set(h,'BackgroundColor',[1 1 1]);
			
			ah = nexttile(6);
			ah = gca; ah.ButtonDownFcn = @spawnMe;
			axis([me.plotRange(1) me.plotRange(2) -inf inf]);
			grid on;
			box on;
			title(ah,[thisVarName upper(type) ': Pupil Diameter']);
			xlabel(ah,'Time (s)');
			ylabel(ah,'Diameter');

			ah = nexttile(3);
			ah = gca; ah.ButtonDownFcn = @spawnMe;
			axis ij;
			grid on;
			box on;
			axis tight;
			axis square;
			axis([-1 1 -1 1])
			h=title(sprintf('X & Y %.2f-%.2fs MD/MN/STD: \nX : %.2f / %.2f / %.2f | Y : %.2f / %.2f / %.2f', ...
				t1,t2,mean(meanx), median(medx),mean(stdex),mean(meany),median(medy),mean(stdey)));
			set(h,'BackgroundColor',[1 1 1]);
			xlabel(ah,'X Degrees');
			ylabel(ah,'Y Degrees');

			ah = nexttile(4);
			ah = gca; ah.ButtonDownFcn = @spawnMe;
			grid on;
			box on;
			axis tight;
			axis([-1 1 -1 1]);
			%axis square
			view([50 30]);
			title(sprintf('%s %s Mean X & Y Pos %.2f-%.2fs over time',thisVarName,upper(type),t1,t2));
			xlabel(ah,'X Degrees');
			ylabel(ah,'Y Degrees');
			zlabel(ah,'Trial');

			assignin('base','xvals',xvals);
			assignin('base','yvals',yvals);

			function clickMe(src, ~)
				if ~exist('src','var')
					return
				end
				l=get(src,'LineWidth');
				if l > 1
					set(src,'Linewidth', 1, 'LineStyle', '-');
				else
					set(src,'LineWidth',2, 'LineStyle', ':');
				end
				ud = get(src,'UserData');
				if ~isempty(ud)
					disp(me.trials(ud(1)));
					disp(['TRIAL | CORRECTED | VAR | microSaccade time = ' num2str(ud)]);
					
				end
			end
			function spawnMe(src, ~)
				fnew = figure('Color',[1 1 1]);
				na = copyobj(src,fnew);
				na.Position = [0.1 0.1 0.8 0.8];
			end
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function parseROI(me)
			if isempty(me.ROI)
				disp('No ROI specified...')
				return
			end
			tROI = tic;
			fixationX = me.ROI(1);
			fixationY = me.ROI(2);
			fixationRadius = me.ROI(3);
			for i = 1:length(me.trials)
				me.ROIInfo(i).variable = me.trials(i).variable;
				me.ROIInfo(i).idx = i;
				me.ROIInfo(i).correctedIndex = me.trials(i).correctedIndex;
				me.ROIInfo(i).uuid = me.trials(i).uuid;
				me.ROIInfo(i).fixationX = fixationX;
				me.ROIInfo(i).fixationY = fixationY;
				me.ROIInfo(i).fixationRadius = fixationRadius;
				x = me.trials(i).gx / me.ppd_;
				y = me.trials(i).gy  / me.ppd_;
				times = me.trials(i).times / 1e3;
				idx = find(times > 0); % we only check ROI post 0 time
				times = times(idx);
				x = x(idx);
				y = y(idx);
				r = sqrt((x - fixationX).^2 + (y - fixationY).^2);
				within = find(r < fixationRadius);
				if any(within)
					me.ROIInfo(i).enteredROI = true;
				else
					me.ROIInfo(i).enteredROI = false;
				end
				me.trials(i).enteredROI = me.ROIInfo(i).enteredROI;
				me.ROIInfo(i).x = x;
				me.ROIInfo(i).y = y;
				me.ROIInfo(i).times = times;
				me.ROIInfo(i).r = r;
				me.ROIInfo(i).within = within;
				if me.eyeAvailable == me.EYES.BINOCULAR
					%> same ROI test for the right eye
					xr = me.trials(i).gxR / me.ppd_;
					yr = me.trials(i).gyR / me.ppd_;
					xr = xr(idx); yr = yr(idx);
					rr = sqrt((xr - fixationX).^2 + (yr - fixationY).^2);
					me.ROIInfo(i).xR = xr;
					me.ROIInfo(i).yR = yr;
					me.ROIInfo(i).rR = rr;
					me.ROIInfo(i).withinR = find(rr < fixationRadius);
					me.ROIInfo(i).enteredROIR = any(rr < fixationRadius);
				end
				me.ROIInfo(i).correct = me.trials(i).correct;
				me.ROIInfo(i).breakFix = me.trials(i).breakFix;
				me.ROIInfo(i).incorrect = me.trials(i).incorrect;
			end
			fprintf('<strong>:#:</strong> Parsing eyelink region of interest (ROI) took <strong>%g secs</strong>\n', round(toc(tROI)))
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function parseTOI(me)
			if isempty(me.TOI)
				disp('No TOI specified...')
				return
			end
			tTOI = tic;
			me.ppd;
			t1 = me.TOI(1);
			t2 = me.TOI(2);
			fixationX = me.TOI(3);
			fixationY = me.TOI(4);
			fixationRadius = me.TOI(5);
			for i = 1:length(me.trials)
				times = me.trials(i).times / 1e3;
				x = me.trials(i).gx / me.ppd_;
				y = me.trials(i).gy  / me.ppd_;

				idx = intersect(find(times>=t1), find(times<=t2));
				times = times(idx);
				x = x(idx);
				y = y(idx);

				r = sqrt((x - fixationX).^2 + (y - fixationY).^2);

				within = find(r <= fixationRadius);
				if length(within) == length(r)
					me.TOIInfo(i).isTOI = true;
				else
					me.TOIInfo(i).isTOI = false;
				end
				me.trials(i).isTOI = me.TOIInfo(i).isTOI;
				me.TOIInfo(i).variable = me.trials(i).variable;
				me.TOIInfo(i).idx = i;
				me.TOIInfo(i).correctedIndex = me.trials(i).correctedIndex;
				me.TOIInfo(i).uuid = me.trials(i).uuid;
				me.TOIInfo(i).t1 = t1;
				me.TOIInfo(i).t2 = t2;
				me.TOIInfo(i).fixationX = fixationX;
				me.TOIInfo(i).fixationY = fixationY;
				me.TOIInfo(i).fixationRadius = fixationRadius;
				me.TOIInfo(i).times = times;
				me.TOIInfo(i).x = x;
				me.TOIInfo(i).y = y;
				me.TOIInfo(i).r = r;
				me.TOIInfo(i).within = within;
				if me.eyeAvailable == me.EYES.BINOCULAR
					%> same TOI test for the right eye
					xr = me.trials(i).gxR / me.ppd_;
					yr = me.trials(i).gyR / me.ppd_;
					xr = xr(idx); yr = yr(idx);
					rr = sqrt((xr - fixationX).^2 + (yr - fixationY).^2);
					me.TOIInfo(i).xR = xr;
					me.TOIInfo(i).yR = yr;
					me.TOIInfo(i).rR = rr;
					me.TOIInfo(i).withinR = find(rr <= fixationRadius);
					me.TOIInfo(i).isTOIR = length(me.TOIInfo(i).withinR) == length(rr);
				end
				me.TOIInfo(i).correct = me.trials(i).correct;
				me.TOIInfo(i).breakFix = me.trials(i).breakFix;
				me.TOIInfo(i).incorrect = me.trials(i).incorrect;
			end
			fprintf('<strong>:#:</strong> Parsing eyelink time of interest (TOI) took <strong>%g secs</strong>\n', round(toc(tTOI)))
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function plotROI(me)
			if ~isempty(me.ROIInfo)
				h=figure;figpos(1,[2000 1000]);set(h,'Color',[1 1 1],'Name',me.file);

				x1 = me.ROI(1) - me.ROI(3);
				x2 = me.ROI(1) + me.ROI(3);
				xmin = min([abs(x1), abs(x2)]);
				xmax = max([abs(x1), abs(x2)]);
				y1 = me.ROI(2) - me.ROI(3);
				y2 = me.ROI(2) + me.ROI(3);
				ymin = min([abs(y1), abs(y2)]);
				ymax = max([abs(y1), abs(y2)]);
				xp = [x1 x1 x2 x2];
				yp = [y1 y2 y2 y1];
				xpp = [xmin xmin xmax xmax];
				ypp = [ymin ymin ymax ymax];
				p=panel(h);
				p.pack(1,2);
				p.fontsize = 14;
				p.margin = [15 15 15 15];
				yes = logical([me.ROIInfo.enteredROI]);
				no = ~yes;
				yesROI = me.ROIInfo(yes);
				noROI	= me.ROIInfo(no);
				p(1,1).select();
				p(1,1).hold('on');
				patch(xp,yp,[1 1 0],'EdgeColor','none');
				p(1,2).select();
				p(1,2).hold('on');
				patch([0 1 1 0],xpp,[1 1 0],'EdgeColor','none');
				patch([0 1 1 0],ypp,[0.5 1 0],'EdgeColor','none');
				for i = 1:length(noROI)
					c = [0.7 0.7 0.7];
					if noROI(i).correct == true
						l = 'o-';
					else
						l = '.--';
					end
					t = noROI(i).times(noROI(i).times >= 0);
					x = noROI(i).x(noROI(i).times >= 0);
					y = noROI(i).y(noROI(i).times >= 0);
					if ~isempty(x)
						p(1,1).select();
						h = plot(x,y,l,'color',c,'MarkerFaceColor',c,'LineWidth',1);
						set(h,'UserData',[noROI(i).idx noROI(i).correctedIndex noROI(i).variable noROI(i).correct noROI(i).breakFix noROI(i).incorrect],'ButtonDownFcn', @clickMe);
						p(1,2).select();
						h = plot(t,abs(x),l,t,abs(y),l,'color',c,'MarkerFaceColor',c);
						set(h,'UserData',[noROI(i).idx noROI(i).correctedIndex noROI(i).variable noROI(i).correct noROI(i).breakFix noROI(i).incorrect],'ButtonDownFcn', @clickMe);
					end
				end
				for i = 1:length(yesROI)
					c = [0.7 0 0];
					if yesROI(i).correct == true
						l = 'o-';
					else
						l = '.--';
					end
					t = yesROI(i).times(yesROI(i).times >= 0);
					x = yesROI(i).x(yesROI(i).times >= 0);
					y = yesROI(i).y(yesROI(i).times >= 0);
					if ~isempty(x)
						p(1,1).select();
						h = plot(x,y,l,'color',c,'MarkerFaceColor',c);
						set(h,'UserData',[yesROI(i).idx yesROI(i).correctedIndex yesROI(i).variable yesROI(i).correct yesROI(i).breakFix yesROI(i).incorrect],'ButtonDownFcn', @clickMe);
						p(1,2).select();
						h = plot(t,abs(x),l,t,abs(y),l,'color',c,'MarkerFaceColor',c);
						set(h,'UserData',[yesROI(i).idx yesROI(i).correctedIndex yesROI(i).variable yesROI(i).correct yesROI(i).breakFix yesROI(i).incorrect],'ButtonDownFcn', @clickMe);
					end
				end
				hold off
				p(1,1).select();
				p(1,1).hold('off');
				box on
				grid on
				p(1,1).title(['ROI PLOT for ' num2str(me.ROI) ' (entered = ' num2str(sum(yes)) ' | did not = ' num2str(sum(no)) ')']);
				p(1,1).xlabel('X Position (degs)')
				p(1,1).ylabel('Y Position (degs)')
				axis square
				axis([-10 10 -10 10]);
				p(1,2).select();
				p(1,2).hold('off');
				box on
				grid on
				p(1,2).title(['ROI PLOT for ' num2str(me.ROI) ' (entered = ' num2str(sum(yes)) ' | did not = ' num2str(sum(no)) ')']);
				p(1,2).xlabel('Time(s)')
				p(1,2).ylabel('Absolute X/Y Position (degs)')
				axis square
				axis([0 0.5 0 10]);
			end
			function clickMe(src, ~)
				if ~exist('src','var')
					return
				end
				ud = get(src,'UserData');
				lw = get(src,'LineWidth');
				if lw < 1.8
					set(src,'LineWidth',2)
				else
					set(src,'LineWidth',1)
				end
				if ~isempty(ud)
					disp(['ROI Trial (idx correctidx var iscorrect isbreak isincorrect): ' num2str(ud)]);
				end
			end
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function plotTOI(me)
			if isempty(me.TOIInfo)
				disp('No TOI parsed!!!')
				return
			end
			h=figure;figpos(1,[2000 1000]);set(h,'Color',[1 1 1],'Name',me.file);

			t1 = me.TOI(1);
			t2 = me.TOI(2);
			x1 = me.TOI(3) - me.TOI(5);
			x2 = me.TOI(3) + me.TOI(5);
			xmin = min([abs(x1), abs(x2)]);
			xmax = max([abs(x1), abs(x2)]);
			y1 = me.TOI(4) - me.TOI(5);
			y2 = me.TOI(4) + me.TOI(5);
			ymin = min([abs(y1), abs(y2)]);
			ymax = max([abs(y1), abs(y2)]);
			xp = [x1 x1 x2 x2];
			yp = [y1 y2 y2 y1];
			xpp = [xmin xmin xmax xmax];
			ypp = [ymin ymin ymax ymax];
			p=panel(h);
			p.pack(1,2);
			p.fontsize = 14;
			p.margin = [15 15 15 15];
			yes = logical([me.TOIInfo.isTOI]);
			no = ~yes;
			yesTOI = me.TOIInfo(yes);
			noTOI	= me.TOIInfo(no);
			p(1,1).select();
			p(1,1).hold('on');
			patch(xp,yp,[1 1 0],'EdgeColor','none');
			p(1,2).select();
			p(1,2).hold('on');
			patch([t1 t2 t2 t1],xpp,[1 1 0],'EdgeColor','none');
			patch([t1 t2 t2 t1],ypp,[0.5 1 0],'EdgeColor','none');
			for i = 1:length(noTOI)
				if noTOI(i).incorrect == true; continue; end
				c = [0.7 0.7 0.7];
				if noTOI(i).correct == true
					l = 'o-';
				else
					l = '.--';
				end
				t = noTOI(i).times;
				x = noTOI(i).x;
				y = noTOI(i).y;
				if ~isempty(x)
					p(1,1).select();
					h = plot(x,y,l,'color',c,'MarkerFaceColor',c,'LineWidth',1);
					set(h,'UserData',[noTOI(i).idx noTOI(i).correctedIndex noTOI(i).variable noTOI(i).correct noTOI(i).breakFix noTOI(i).incorrect],'ButtonDownFcn', @clickMe);
					p(1,2).select();
					h = plot(t,abs(x),l,t,abs(y),l,'color',c,'MarkerFaceColor',c);
					set(h,'UserData',[noTOI(i).idx noTOI(i).correctedIndex noTOI(i).variable noTOI(i).correct noTOI(i).breakFix noTOI(i).incorrect],'ButtonDownFcn', @clickMe);
				end
			end
			for i = 1:length(yesTOI)
				if yesTOI(i).incorrect == true; continue; end
				c = [0.7 0 0];
				if yesTOI(i).correct == true
					l = 'o-';
				else
					l = '.--';
				end
				t = yesTOI(i).times;
				x = yesTOI(i).x;
				y = yesTOI(i).y;
				if ~isempty(x)
					p(1,1).select();
					h = plot(x,y,l,'color',c,'MarkerFaceColor',c);
					set(h,'UserData',[yesTOI(i).idx yesTOI(i).correctedIndex yesTOI(i).variable yesTOI(i).correct yesTOI(i).breakFix yesTOI(i).incorrect],'ButtonDownFcn', @clickMe);
					p(1,2).select();
					h = plot(t,abs(x),l,t,abs(y),l,'color',c,'MarkerFaceColor',c);
					set(h,'UserData',[yesTOI(i).idx yesTOI(i).correctedIndex yesTOI(i).variable yesTOI(i).correct yesTOI(i).breakFix yesTOI(i).incorrect],'ButtonDownFcn', @clickMe);
				end
			end
			hold off
			p(1,1).select();
			p(1,1).hold('off');
			box on
			grid on
			p(1,1).title(['TOI PLOT for ' num2str(me.TOI) ' (yes = ' num2str(sum(yes)) ' || no = ' num2str(sum(no)) ')']);
			p(1,1).xlabel('X Position (degs)')
			p(1,1).ylabel('Y Position (degs)')
			axis([-4 4 -4 4]);
			axis square
			p(1,2).select();
			p(1,2).hold('off');
			box on
			grid on
			p(1,2).title(['TOI PLOT for ' num2str(me.TOI) ' (yes = ' num2str(sum(yes)) ' || no = ' num2str(sum(no)) ')']);
			p(1,2).xlabel('Time(s)')
			p(1,2).ylabel('Absolute X/Y Position (degs)')
			axis([t1 t2 0 4]);
			axis square

			function clickMe(src, ~)
				if ~exist('src','var')
					return
				end
				ud = get(src,'UserData');
				lw = get(src,'LineWidth');
				if lw < 1.8
					set(src,'LineWidth',2)
				else
					set(src,'LineWidth',1)
				end
				if ~isempty(ud)
					disp(['TOI Trial (idx correctidx var iscorrect isbreak isincorrect): ' num2str(ud)]);
				end
			end
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function ppd = get.ppd(me)
			if me.distance == 57.3 && me.override573 == true
				ppd = round( me.pixelsPerCm * (67 / 57.3)); %set the pixels per degree, note this fixes some older files where 57.3 was entered instead of 67cm
			else
				ppd = round( me.pixelsPerCm * (me.distance / 57.3)); %set the pixels per degree
			end
			me.ppd_ = ppd;
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function fixVarNames(me)
			if me.needOverride == true
				if isempty(me.trialOverride)
					warning('No replacement trials available!!!')
					return
				end
				trials = me.trialOverride; %#ok<*PROP>
				if  max([me.trials.correctedIndex]) ~= length(trials)
					warning('TRIAL ID LENGTH MISMATCH!');
					return
				end
				a = 1;
				me.trialList = [];
				for j = 1:length(me.trials)
					if me.trials(j).incorrect ~= true
						if a <= length(trials) && me.trials(j).correctedIndex == trials(a).index
							me.trials(j).oldid = me.trials(j).variable;
							me.trials(j).variable = trials(a).variable;
							me.trialList(j) = me.trials(j).variable;
							if me.trials(j).breakFix == true
								me.trialList(j) = -[me.trialList(j)];
							end
							a = a + 1;
						end
					end
				end
				parseAsVars(me); %need to redo this now
				warning('---> Trial name override in place!!!')
			else
				me.trialOverride = struct();
			end
		end
		
		function removeRawData(me)
			
			me.raw = [];
			
		end
		
		function reparseVars(me)
			me.parseAsVars;
		end

		% ===================================================================
		%> @brief plotNH - plot NH2010 classification for a single trial
		%>
		%> @param trial trial index
		%> @param handle optional figure handle
		% ===================================================================
		function plotNH(me, trial, handle)
			if ~me.isParsed; return; end
			if ~exist('handle','var'); handle = []; end
			try
				if isempty(handle)
					handle = figure('Name','Saccade Plots','Color',[1 1 1],'NumberTitle','off',...
						'Papertype','a4','PaperUnits','centimeters',...
						'PaperOrientation','landscape');
					figpos(1,[0.5 0.9],1,'%');
				end
				figure(handle);
				data = me.trials(trial).data;
				me.ETparams.screen.rect = struct('deg', [-5 -5 5 5]);
				plotClassification(data,'deg','vel',me.ETparams.samplingFreq,...
					me.ETparams.glissade.searchWindow,me.ETparams.screen.rect,...
					'title','Test','showSacInScan',true);
			catch ME
				getReport(ME)
			end
		end

		% ===================================================================
		%> @brief explore - interactive GUI to step through trials
		%>
		%> @param close set true to close all figures
		% ===================================================================
		function explore(me, close)
			persistent ww hh fig figA figB N

			if exist('close','var') && close == true
				try delete(figB); end
				try delete(figA); end
				try delete(fig.f); end
				fig = []; figA = []; figB = [];
				return;
			end
			if isempty(N); N = 1; end
			if isempty(fig); fig.f = figure('Units','Normalized','Position',[0 0.8 0.05 0.2],'CloseRequestFcn',@exploreClose); end
			if isempty(figA); figA = figure('Units','Normalized','Position',[0.05 0 0.45 1],'CloseRequestFcn',@exploreClose); end
			if isempty(figB); figB = figure('Units','Normalized','Position',[0.5 0 0.5 1],'CloseRequestFcn',@exploreClose); end

			if isempty(fig.f.Children) || ~ishandle(fig.f)
				fig.b0 = uicontrol('Parent',fig.f,'Units','Normalized',...
					'Style','text','String',['TRIAL: ' num2str(N)],'Position',[0.1 0.8 0.8 0.1]);
				fig.b1 = uicontrol('Parent',fig.f,'Units','Normalized',...
					'String','Next','Position',[0.1 0.1 0.8 0.3],...
					'Callback', @exploreNext);
				fig.b2 = uicontrol('Parent',fig.f,'Units','Normalized',...
					'String','Previous','Position',[0.1 0.5 0.8 0.3],...
					'Callback', @explorePrevious);
			end

			if isempty(figA.Children); N = 0; exploreNext(); end

			function exploreNext(src, ~)
				N = N + 1;
				if N > length(me.trials); N = 1; end
				clf(figA); clf(figB);
				plotNH(me,N,figB);
				plot(me,N,[],[],[],figA);
				fig.b0.String = ['TRIAL: ' num2str(N)];
			end
			function explorePrevious(src, ~)
				N = N - 1;
				if N < 1; N = length(me.trials); end
				clf(figA); clf(figB);
				plotNH(me,N,figB);
				plot(me,N,[],[],[],figA);
				fig.b0.String = ['TRIAL: ' num2str(N)];
			end
			function exploreClose(src, ~)
				me.explore(true);
			end

		end

	end%-------------------------END PUBLIC METHODS--------------------------------%

	%=======================================================================
	methods (Static = true) %------------------STATIC METHODS
	%=======================================================================

		% ===================================================================
		%> @brief human readable name for an EyeLink eye identifier
		%>
		%> @param eye 0 = LEFT_EYE, 1 = RIGHT_EYE, 2 = BINOCULAR
		%> @return name 'LEFT', 'RIGHT', 'BINOCULAR' or 'UNKNOWN'
		% ===================================================================
		function name = eyeName(eye)
			if isnumeric(eye) && isscalar(eye) && eye >= 0 && eye <= 2
				name = eyelinkAnalysis.EYE_NAMES{eye + 1};
			else
				name = 'UNKNOWN';
			end
		end
	
		% ===================================================================
		%> @brief we also collect eye position within the main PTB loop (sampled at every
		%> screen refresh) and this is a lower resolution backup of the eye position data if we
		%> need.
		%>
		%> @param
		%> @return
		% ===================================================================
		function plotSecondaryEyeLogs(tS)

			ifi = 0.013;
			tS = tS.eyePos;
			fn = fieldnames(tS);
			h=figure;
			set(gcf,'Color',[1 1 1]);
			figpos(1,[1200 1200]);
			p = panel(h);
			p.pack(2,2);
			a = 1;
			stdex = [];
			stdey = [];
			early = [];
			maxv = [];
			for i = 1:length(fn)-1
				if ~isempty(regexpi(fn{i},'^E')) && ~isempty(regexpi(fn{i+1},'^CC'))
					x = tS.(fn{i}).x;
					y = tS.(fn{i}).y;
					%if a < Inf%(max(x) < 16 && min(x) > -16) && (max(y) < 16 && min(y) > -16) && mean(abs(x(1:10))) < 1 && mean(abs(y(1:10))) < 1
					c = rand(1,3);
					p(1,1).select();
					p(1,1).hold('on')
					plot(x, y,'k-o','Color',c,'MarkerSize',5,'MarkerEdgeColor',[0 0 0], 'MarkerFaceColor',c);

					p(1,2).select();
					p(1,2).hold('on');
					t = 0:ifi:(ifi*length(x));
					t = t(1:length(x));
					plot(t,abs(x),'k-o','Color',c,'MarkerSize',5,'MarkerEdgeColor',[0 0 0], 'MarkerFaceColor',c);
					plot(t,abs(y),'k-o','Color',c,'MarkerSize',5,'MarkerEdgeColor',[0 0 0], 'MarkerFaceColor',c);
					maxv = max([maxv, max(abs(x)), max(abs(y))]);

					p(2,1).select();
					p(2,1).hold('on');
					plot(mean(x(1:10)), mean(y(1:10)),'ko','Color',c,'MarkerSize',5,'MarkerEdgeColor',[0 0 0], 'MarkerFaceColor',c);
					stdex = [stdex std(x(1:10))];
					stdey = [stdey std(y(1:10))];

					p(2,2).select();
					p(2,2).hold('on');
					plot3(mean(x(1:10)), mean(y(1:10)),a,'ko','Color',c,'MarkerSize',5,'MarkerEdgeColor',[0 0 0], 'MarkerFaceColor',c);

					if mean(x(14:16)) > 5 || mean(y(14:16)) > 5
						early(a) = 1;
					else
						early(a) = 0;
					end

					a = a + 1;

					%end
				end
			end

			p(1,1).select();
			grid on
			box on
			axis square; axis ij
			xlim([-10 10]); ylim([-10 10]);
			title('X vs. Y Eye Position in Degrees')
			xlabel('X Degrees')
			ylabel('Y Degrees')

			p(1,2).select();
			grid on
			box on
			if maxv > 10; maxv = 10; end
			axis([-0.01 0.4 0 maxv+0.1])
			title(sprintf('X and Y Position vs. time | Early = %g / %g', sum(early),length(early)))
			xlabel('Time (s)')
			ylabel('Degrees')

			p(2,1).select();
			grid on
			box on
			axis square; axis ij
			title(sprintf('Average X vs. Y Position for first 150ms STDX: %g | STDY: %g',mean(stdex),mean(stdey)))
			xlabel('X Degrees')
			ylabel('Y Degrees')

			p(2,2).select();
			grid on
			box on
			axis square; axis ij
			title('Average X vs. Y Position for first 150ms Over Time')
			xlabel('X Degrees')
			ylabel('Y Degrees')
			zlabel('Trial')
		end

	end

	%=======================================================================
	methods (Access = protected) %------------------PRIVATE METHODS
		%=======================================================================

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function closeUI(me, varargin)
			try delete(me.handles.parent); end %#ok<TRYNC>
			me.handles = struct();
			me.openUI = false;
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function makeUI(me, varargin)
			disp('Feature not finished yet...')
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function updateUI(me, varargin)

		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function notifyUI(me, varargin)

		end

		% ===================================================================
		%> @brief main parse loop for EDF events, has to be one big serial loop
		%>
		%> @param
		%> @return
		% ===================================================================
		function parseEvents(me)
			isTrial = false;
			tri = 1; %current trial that is being parsed
			tri2 = 1; %trial ignoring incorrects
			eventN = 0;
			me.comment = me.raw.HEADER;
			me.correct.idx = [];
			me.correct.saccTimes = [];
			me.correct.fixations = [];
			me.correct.timeRange = [];
			me.breakFix = me.correct;
			me.incorrect = me.correct;
			me.unknown = me.correct;
			me.trialList = [];
			this.FrameRate = [];
			this.ppd = [];
			this.distance = [];
			this.pixelspercm = [];
			this.display = [];
			
			trialDef = cell2struct(repmat({[]},length(me.trialsTemplate),1),me.trialsTemplate);
			trialDef.rt = false;
			trialDef.rtoverride = false;
			trialDef.firstSaccade = NaN;
			trialDef.correct = false;
			trialDef.breakFix = false;
			trialDef.incorrect = false;
			trialDef.unknown = false;
			trialDef.sttime = NaN;
			trialDef.entime = NaN;
			trialDef.totaltime = 0;
			trialDef.startsampletime = NaN;
			trialDef.endsampletime = NaN;
			trialDef.timeRange = [NaN NaN];
			trialDef.rtstarttime = NaN;
			trialDef.rtstarttimeOLD = NaN;
			trialDef.rtendtime = NaN;
			trialDef.synctime = NaN;
			trialDef.deltaT = NaN;
			trialDef.rttime = NaN;
			startSampleTemp = NaN;

			me.ppd; %faster to cache this now (dependent property sets ppd_ too)

			%> make sure the requested eye(s) match what the EDF contains,
			%> then work out which eye fills the summary trial fields
			if me.eyeAvailable < 0
				detectAvailableEyes(me);
			else
				resolveEye(me);
			end
			primary = me.primaryEye;

			FEVENTN = length(me.raw.FEVENT);
			pb = textprogressbar(FEVENTN, 'startmsg', 'Parsing Eyelink Events: ',...
				'showactualnum', true,'updatestep', round(FEVENTN/(FEVENTN/20)));
			for i = 1:FEVENTN
				isMessage = false;
				evt = me.raw.FEVENT(i);

				if evt.type == me.EVENT_TYPES.MESSAGEEVENT %strcmpi(evt.codestring,'MESSAGEEVENT')
					isMessage = true;
					no = regexpi(evt.message,'^(?<NO>!cal|!mode|validate|reccfg|elclcfg|gaze_coords|thresholds|elcl_)','names'); %ignore these first
					if ~isempty(no)  && ~isempty(no.NO)
						continue
					end
				end

				if ~isMessage && ~isTrial
					%just in case we start sampling BEFORE wesend the trial start message
					if evt.type == me.EVENT_TYPES.STARTSAMPLES || evt.type == me.EVENT_TYPES.STARTEVENTS
						startSampleTemp = double(evt.sttime);
						continue
					end
				end

				if isMessage && ~isTrial
					xy = regexpi(evt.message,'^DISPLAY_COORDS \d? \d? (?<x>\d+) (?<y>\d+)','names');
					if ~isempty(xy)  && ~isempty(xy.x)
						me.display = [str2double(xy.x) str2double(xy.y)];
						this.display = me.display;
						me.xCenter = me.display(1) / 2;
						me.yCenter = me.display(2) / 2;
						continue
					end
					
					eyes = regexpi(evt.message,'^EYE_USED (?<n>[0-2])','names');
					if ~isempty(eyes) && ~isempty(eyes.n)
						%> eyelinkManager writes EYE_USED <0/1/2> <LEFT/RIGHT/BINOCULAR>
						%> into the EDF, use it if the recording header did
						%> not already tell us which eyes are present
						if me.eyeAvailable < 0
							me.eyeAvailable = str2double(eyes.n);
							resolveEye(me);
						end
						continue
					end

					ms = regexpi(evt.message,'^(?<t>FRAMERATE|DISPLAY_PPD|DISPLAY_DISTANCE|DISPLAY_PIXELSPERCM) (?<n>\d+)','names');
					if ~isempty(ms) && ~isempty(ms.t) && ~isempty(ms.n)
						switch ms.t
							case 'FRAMERATE'
								this.FrameRate = str2double(ms.n);
							case 'DISPLAY_PPD'
								this.ppd = str2double(ms.n);
							case 'DISPLAY_DISTANCE'
								this.distance = str2double(ms.n);
							case 'DISPLAY_PIXELSPERCM'
								this.pixelspercm = str2double(ms.n);
						end
						continue
					end

					rt = regexpi(evt.message,'^(?<d>V_RT MESSAGE) (?<a>\w+) (?<b>\w+)','names');
					if ~isempty(rt) && ~isempty(rt.a) && ~isempty(rt.b)
						me.rtStartMessage = rt.a;
						me.rtEndMessage = rt.b;
						continue
					end

					id = regexpi(evt.message,['^(?<TAG>' me.trialStartMessageName ')(\s*)(?<ID>\d*)'],'names');
					if ~isempty(id) && ~isempty(id.TAG)
						if isempty(id.ID) %we have a bug in early EDF files with an empty TRIALID!!!
							id.ID = '1010';
						end
						thisTrial = trialDef;
						eventN=1;
						thisTrial.variable = str2double(id.ID);
						thisTrial.idx = tri;
						thisTrial.time = double(evt.time);
						thisTrial.sttime = double(evt.sttime);
						if ~isnan(startSampleTemp)
							thisTrial.startsampletime = startSampleTemp; 
							startSampleTemp = NaN;
						end
						if tri > 1
							thisTrial.totaltime = (thisTrial.sttime - me.trials(1).sttime)/1e3;
						end
						thisTrial.rtstarttime = thisTrial.sttime;
						isTrial = true;
						continue
					end
				end

				if isTrial

					if ~isMessage

						if evt.type == me.EVENT_TYPES.STARTSAMPLES || evt.type == me.EVENT_TYPES.STARTEVENTS
							thisTrial.startsampletime = double(evt.sttime);
							thisTrial.rtstarttime = thisTrial.startsampletime;
							continue
						end
						
						if evt.type == me.EVENT_TYPES.STARTFIX || ...
								evt.type == me.EVENT_TYPES.STARTSACC || ...
								evt.type == me.EVENT_TYPES.STARTBLINK
							continue
						end
						
						if evt.type == me.EVENT_TYPES.ENDFIX
							fixa = [];
							%> a binocular EDF contains one fixation event per
							%> eye, so demultiplex on evt.eye into per-eye
							%> lists and only add to the summary list when the
							%> event belongs to the primary eye
							evEye = me.eventEye(evt, primary);
							if thisTrial.rt == true
								rel = thisTrial.rtstarttime;
								fixa.rt = true;
							else
								rel = thisTrial.sttime;
								fixa.rt = false;
							end
							fixa.eye = evEye;
							fixa.n = eventN;
							fixa.ppd = me.ppd_;
							fixa.sttime = double(evt.sttime);
							fixa.entime = double(evt.entime);
							fixa.time = fixa.sttime - rel;
							fixa.length = fixa.entime - fixa.sttime;
							fixa.rel = rel;

							[fixa.gstx, fixa.gsty]  = toDegrees(me, [evt.gstx, evt.gsty]);
							[fixa.genx, fixa.geny]  = toDegrees(me, [evt.genx, evt.geny]);
							[fixa.x, fixa.y]		= toDegrees(me, [evt.gavx, evt.gavy]);
							[fixa.theta, fixa.rho]	= cart2pol(fixa.x, fixa.y);
							fixa.theta = me.rad2ang(fixa.theta);

							if evEye == me.EYES.LEFT
								if isempty(thisTrial.fixationsL)
									thisTrial.fixationsL = fixa;
								else
									thisTrial.fixationsL(end+1) = fixa;
								end
								thisTrial.nfixL = numel(thisTrial.fixationsL);
							else
								if isempty(thisTrial.fixationsR)
									thisTrial.fixationsR = fixa;
								else
									thisTrial.fixationsR(end+1) = fixa;
								end
								thisTrial.nfixR = numel(thisTrial.fixationsR);
							end
							if evEye == primary
								if isempty(thisTrial.fixations)
									thisTrial.fixations = fixa;
								else
									thisTrial.fixations(end+1) = fixa;
								end
								thisTrial.nfix = numel(thisTrial.fixations);
							end
							eventN = eventN + 1;
							continue
						end

						if evt.type == me.EVENT_TYPES.ENDSACC % strcmpi(evt.codestring,'ENDSACC')
							sacc = [];
							%> as for fixations, one saccade event per eye in
							%> binocular EDFs
							evEye = me.eventEye(evt, primary);
							if thisTrial.rt == true
								rel = thisTrial.rtstarttime;
								sacc.rt = true;
							else
								rel = thisTrial.sttime;
								sacc.rt = false;
							end
							sacc.eye = evEye;
							sacc.n = eventN;
							sacc.ppd = me.ppd_;
							sacc.sttime = double(evt.sttime);
							sacc.entime = double(evt.entime);
							sacc.time = sacc.sttime - rel;
							sacc.length = sacc.entime - sacc.sttime;
							sacc.rel = rel;

							[sacc.gstx, sacc.gsty]	= toDegrees(me, [evt.gstx evt.gsty]);
							[sacc.genx, sacc.geny]	= toDegrees(me, [evt.genx evt.geny]);
							[sacc.x, sacc.y]		= deal((sacc.genx - sacc.gstx), (sacc.geny - sacc.gsty));
							[sacc.theta, sacc.rho]	= cart2pol(sacc.x, sacc.y);
							sacc.theta = me.rad2ang(sacc.theta);

							if sacc.rho > me.minSaccadeDistance; sacc.microSaccade = false;
							else sacc.microSaccade = true; end

							if evEye == me.EYES.LEFT
								if isempty(thisTrial.saccadesL)
									thisTrial.saccadesL = sacc;
								else
									thisTrial.saccadesL(end+1) = sacc;
								end
								thisTrial.nsaccL = numel(thisTrial.saccadesL);
							else
								if isempty(thisTrial.saccadesR)
									thisTrial.saccadesR = sacc;
								else
									thisTrial.saccadesR(end+1) = sacc;
								end
								thisTrial.nsaccR = numel(thisTrial.saccadesR);
							end
							if evEye == primary
								if isempty(thisTrial.saccades)
									thisTrial.saccades = sacc;
								else
									thisTrial.saccades(end+1) = sacc;
								end
								thisTrial.nsacc = numel(thisTrial.saccades);
							end
							eventN = eventN + 1;
							continue
						end

						if evt.type ==  me.EVENT_TYPES.ENDSAMPLES %strcmpi(evt.codestring,'ENDSAMPLES')
							thisTrial.endsampletime = double(evt.sttime);
							idx = me.raw.FSAMPLE.time >= thisTrial.startsampletime & ...
								me.raw.FSAMPLE.time <= thisTrial.endsampletime;

							if any(idx)
								thisTrial = fillSampleData(me, thisTrial, idx);
							end
							
							if thisTrial.rt && ~isempty(thisTrial.fixations)
								for lf = 1 : length(thisTrial.fixations)
									thisTrial.fixations(lf).rel = thisTrial.rtstarttime;
									thisTrial.fixations(lf).time = thisTrial.fixations(lf).sttime - thisTrial.rtstarttime;
									thisTrial.fixations(lf).rt = true;
								end
							end
							if thisTrial.rt && ~isempty(thisTrial.saccades)
								for lf = 1 : length(thisTrial.saccades)
									thisTrial.saccades(lf).rel = thisTrial.rtstarttime;
									thisTrial.saccades(lf).time = thisTrial.saccades(lf).sttime - thisTrial.rtstarttime;
									thisTrial.saccades(lf).rt = true;
									thisTrial.saccadeTimes(lf) = thisTrial.saccades(lf).time;
								end
							end
							if thisTrial.rt && ~isempty(thisTrial.messages)
								m = thisTrial.messages; 
								st = thisTrial.rtstarttime;
								fld = fieldnames(m);
								for i = 1 : length(fld)
									if ~isempty(regexpi(fld{i},'TIME$','once'))
										t = m.(fld{i});
										tm = repmat({st},size(t));
										ot = cellfun(@minus,t,tm,'UniformOutput',false);
										m.(fld{i}) = ot;
									end
								end
								thisTrial.messages = m;
							end
							continue
						end
					else
						msg = regexpi(evt.message,'^MSG:\s?(?<MSG>[\w]+)[ =]*(?<VAL>.*)','names');
						if ~isempty(msg) && ~isempty(msg.MSG)
							if isfield(thisTrial.messages,msg.MSG)
								thisTrial.messages.(msg.MSG){end+1} = msg.VAL;
								thisTrial.messages.([msg.MSG 'TIME']){end+1} = double(evt.sttime);
							else
								thisTrial.messages.(msg.MSG){1} = msg.VAL;
								thisTrial.messages.([msg.MSG 'TIME']){1} = double(evt.sttime);
							end
							if strcmpi(msg.MSG, me.rtOverrideMessage)
								thisTrial.rtstarttimeOLD = thisTrial.rtstarttime;
								thisTrial.rtstarttime = double(evt.sttime);
								thisTrial.rt = true;
								thisTrial.rtoverride = true;
							end
							continue
						end
						
						vari = regexpi(evt.message,['^(MSG:)?' me.variableMessageName ' (?<VARI>[0-9\.]+)'],'names');
						if ~isempty(vari) && ~isempty(vari.VARI)
							thisTrial.variable = str2double(vari.VARI);
							thisTrial.variableMessageName = me.variableMessageName;
							continue
						end
						
						uuid = regexpi(evt.message,'^(MSG:)?UUID (?<UUID>[\w]+)','names');
						if ~isempty(uuid) && ~isempty(uuid.UUID)
							thisTrial.uuid = uuid.UUID;
							continue
						end

						endfix = regexpi(evt.message,append('^', me.rtStartMessage),'match');
						if ~isempty(endfix)
							if thisTrial.rtoverride || thisTrial.rt; continue; end
							thisTrial.rtstarttimeOLD = thisTrial.rtstarttime;
							thisTrial.rtstarttime = double(evt.sttime);
							thisTrial.rt = true;
							continue
						end
						
						synct = regexpi(evt.message,'^SYNCTIME','match');
						if ~isempty(synct)
							if thisTrial.rtoverride; continue; end
							thisTrial.rtstarttimeOLD = thisTrial.rtstarttime;
							thisTrial.synctime = double(evt.sttime);
							thisTrial.rtstarttime = thisTrial.synctime;
							thisTrial.rt = true;
							continue
						end

						endrt = regexpi(evt.message,append('^', me.rtEndMessage),'match');
						if ~isempty(endrt)
							thisTrial.rtendtime = double(evt.sttime);
							if isfield(me.trials,'rtstarttime')
								thisTrial.rttime = thisTrial.rtendtime - thisTrial.rtstarttime;
							end
							continue
						end

						id = regexpi(evt.message,append('^', me.trialEndMessage, ' (?<ID>(\-|\+|\d)+)'),'names');
						if ~isempty(id) && ~isempty(id.ID)
							thisTrial.entime = double(evt.sttime);
							thisTrial.result = str2num(id.ID);
							sT=[];
							if ~isempty(thisTrial.nsacc)
								thisTrial.saccadeTimes = zeros(1,thisTrial.nsacc);
								for ii = 1:thisTrial.nsacc
									t = thisTrial.saccades(ii).time;
									thisTrial.saccadeTimes(ii) = t;
									if isnan(thisTrial.firstSaccade) && t > 0 && thisTrial.saccades(ii).microSaccade == false
										thisTrial.firstSaccade = t;
										sT=t;
									end
								end
							end
							if any(find(thisTrial.result == me.correctValue))
								thisTrial.correct = true;
								me.correct.idx = [me.correct.idx tri];
								me.trialList(tri) = thisTrial.variable;
								if ~isempty(sT) && sT > 0
									me.correct.saccTimes = [me.correct.saccTimes sT];
								else
									me.correct.saccTimes = [me.correct.saccTimes NaN];
								end
								thisTrial.correctedIndex = tri2;
								tri2 = tri2 + 1;
							elseif any(find(thisTrial.result == me.breakFixValue))
								thisTrial.breakFix = true;
								me.breakFix.idx = [me.breakFix.idx tri];
								me.trialList(tri) = -thisTrial.variable;
								if ~isempty(sT) && sT > 0
									me.breakFix.saccTimes = [me.breakFix.saccTimes sT];
								else
									me.breakFix.saccTimes = [me.breakFix.saccTimes NaN];
								end
								thisTrial.correctedIndex = [];
							elseif any(find(thisTrial.result == me.incorrectValue))
								thisTrial.incorrect = true;
								me.incorrect.idx = [me.incorrect.idx tri];
								me.trialList(tri) = -thisTrial.variable;
								if ~isempty(sT) && sT > 0
									me.incorrect.saccTimes = [me.incorrect.saccTimes sT];
								else
									me.incorrect.saccTimes = [me.incorrect.saccTimes NaN];
								end
								thisTrial.correctedIndex = [];
							else
								thisTrial.unknown = true;
								me.unknown.idx = [me.unknown.idx tri];
								me.trialList(tri) = -thisTrial.variable;
								if ~isempty(sT) && sT > 0
									me.unknown.saccTimes = [me.unknown.saccTimes sT];
								else
									me.unknown.saccTimes = [me.unknown.saccTimes NaN];
								end
								thisTrial.correctedIndex = [];
							end
							thisTrial.deltaT = thisTrial.entime - thisTrial.sttime;
							%just in case END_TRIAL occurs before
							%EVENT_TYPES.ENDSAMPLES, save the eyedata
							if isempty(thisTrial.times)
								thisTrial.endsampletime = thisTrial.entime;
								idx = me.raw.FSAMPLE.time >= thisTrial.startsampletime & ...
									me.raw.FSAMPLE.time <= thisTrial.endsampletime;

								thisTrial = fillSampleData(me, thisTrial, idx);
							end
							if tri == 1
								me.trials = thisTrial;
							else
								me.trials(tri) = thisTrial;
							end
							isTrial = false; 
							clear thisTrial;
							startSampleTemp = NaN;
							tri = tri + 1;
							continue
						end
					end
				end
				pb(i);
			end
			pb(i);
			
			me.otherinfo = this;
			
			if isempty(me.trials)
				warning('---> eyelinkAnalysis.parseEvents: No trials could be parsed in this data!')
				return
			end
			
			%prune the end trial if invalid
			if ~me.trials(end).correct && ~me.trials(end).breakFix && ~me.trials(end).incorrect
				me.trials(end) = [];
				me.correct.idx = find([me.trials.correct] == true);
				me.correct.saccTimes = [me.trials(me.correct.idx).firstSaccade];
				me.breakFix.idx = find([me.trials.breakFix] == true);
				me.breakFix.saccTimes = [me.trials(me.breakFix.idx).firstSaccade];
				me.incorrect.idx = find([me.trials.incorrect] == true);
				me.incorrect.saccTimes = [me.trials(me.incorrect.idx).firstSaccade];
			end
			
			% time range for correct trials
			if ~isempty(me.correct.idx)
				tr = [me.trials(me.correct.idx).timeRange] .* 1e-3;
				tr = reshape(tr,[2,length(me.correct.idx)])';
				me.correct.timeRange = tr;
				me.plotRange = [min(tr(:,1)) max(tr(:,2))];
			end

			if any(isempty(me.plotRange))
				me.plotRange = [-0.4 1];
			end

			if max(abs(me.trialList)) == 1010 && min(abs(me.trialList)) == 1010
				me.needOverride = true;
				me.salutation('','---> TRIAL NAME BUG OVERRIDE NEEDED!\n',true);
			else
				me.needOverride = false;
			end
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function parseAsVars(me)
			if isempty(me.trials)
				warning('---> eyelinkAnalysis.parseAsVars: No trials and therefore cannot extract variables!')
				return
			end
			me.vars = struct();
			me.vars(1).name = '';
			me.vars(1).var = [];
			me.vars(1).varidx = [];
			me.vars(1).variable = [];
			me.vars(1).idx = [];
			me.vars(1).idxcorrect = [];
			me.vars(1).correctedidx = [];
			me.vars(1).correct = [];
			me.vars(1).result = [];
			me.vars(1).trial = [];
			me.vars(1).sTime = [];
			me.vars(1).sT = [];
			me.vars(1).uuid = {};

			uniqueVars = sort(unique([me.trials.variable]));

			for i = 1:length(me.trials)
				trial = me.trials(i);
				var = trial.variable;
				if trial.incorrect == true
					continue
				end
				if trial.variable == 1010
					continue
				end
				idx = find(uniqueVars==var);
				me.vars(idx).name = num2str(var);
				me.vars(idx).var = var;
				me.vars(idx).varidx = [me.vars(idx).varidx idx];
				me.vars(idx).variable = [me.vars(idx).variable var];
				me.vars(idx).idx = [me.vars(idx).idx i];
				me.vars(idx).correct = [me.vars(idx).correct trial.correct];
				if trial.correct > 0
					me.vars(idx).idxcorrect = [me.vars(idx).idxcorrect i];
				end
				me.vars(idx).result = [me.vars(idx).result trial.result];
				me.vars(idx).correctedidx = [me.vars(idx).correctedidx i];
				me.vars(idx).trial = [me.vars(idx).trial; trial];
				me.vars(idx).uuid = [me.vars(idx).uuid, trial.uuid];
				if ~isempty(trial.saccadeTimes)
					me.vars(idx).sTime = [me.vars(idx).sTime trial.saccadeTimes(1)];
				else
					me.vars(idx).sTime = [me.vars(idx).sTime NaN];
				end
				me.vars(idx).sT = [me.vars(idx).sT trial.firstSaccade];
			end
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function parseSecondaryEyePos(me)
			if me.isParsed && isstruct(me.tS)
				f=fieldnames(me.tS.eyePos); %get fieldnames
				re = regexp(f,'^CC','once'); %regexp over the cell
				idx = cellfun(@(c)~isempty(c),re); %check which regexp returned true
				f = f(idx); %use this index
				me.validation(1).uuids = f;
				me.validation.lengthCorrect = length(f);
				if length(me.correct.idx) == me.validation.lengthCorrect
					disp('Secondary Eye Position Data appears consistent with EDF parsed trials')
				else
					warning('Secondary Eye Position Data inconsistent with EDF parsed trials')
				end
			end
		end

		% ===================================================================
		%> @brief
		%>
		%> @param
		%> @return
		% ===================================================================
		function parseFixationPositions(me)
			if me.isParsed
				for i = 1:length(me.trials)
					t = me.trials(i);
					f(1).isFix = false;
					f(1).idx = -1;
					f(1).times = -1;
					f(1).x = -1;
					f(1).y = -1;
					if isfield(t.fixations,'time')
						times = [t.fixations.time];
						fi = find(times > 50);
						if ~isempty(fi)
							f(1).isFix = true;
							f(1).idx = i;
							for jj = 1:length(fi)
								fx =  t.fixations(fi(jj));
								f(1).times(jj) = fx.time;
								f(1).x(jj) = fx.x;
								f(1).y(jj) = fx.y;
							end
						end
					end
					if t.correct == true
						bname='correct';
					elseif t.breakFix == true
						bname='breakFix';
					else
						bname='incorrect';
					end
					if isempty(me.(bname).fixations)
						me.(bname).fixations = f;
					else
						me.(bname).fixations(end+1) = f;
					end
				end

			end

		end

		% ===================================================================
		%> @brief work out which eye(s) the EDF contains, then resolve the
		%> requested me.eyeUsed against them.
		%>
		%> RECORDINGS.eye uses the 1-based EDF encoding 1 = LEFT, 2 = RIGHT,
		%> 3 = BOTH, which is NOT the same as the EyeLink
		%> LEFT_EYE/RIGHT_EYE/BINOCULAR identifiers (0/1/2).
		% ===================================================================
		function detectAvailableEyes(me)
			eye = -1;
			if isfield(me.raw,'RECORDINGS') && ~isempty(me.raw.RECORDINGS)
				e = double([me.raw.RECORDINGS.eye]);
				e = e(e > 0);
				hasL = any(e == 1); hasR = any(e == 2);
				if any(e == 3); hasL = true; hasR = true; end
				if hasL && hasR; eye = me.EYES.BINOCULAR;
				elseif hasL; eye = me.EYES.LEFT;
				elseif hasR; eye = me.EYES.RIGHT;
				end
			end
			if eye == -1 && isfield(me.raw,'FSAMPLE') && isfield(me.raw.FSAMPLE,'gx')
				%> fall back to the samples themselves: the eye that was
				%> not recorded is filled with MISSING_DATA throughout
				gx = double(me.raw.FSAMPLE.gx);
				hasL = mean(gx(1,:) ~= me.MISSING_DATA_VALUE) > 0.5;
				hasR = mean(gx(2,:) ~= me.MISSING_DATA_VALUE) > 0.5;
				if hasL && hasR; eye = me.EYES.BINOCULAR;
				elseif hasL; eye = me.EYES.LEFT;
				elseif hasR; eye = me.EYES.RIGHT;
				end
			end
			me.eyeAvailable = eye;
			resolveEye(me);
		end

		% ===================================================================
		%> @brief intersect the requested me.eyeUsed with me.eyeAvailable
		%> and cache the result in me.eyeUsedResolved.
		% ===================================================================
		function eye = resolveEye(me)
			req = double(me.eyeUsed);
			if ~any(req == [me.EYES.LEFT me.EYES.RIGHT me.EYES.BINOCULAR])
				warning('eyelinkAnalysis:eyeSelector', ...
					['eyeUsed must be LEFT_EYE(0), RIGHT_EYE(1) or ' ...
					'BINOCULAR(2), using BINOCULAR']);
				req = me.EYES.BINOCULAR;
				me.eyeUsed = req;
			end
			avail = me.eyeAvailable;
			switch req
				case me.EYES.BINOCULAR
					if avail == me.EYES.LEFT || avail == me.EYES.RIGHT
						eye = avail; %> only one eye in the file
					else
						eye = me.EYES.BINOCULAR;
					end
				case me.EYES.LEFT
					if avail == me.EYES.RIGHT
						warning('eyelinkAnalysis:eyeUnavailable', ...
							'LEFT eye requested but the EDF only contains RIGHT eye data, using RIGHT');
						eye = me.EYES.RIGHT;
					else
						eye = me.EYES.LEFT;
					end
				otherwise %> RIGHT_EYE
					if avail == me.EYES.LEFT
						warning('eyelinkAnalysis:eyeUnavailable', ...
							'RIGHT eye requested but the EDF only contains LEFT eye data, using LEFT');
						eye = me.EYES.LEFT;
					else
						eye = me.EYES.RIGHT;
					end
			end
			me.eyeUsedResolved = eye;
			if me.verbose
				fprintf('-+-+-> eyelinkAnalysis: EDF contains %s eye data, analysing %s\n', ...
					eyelinkAnalysis.eyeName(avail), eyelinkAnalysis.eyeName(eye));
			end
		end

		% ===================================================================
		%> @brief which eye generated an FEVENT? Binocular EDFs contain a
		%> separate fixation/saccade/blink event for each eye, so events
		%> MUST be demultiplexed on this field or the two eyes' events are
		%> interleaved into one list.
		%>
		%> @param evt FEVENT structure
		%> @param default eye to use if the event has no eye field
		% ===================================================================
		function eye = eventEye(me, evt, default)
			eye = default;
			if isfield(evt,'eye') && ~isempty(evt.eye)
				e = double(evt.eye);
				if e == me.EYES.LEFT || e == me.EYES.RIGHT
					eye = e;
				end
			end
		end

		% ===================================================================
		%> @brief the eye whose data fills the summary trial fields
		%> (gx, gy, fixations, saccades): the resolved eye for monocular
		%> analysis, LEFT when both eyes are analysed.
		% ===================================================================
		function eye = primaryEye(me)
			if me.eyeUsedResolved == me.EYES.BINOCULAR
				eye = me.EYES.LEFT;
			else
				eye = me.eyeUsedResolved;
			end
		end

		% ===================================================================
		%> @brief copy the sample based eye data for one trial. Both eyes
		%> are always extracted (FSAMPLE rows 1 and 2 = LEFT_EYE/RIGHT_EYE),
		%> the summary gx/gy/pa/hx/hy fields follow the primary eye.
		%>
		%> @param t trial structure
		%> @param idx logical index into me.raw.FSAMPLE
		%> @return t updated trial structure
		% ===================================================================
		function t = fillSampleData(me, t, idx)
			t.times = double(me.raw.FSAMPLE.time(idx));
			t.times = t.times - t.rtstarttime;
			t.timeRange = [t.times(1) t.times(end)];
			if me.sampleRate == 2000
				evenidx = fliplr(logical(mod(1:length(t.times),2)));
				t.times(evenidx) = t.times(evenidx) + 0.5;
			end
			%> raw pixel gaze, centred on the display centre
			t.gxL = double(me.raw.FSAMPLE.gx(me.EYES.LEFT + 1, idx)) - me.display(1)/2;
			t.gyL = double(me.raw.FSAMPLE.gy(me.EYES.LEFT + 1, idx)) - me.display(2)/2;
			t.paL = double(me.raw.FSAMPLE.pa(me.EYES.LEFT + 1, idx));
			t.hxL = double(me.raw.FSAMPLE.hx(me.EYES.LEFT + 1, idx));
			t.hyL = double(me.raw.FSAMPLE.hy(me.EYES.LEFT + 1, idx));
			t.gxR = double(me.raw.FSAMPLE.gx(me.EYES.RIGHT + 1, idx)) - me.display(1)/2;
			t.gyR = double(me.raw.FSAMPLE.gy(me.EYES.RIGHT + 1, idx)) - me.display(2)/2;
			t.paR = double(me.raw.FSAMPLE.pa(me.EYES.RIGHT + 1, idx));
			t.hxR = double(me.raw.FSAMPLE.hx(me.EYES.RIGHT + 1, idx));
			t.hyR = double(me.raw.FSAMPLE.hy(me.EYES.RIGHT + 1, idx));
			switch me.primaryEye
				case me.EYES.RIGHT
					t.gx = t.gxR; t.gy = t.gyR; t.pa = t.paR;
					t.hx = t.hxR; t.hy = t.hyR;
				otherwise %> LEFT_EYE
					t.gx = t.gxL; t.gy = t.gyL; t.pa = t.paL;
					t.hx = t.hxL; t.hy = t.hyL;
			end
		end

		% ===================================================================
		%> @brief
		%>
		% ===================================================================
		function [outx, outy] = toDegrees(me,in)
			if length(in)==2
				outx = (in(1) - me.xCenter) / me.ppd_;
				outy = (in(2) - me.yCenter) / me.ppd_;
			else
				outx = [];
				outy = [];
			end
		end

		% ===================================================================
		%> @brief
		%>
		% ===================================================================
		function [outx, outy] = toPixels(me,in)
			if length(in)==2
				outx = (in(1) * me.ppd_) + me.xCenter;
				outy = (in(2) * me.ppd_) + me.yCenter;
			else
				outx = [];
				outy = [];
			end
		end

		% ===================================================================
		%> @brief computeFullSaccades - run NH2010 classification on all trials
		%>
		% ===================================================================
		function computeFullSaccades(me)
			assert(exist('runNH2010Classification.m','file') > 0, ...
				'Please add NystromHolmqvist2010 to path!');
			% Ensure ETparams is initialised (constructor should have done this,
			%> but guard here in case object was loaded from a .mat file)
			if isempty(me.ETparams)
				me.ETparams = defaultParameters;
				me.ETparams.extraCut                   = [0 0];
				me.ETparams.qInterpMissingPos          = true;
				me.ETparams.cutPosTraceMode            = 1;
				me.ETparams.cutVelTraceMode            = 1;
				me.ETparams.cutSaccadeSkipWindow       = 1;
				me.ETparams.screen.resolution          = [me.resolution(1) me.resolution(2)];
				me.ETparams.screen.size                = [me.resolution(1)/me.pixelsPerCm/100 me.resolution(2)/me.pixelsPerCm/100];
				me.ETparams.screen.viewingDist         = me.distance/100;
				me.ETparams.screen.dataCenter          = [me.resolution(1)/2 me.resolution(2)/2];
				me.ETparams.screen.subjectStraightAhead= [me.resolution(1)/2 me.resolution(2)/2];
				me.ETparams.data.alsoStoreComponentDerivs = true;
				me.ETparams.data.detrendWithMedianFilter   = true;
				me.ETparams.data.applySaccadeTemplate      = true;
				me.ETparams.data.minDur                    = 100;
				me.ETparams.fixation.doClassify            = true;
				me.ETparams.blink.replaceWithInterp        = true;
				me.ETparams.blink.replaceVelWithNan        = true;
			end
			me.ETparams.samplingFreq = me.sampleRate;

			% process params
			ETparams = prepareParameters(me.ETparams);

			eye = me.eyeUsedResolved;
			if eye < 0; eye = me.EYES.BINOCULAR; end
			hasL = me.eyeAvailable ~= me.EYES.RIGHT; %> LEFT or BINOCULAR or unknown
			hasR = me.eyeAvailable ~= me.EYES.LEFT; %> RIGHT or BINOCULAR or unknown

			for ii = 1:length(me.trials)
				fprintf('--->>> Full saccadic analysis of Trial %i:\n', ii);
				%> gx/gy are centred at 0 (pixels - display/2); NH2010 needs
				%> top-left-origin pixel coordinates, so add back display/2.
				%> Each eye is classified separately, NH2010 works on a
				%> single eye position trace.
				t = me.trials(ii).times; %> already in ms
				if hasL
					dataL = classify(me.trials(ii).gxL, me.trials(ii).gyL, me.trials(ii).paL, t);
				else
					dataL = struct([]);
				end
				if hasR
					dataR = classify(me.trials(ii).gxR, me.trials(ii).gyR, me.trials(ii).paR, t);
				else
					dataR = struct([]);
				end
				me.trials(ii).dataL = dataL;
				me.trials(ii).dataR = dataR;
				switch eye
					case me.EYES.RIGHT
						me.trials(ii).data = dataR;
					otherwise %> LEFT_EYE or BINOCULAR (LEFT is primary)
						me.trials(ii).data = dataL;
				end
			end

			function data = classify(x, y, p, tIn)
				%> run NH2010 classification for a single eye
				x = x + me.display(1)/2;
				y = y + me.display(2)/2;
				if length(x) < me.ETparams.data.minDur
					data = struct([]);
				else
					data = runNH2010Classification(x, y, p, ETparams, tIn);
					data = replaceMissing(data, ETparams.qInterpMissingPos);
				end
			end
		end

		% ===================================================================
		%> @brief
		%>
		% ===================================================================
		function computeMicrosaccades(me)
			VFAC=me.VFAC;
			MINDUR=me.MINDUR;
			sampleRate = me.sampleRate;
			eye = me.eyeUsedResolved;
			if eye < 0; eye = me.EYES.BINOCULAR; end
			pb = textprogressbar(length(me.trials),'startmsg','Loading trials to compute microsaccades: ','showactualnum',true);
			cms = tic;
			for jj = 1:length(me.trials)
				if me.trials(jj).incorrect == true || me.trials(jj).breakFix == true || me.trials(jj).unknown == true;	continue;	end
				samples = []; sac = []; sacl = []; sacr = []; bsac = [];
				radius = []; radiusl = []; radiusr = [];
				me.trials(jj).msacc = struct([]);
				me.trials(jj).msaccL = struct([]);
				me.trials(jj).msaccR = struct([]);
				me.trials(jj).binocSaccades = struct([]);
				me.trials(jj).monocularL = struct([]);
				me.trials(jj).monocularR = struct([]);
				me.trials(jj).sampleSaccades = [];
				me.trials(jj).microSaccades = [];
				me.trials(jj).microSaccadesL = [];
				me.trials(jj).microSaccadesR = [];
				%> samples = [time(s) xL yL xR yR] in degrees. Missing
				%> samples (blinks) are interpolated, otherwise the large
				%> MISSING_DATA jumps generate spurious saccade candidates
				samples(:,1) = me.trials(jj).times/1e3;
				samples(:,2) = cleanTrace(me.trials(jj).gxL) / me.ppd_;
				samples(:,3) = cleanTrace(me.trials(jj).gyL) / me.ppd_;
				samples(:,4) = cleanTrace(me.trials(jj).gxR) / me.ppd_;
				samples(:,5) = cleanTrace(me.trials(jj).gyR) / me.ppd_;
				try
					switch eye
						case me.EYES.LEFT
							[sac, radius] = microsacc(samples(:,2:3), ...
								vecvel(samples(:,2:3),sampleRate,2),VFAC,MINDUR);
						case me.EYES.RIGHT
							[sac, radius] = microsacc(samples(:,4:5), ...
								vecvel(samples(:,4:5),sampleRate,2),VFAC,MINDUR);
						otherwise %> BINOCULAR
							vl = vecvel(samples(:,2:3),sampleRate,2);
							vr = vecvel(samples(:,4:5),sampleRate,2);
							[sacl, radiusl] = microsacc(samples(:,2:3),vl,VFAC,MINDUR);
							[sacr, radiusr] = microsacc(samples(:,4:5),vr,VFAC,MINDUR);
							%> pair coincident left and right eye saccades
							[bsac, monol, monor] = binsacc(sacl,sacr);
							%> average the parameters over both eyes
							sac = saccpar(bsac);
					end
					me.trials(jj).radius = radius;
					me.trials(jj).radiusL = radiusl;
					me.trials(jj).radiusR = radiusr;
					if eye == me.EYES.BINOCULAR
						me.trials(jj).msacc = binocStruct(sac, samples, sampleRate);
						me.trials(jj).msaccL = sacStruct(sacl, samples);
						me.trials(jj).msaccR = sacStruct(sacr, samples);
						me.trials(jj).binocSaccades = me.trials(jj).msacc;
						me.trials(jj).monocularL = sacStruct(monol, samples);
						me.trials(jj).monocularR = sacStruct(monor, samples);
						me.trials(jj).microSaccadesL = microTimes(me.trials(jj).msaccL);
						me.trials(jj).microSaccadesR = microTimes(me.trials(jj).msaccR);
					else
						me.trials(jj).msacc = sacStruct(sac, samples);
						if eye == me.EYES.LEFT
							me.trials(jj).msaccL = me.trials(jj).msacc;
						else
							me.trials(jj).msaccR = me.trials(jj).msacc;
						end
					end
					if ~isempty(me.trials(jj).msacc)
						me.trials(jj).sampleSaccades = [me.trials(jj).msacc(:).time];
						me.trials(jj).microSaccades = [me.trials(jj).sampleSaccades([me.trials(jj).msacc(:).isMicroSaccade])];
					else
						me.trials(jj).sampleSaccades = NaN;
						me.trials(jj).microSaccades = NaN;
					end
					if isempty(me.trials(jj).microSaccades); me.trials(jj).microSaccades = NaN; end
					if isempty(me.trials(jj).microSaccadesL); me.trials(jj).microSaccadesL = NaN; end
					if isempty(me.trials(jj).microSaccadesR); me.trials(jj).microSaccadesR = NaN; end
				catch ME
					%getReport(ME)
				end
				pb(jj)
			end
			fprintf('<strong>:#:</strong> Parsing MicroSaccades took <strong>%g secs</strong>\n', round(toc(cms)))

			function x = cleanTrace(xIn)
				%> replace missing samples (MISSING_DATA, shifted by the
				%> display centre offset) with a linear interpolation
				x = double(xIn);
				bad = isnan(x) | x < me.MISSING_DATA_VALUE;
				if ~any(bad); return; end
				if all(bad); x(:) = 0; return; end
				good = find(~bad);
				vals = interp1(good, x(good), find(bad), 'linear', 'extrap');
				%> clip extrapolated ends to the observed range
				vals = min(max(vals, min(x(good))), max(x(good)));
				x(bad) = vals;
			end

			function ms = sacStruct(sacIn, samplesIn)
				%> convert a 7 column microsacc matrix into a struct array
				ms = struct([]);
				if isempty(sacIn); return; end
				for ii = 1:size(sacIn,1)
					ms(ii).time = samplesIn(sacIn(ii,1),1);
					ms(ii).endtime = samplesIn(sacIn(ii,2),1);
					ms(ii).duration = ms(ii).endtime - ms(ii).time;
					ms(ii).velocity = sacIn(ii,3);
					ms(ii).dx = sacIn(ii,4);
					ms(ii).dy = sacIn(ii,5);
					ms(ii).dX = sacIn(ii,6);
					ms(ii).dY = sacIn(ii,7);
					[theta,rho] = cart2pol(sacIn(ii,6),sacIn(ii,7));
					ms(ii).theta = me.rad2ang(theta);
					ms(ii).rho = rho;
					ms(ii).isMicroSaccade = rho <= me.minSaccadeDistance;
				end
			end

			function ms = binocStruct(sacIn, samplesIn, rate)
				%> convert a 9 column binocular saccpar matrix into a struct
				%> array: [onset offset duration delay vpeak dist angle1
				%> amplitude angle2], duration and delay are in samples
				ms = struct([]);
				if isempty(sacIn); return; end
				for ii = 1:size(sacIn,1)
					ms(ii).time = samplesIn(sacIn(ii,1),1);
					ms(ii).endtime = samplesIn(sacIn(ii,2),1);
					ms(ii).duration = sacIn(ii,3)/rate;
					ms(ii).delay = sacIn(ii,4)/rate;
					ms(ii).velocity = sacIn(ii,5);
					ms(ii).dist = sacIn(ii,6);
					ms(ii).angle = me.rad2ang(sacIn(ii,7));
					ms(ii).ampl = sacIn(ii,8);
					ms(ii).angle2 = me.rad2ang(sacIn(ii,9));
					ms(ii).rho = sacIn(ii,8);
					ms(ii).isMicroSaccade = sacIn(ii,8) <= me.minSaccadeDistance;
				end
			end

			function t = microTimes(msIn)
				%> microsaccade onset times from a msacc struct array
				if isempty(msIn)
					t = [];
				else
					t = [msIn([msIn.isMicroSaccade]).time];
				end
			end

			function v = vecvel(xx,SAMPLING,TYPE)
				%------------------------------------------------------------
				%  FUNCTION vecvel.m
				%  Calculation of eye velocity from position data
				%
				%  INPUT:
				%   xy(1:N,1:2)     raw data, x- and y-components of the time series
				%   SAMPLING        sampling rate (number of samples per second)
				%   TYPE            velocity type: TYPE=2 recommended
				%
				%  OUTPUT:
				%   v(1:N,1:2)      velocity, x- and y-components
				%-------------------------------------------------------------

				N = length(xx);            % length of the time series
				v = zeros(N,2);

				switch TYPE
					case 1
						v(2:N-1,:) = [xx(3:end,:) - xx(1:end-2,:)]*SAMPLING/2;
					case 2
						v(3:N-2,:) = [xx(5:end,:) + xx(4:end-1,:) - xx(2:end-3,:) - xx(1:end-4,:)]*SAMPLING/6;
						v(2,:)     = [xx(3,:) - xx(1,:)]*SAMPLING/2;
						v(N-1,:)   = [xx(end,:) - xx(end-2,:)]*SAMPLING/2;
				end
				return
			end

			function [sac, radius] = microsacc(x,vel,VFAC,MINDUR)
				%-------------------------------------------------------------------
				%  FUNCTION microsacc.m
				%  Detection of monocular candidates for microsaccades;
				%
				%  INPUT:
				%   x(:,1:2)         position vector
				%   vel(:,1:2)       velocity vector
				%   VFAC             relative velocity threshold
				%   MINDUR           minimal saccade duration
				%
				%  OUTPUT:
				%   radius         threshold velocity (x,y) used to distinguish microsaccs
				%   sac(1:num,1)   onset of saccade
				%   sac(1:num,2)   end of saccade
				%   sac(1:num,3)   peak velocity of saccade (vpeak)
				%   sac(1:num,4)   horizontal component     (dx)
				%   sac(1:num,5)   vertical component       (dy)
				%   sac(1:num,6)   horizontal amplitude     (dX)
				%   sac(1:num,7)   vertical amplitude       (dY)
				%---------------------------------------------------------------------
				% SDS... VFAC (relative velocity threshold) E&M 2006 use a value of VFAC=5

				% compute threshold
				% SDS... this is sqrt[median(x^2) - (median x)^2]
				msdx = sqrt( median(vel(:,1).^2) - (median(vel(:,1)))^2 );
				msdy = sqrt( median(vel(:,2).^2) - (median(vel(:,2)))^2 );
				if msdx<realmin
					msdx = sqrt( mean(vel(:,1).^2) - (mean(vel(:,1)))^2 );
					if msdx<realmin
						disp(['TRIAL: ' num2str(jj) ' msdx<realmin in eyelinkAnalysis.microsacc']);
					end
				end
				if msdy<realmin
					msdy = sqrt( mean(vel(:,2).^2) - (mean(vel(:,2)))^2 );
					if msdy<realmin
						disp(['TRIAL: ' num2str(jj) ' msdy<realmin in eyelinkAnalysis.microsacc']);
					end
				end
				radiusx = VFAC*msdx;
				radiusy = VFAC*msdy;
				radius = [radiusx radiusy];

				% compute test criterion: ellipse equation
				test = (vel(:,1)/radiusx).^2 + (vel(:,2)/radiusy).^2;
				indx = find(test>1);

				% determine saccades
				% SDS..  this loop reads through the index of above-threshold velocities,
				%        storing the beginning and end of each period (i.e. each saccade)
				%        as the position in the overall time series of data submitted
				%        to the analysis
				N = length(indx);
				sac = [];
				nsac = 0;
				dur = 1;
				a = 1;
				k = 1;
				while k<N
					if indx(k+1)-indx(k)==1     % looks 1 instant ahead of current instant
						dur = dur + 1;
					else
						if dur>=MINDUR
							nsac = nsac + 1;
							b = k;             % hence b is the last instant of the consecutive series constituting a microsaccade
							sac(nsac,:) = [indx(a) indx(b)];
						end
						a = k+1;
						dur = 1;
					end
					k = k + 1;
				end

				% check for minimum duration
				% SDS.. this just deals with the final set of above threshold
				%       velocities; adds it to the list if the duration is long enough
				if dur>=MINDUR
					nsac = nsac + 1;
					b = k;
					sac(nsac,:) = [indx(a) indx(b)];
				end

				% compute peak velocity, horizonal and vertical components
				for s=1:nsac
					% onset and offset
					a = sac(s,1);
					b = sac(s,2);
					% saccade peak velocity (vpeak)
					vpeak = max( sqrt( vel(a:b,1).^2 + vel(a:b,2).^2 ) );
					sac(s,3) = vpeak;
					% saccade vector (dx,dy)            SDS..  this is the difference between initial and final positions
					dx = x(b,1)-x(a,1);
					dy = x(b,2)-x(a,2);
					sac(s,4) = dx;
					sac(s,5) = dy;

					% saccade amplitude (dX,dY)         SDS.. this is the difference between max and min positions over the excursion of the msac
					i = sac(s,1):sac(s,2);
					[minx, ix1] = min(x(i,1));              %       dX > 0 signifies rightward  (if ix2 > ix1)
					[maxx, ix2] = max(x(i,1));              %       dX < 0 signifies  leftward  (if ix2 < ix1)
					[miny, iy1] = min(x(i,2));              %       dY > 0 signifies    upward  (if iy2 > iy1)
					[maxy, iy2] = max(x(i,2));              %       dY < 0 signifies  downward  (if iy2 < iy1)
					dX = sign(ix2-ix1)*(maxx-minx);
					dY = sign(iy2-iy1)*(maxy-miny);
					sac(s,6:7) = [dX dY];
				end

			end

			function [sac, monol, monor] = binsacc(sacl,sacr)
				%-------------------------------------------------------------------
				%  FUNCTION binsacc.m
				%
				%  INPUT: saccade matrices from FUNCTION microsacc.m
				%   sacl(:,1:7)       microsaccades detected from left eye
				%   sacr(:,1:7)       microsaccades detected from right eye
				%
				%  OUTPUT:
				%   sac(:,1:14)       binocular microsaccades (right eye/left eye)
				%   monol(:,1:7)      monocular microsaccades of the left eye
				%   monor(:,1:7)      monocular microsaccades of the right eye
				%---------------------------------------------------------------------
				% SDS.. The aim of this routine is to pair up msaccs in L & R eyes that are
				%       coincident in time. Some msaccs in one eye may not have a matching
				%       msacc in the other; the code also seems to allow for a msacc in one
				%       eye matching 2 events in the other eye - in which case the
				%       larger amplitude one is selected, and the other discarded.

				if size(sacr,1)*size(sacl,1)>0

					% determine saccade clusters
					TR = max(sacr(:,2));
					TL = max(sacl(:,2));
					T = max([TL TR]);
					s = zeros(1,T+1);
					for i=1:size(sacl,1)
						s(sacl(i,1)+1:sacl(i,2)) = 1;   % SDS.. creates time-series with 1 for duration of left eye  msacc events and 0 for duration of intervals
						% NB.   sacl(i,1)+1    the +1 is necessary for the diff function [line 219] to correctly pick out the start instants of msaccs
					end
					for i=1:size(sacr,1)
						s(sacr(i,1)+1:sacr(i,2)) = 1;   % SDS.. superimposes similar for right eye; hence a time-series of binocular events
					end                                 %   ... 'binocular' means that either L, R or both eyes moved
					s(1) = 0;
					s(end) = 0;
					m = find(diff(s~=0));   % SDS.. finds time series positions of start and ends of (binocular) m.saccd phases
					N = length(m)/2;        % SDS.. N = number of microsaccades
					m = reshape(m,2,N)';    % SDS.. col 1 is all sacc onsets; col 2 is all sacc end points

					% determine binocular saccades
					NB = 0;
					NR = 0;
					NL = 0;
					sac = [];
					monol = [];
					monor = [];
					% SDS..  the loop counts through each position in the binoc list
					for i=1:N                                               % ..  'find' operates on the sacl (& sacr) matrices;
						l = find( m(i,1)<=sacl(:,1) & sacl(:,2)<=m(i,2) );  % ..   finds position of msacc in L eye list to match the timing of each msacc in binoc list (as represented by 'm')
						r = find( m(i,1)<=sacr(:,1) & sacr(:,2)<=m(i,2) );  % ..   finds position of msacc in R eye list ...
						% ..   N.B. some 'binoc' msaccs will not match one or other of the monoc lists
						if length(l)*length(r)>0                            % SDS..   Selects binoc msaccs.  [use of 'length' function is a bit quaint..  l and r should not be vectors, but single values..?]
							ampr = sqrt(sacr(r,6).^2+sacr(r,7).^2);         % ..      is allowing for 2 (or more) discrete monocular msaccs coinciding with a single event in the 'binoc' list
							ampl = sqrt(sacl(l,6).^2+sacl(l,7).^2);
							[h ir] = max(ampr);                             % hence r(ir) in L241 is the position in sacr of the larger amplitude saccade (if there are 2 or more that occurence of binoc saccade)
							[h il] = max(ampl);                             % hence l(il) in L241 is the position in sacl of the larger amplitude saccade (if there are 2 or more that occurence of binoc saccade)
							NB = NB + 1;
							sac(NB,:) = [sacr(r(ir),:) sacl(l(il),:)];      % ..      the final compilation selects the larger amplitude msacc to represent the msacc in that eye
						else
							% determine monocular saccades
							if isempty(l)                                 % If no msacc in L eye
								NR = NR + 1;
								monor(NR,:) = sacr(r,:);                    %..  record R eye monoc msacc.
							end
							if isempty(r)                                 %If no msacc in R eye
								NL = NL + 1;
								monol(NL,:) = sacl(l,:);                    %..  record L eye monoc msacc
							end
						end
					end
				else
					% special cases of exclusively monocular saccades
					if size(sacr,1)==0
						sac = [];
						monor = [];
						monol = sacl;
					end
					if size(sacl,1)==0
						sac = [];
						monol = [];
						monor = sacr;
					end
				end
			end

			function sac = saccpar(bsac)
				%-------------------------------------------------------------------
				%  FUNCTION saccpar.m
				%  Calculation of binocular saccade parameters;
				%
				%  INPUT: binocular saccade matrix from FUNCTION binsacc.m
				%   sac(:,1:14)       binocular microsaccades
				%
				%  OUTPUT:
				%   sac(:,1:9)        parameters averaged over left and right eye data
				%---------------------------------------------------------------------
				if size(bsac,1)>0
					sacr = bsac(:,1:7);
					sacl = bsac(:,8:14);

					% 1. Onset
					a = min([sacr(:,1)'; sacl(:,1)'])';     % produces single column vector of ealier onset in L v R eye msaccs

					% 2. Offset
					b = max([sacr(:,2)'; sacl(:,2)'])';     % produces single column vector of later offset in L v R eye msaccs

					% 3. Duration
					DR = sacr(:,2)-sacr(:,1)+1;
					DL = sacl(:,2)-sacl(:,1)+1;
					D = (DR+DL)/2;

					% 4. Delay between eyes
					delay = sacr(:,1) - sacl(:,1);

					% 5. Peak velocity
					vpeak = (sacr(:,3)+sacl(:,3))/2;

					% 6. Saccade distance
					dist = (sqrt(sacr(:,4).^2+sacr(:,5).^2)+sqrt(sacl(:,4).^2+sacl(:,5).^2))/2;
					angle1 = atan2((sacr(:,5)+sacl(:,5))/2,(sacr(:,4)+sacl(:,4))/2);

					% 7. Saccade amplitude
					ampl = (sqrt(sacr(:,6).^2+sacr(:,7).^2)+sqrt(sacl(:,6).^2+sacl(:,7).^2))/2;
					angle2 = atan2((sacr(:,7)+sacl(:,7))/2,(sacr(:,6)+sacl(:,6))/2);        %SDS..  NB 'atan2'function operates on (y,x) - not (x,y)!

					sac = [a b D delay vpeak dist angle1 ampl angle2];
				else
					sac = [];
				end
			end

		end

	end

end

