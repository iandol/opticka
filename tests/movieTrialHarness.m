function res = movieTrialHarness(opts)
% MOVIETRIALHARNESS  Reproduce movieStimulus playback bugs across MOC trials.
%>
%> This is a minimal, standalone harness that mimics what runMOC() does in
%> optickaTest.m, but with only a few stimuli so movie timing can be
%> measured frame by frame:
%>
%>   1. open a (windowed) PTB screen via screenManager
%>   2. metaStimulus with a movieStimulus + filler stimuli, then setup()
%>   3. "GPU warm up": draw()/animate()/flip() for a few seconds
%>   4. update(stims)                     <- as runMOC does after warm up
%>   5. for each trial:
%>        blank period:  only flip() + staggered update(stims, i) one
%>                       stimulus per blank frame (exactly like
%>                       runExperiment.updateMOCTask)
%>        stimulus time: draw(stims) -> animate(stims) -> flip()
%>
%> Per frame we log the movie's own clock (Screen GetMovieTimeIndex), the
%> texture handle movieStimulus currently holds, and whether a new movie
%> frame was delivered. Per trial we then report the number of distinct
%> movie frames shown, the rate they arrived at while they were arriving,
%> and how long the final frame sat static on screen. A healthy movie
%> stimulus shows ~fileFps frames spread over the whole trial; the bug shows
%> a fast burst of frames followed by a long static tail, or no new frames.
%>
%> Usage:
%>   res = movieTrialHarness;                        % defaults, 3 trials
%>   res = movieTrialHarness('nTrials',5,'plot',true);
%>   res = movieTrialHarness('blocking',1);          % blocking GetMovieImage
%>   res = movieTrialHarness('nFiller',11);          % mirror optickaTest (12 stims)
%>   res = movieTrialHarness('nFiller',0);           % movie on its own
%>
%> Copyright (c) 2026 Ian Max Andolina — LGPL3, see LICENCE.md
% ========================================================================

	arguments (Input)
		%> number of trials to play
		opts.nTrials (1,1) double = 3
		%> stimulus on time in seconds (myTask.trialTime in optickaTest)
		opts.trialTime (1,1) double = 1
		%> inter-trial blank time in seconds (myTask.isTime)
		opts.isTime (1,1) double = 0.25
		%> GPU warm up time in seconds (runMOC draws fps*2 frames)
		opts.warmUp (1,1) double = 1
		%> number of extra stimuli in the metaStimulus
		opts.nFiller (1,1) double = 4
		%> dispatch update() one stimulus per blank frame like runMOC, else
		%> update the whole metaStimulus in one go
		opts.stagger logical = true
		%> movieStimulus blocking flag (empty = class default)
		opts.blocking = []
		%> movieStimulus preloadSecs (empty = class default)
		opts.preloadSecs = []
		%> movieStimulus pixelFormat (empty = class default)
		opts.pixelFormat = []
		%> movieStimulus async flag (empty = class default)
		opts.async = []
		%> ask PTB to return per-frame presentation timestamps
		%> (specialFlags2Frame = 0) so frame identity can be verified
		opts.timestamps logical = true
		%> movie file (empty = class default monkey-dance.avi)
		opts.filePath char = ''
		%> window rect
		opts.windowed = [0 0 800 600]
		%> plot a per-frame timing figure at the end
		opts.plot logical = false
		%> print per-frame log (very verbose)
		opts.verbose logical = false
	end

	res = struct('opts',opts,'frames',[],'trials',[],'fps',[],'movieFps',[],'movieFrames',[]);

	%> only touch the MATLAB path when opticka is not already available:
	%> re-running addOptickaToPath re-resolves classes, which would defeat
	%> a test that deliberately shadows the class
	if isempty(which('movieStimulus')); addOptickaToPath; end
	sca;

	sM = screenManager('windowed',opts.windowed,'disableSyncTests',true,...
		'backgroundColour',[0.5 0.5 0.5],'blend',true,'bitDepth','8bit','debug',true);
	open(sM);

	%--------------------build the stimuli, movie last (drawn on top)
	stims = metaStimulus;
	if opts.nFiller >= 1
		stims{1} = gratingStimulus('sf',2,'tf',4,'contrast',0.7,'size',3,...
			'xPosition',6,'yPosition',0,'name','filler grating');
	end
	if opts.nFiller >= 2
		stims{2} = discStimulus('type','flash','speed',2,'xPosition',4,...
			'yPosition',4,'size',3,'name','filler disc');
	end
	if opts.nFiller >= 3
		stims{3} = gaborStimulus('sf',1,'contrast',0.75,'tf',3,'size',3,...
			'xPosition',-5,'yPosition',-5,'name','filler gabor');
	end
	if opts.nFiller >= 4
		stims{4} = barStimulus('type','checkerboard','sf',2,'barWidth',1,...
			'barHeight',4,'speed',4,'startPosition',-4,'name','filler bar');
	end
	for i = 5:opts.nFiller
		stims{i} = gratingStimulus('sf',1+i,'tf',2,'size',2,...
			'xPosition',-6,'yPosition',6,'name',sprintf('filler %i',i));
	end
	mArgs = {'speed',1,'xPosition',0,'yPosition',0,'size',4,...
		'name','harness movie'};
	if ~isempty(opts.blocking); mArgs = [mArgs {'blocking',opts.blocking}]; end
	if ~isempty(opts.preloadSecs); mArgs = [mArgs {'preloadSecs',opts.preloadSecs}]; end
	if ~isempty(opts.pixelFormat); mArgs = [mArgs {'pixelFormat',opts.pixelFormat}]; end
	if ~isempty(opts.filePath); mArgs = [mArgs {'filePath',opts.filePath}]; end
	movie = movieStimulus(mArgs);
	if ~isempty(opts.async)
		movie.async = opts.async;
	end
	if opts.timestamps
		movie.specialFlags2Frame = 0;
	end
	stims{opts.nFiller+1} = movie;
	nStim = stims.n;

	cleanupObj = onCleanup(@() cleanupAll(stims,sM));

	setup(stims, sM);
	res.movieFps = movie.fps;
	res.movieFrames = movie.count;
	if isempty(res.movieFrames); res.movieFrames = round(movie.duration*movie.fps); end
	res.fps = sM.screenVals.fps;

	fprintf('\n===== movieTrialHarness: %s\n',movie.currentFile);
	fprintf('===== movie %.3fs @ %g fps (%i frames) | screen %g Hz | %i stimuli\n',...
		movie.duration,movie.fps,res.movieFrames,sM.screenVals.fps,nStim);
	fprintf('===== blocking %g | preloadSecs %g | specialFlagsOpen %g | stagger %i\n\n',...
		movie.blocking,movie.preloadSecs,movie.specialFlagsOpen,opts.stagger);

	%--------------------logging
	N = 30000;
	logVbl = nan(1,N); logPhase = zeros(1,N); logNew = false(1,N);
	logBuf = nan(1,N); logClock = nan(1,N); logNeed = false(1,N);
	logTrial = zeros(1,N); logUpd = false(1,N); logDrawMs = nan(1,N); k = 0;

	%--------------------GPU warm up, exactly like runMOC
	if opts.warmUp > 0
		fprintf('Warming up...\n');
		show(stims);
		nw = round(sM.screenVals.fps*opts.warmUp);
		for i = 1:nw
			draw(stims); drawBackground(sM); finishDrawing(sM); animate(stims); flip(sM);
		end
		update(stims); %runMOC does this to set stimuli back to their start state
		fprintf('Warm up done: movie clock %.4f, needPlayMovie %i\n\n',...
			movieClock(movie),movie.needPlayMovie);
	end

	%--------------------trial loop
	lastvbl = Screen('Flip',sM.win);
	trialStart = lastvbl;
	prevBuf = movie.buffertex;

	for trial = 1:opts.nTrials
		%================== BLANK: no draw, staggered per-stimulus update
		blankEnd = trialStart + opts.isTime;
		blankTick = 0;
		while true
			blankTick = blankTick + 1;
			[vbl] = Screen('Flip',sM.win,lastvbl + sM.screenVals.halfisi);
			lastvbl = vbl;
			didUpd = false;
			if opts.stagger
				if blankTick > 2 && blankTick <= nStim + 2
					update(stims, blankTick-2); didUpd = (blankTick-2) == nStim;
				end
			elseif blankTick == 2
				update(stims); didUpd = true;
			end
			k = k + 1;
			logVbl(k) = vbl; logPhase(k) = 0; logTrial(k) = trial;
			logBuf(k) = bufVal(movie); logClock(k) = movieClock(movie);
			logNeed(k) = movie.needPlayMovie; logUpd(k) = didUpd;
			if vbl >= blankEnd; break; end
		end
		blankTicks(trial) = blankTick; %#ok<AGROW>
		% runExperiment flushes any stimuli the staggered dispatch did not
		% reach before the stimulus is shown; mirror that here
		if opts.stagger && blankTick - 2 < nStim
			updated = min(max(blankTick-2,0),nStim);
			for i = updated+1:nStim
				update(stims,i);
			end
			logUpd(k) = true;
		end

		%================== STIMULUS: draw + animate + flip, like runMOC
		stimEnd = lastvbl + opts.trialTime;
		while true
			tdraw = tic;
			draw(stims);
			drawMs = toc(tdraw)*1000;
			finishDrawing(sM);
			animate(stims);
			[vbl] = Screen('Flip',sM.win,lastvbl + sM.screenVals.halfisi);
			lastvbl = vbl;
			if opts.timestamps
				newFrame = movieClock(movie) >= 0;
			else
				newFrame = ~isempty(movie.buffertex) && ~isequal(movie.buffertex,prevBuf);
			end
			prevBuf = movie.buffertex;
			k = k + 1;
			logVbl(k) = vbl; logPhase(k) = 1; logTrial(k) = trial;
			logBuf(k) = bufVal(movie); logClock(k) = movieClock(movie);
			logNeed(k) = movie.needPlayMovie; logNew(k) = newFrame;
			logDrawMs(k) = drawMs;
			if vbl >= stimEnd; break; end
		end
		trialStart = lastvbl;
	end

	logVbl = logVbl(1:k); logPhase = logPhase(1:k); logNew = logNew(1:k);
	logBuf = logBuf(1:k); logClock = logClock(1:k); logNeed = logNeed(1:k);
	logTrial = logTrial(1:k); logUpd = logUpd(1:k); logDrawMs = logDrawMs(1:k);
	res.frames = table((1:k)',logTrial',logVbl',logPhase',logNew',...
		logBuf',logClock',logNeed',logUpd',logDrawMs',...
		'VariableNames',{'frame','trial','vbl','isStim','newFrame','buffertex',...
		'movieClock','needPlayMovie','movieUpdate','drawMs'});

	%--------------------per-trial summary
	fprintf('%-6s %-8s %-9s %-10s %-11s %-9s %-9s %-9s %-10s %s\n',...
		'Trial','StimDur','NewFrm','FileFrm','ActiveFPS','FileFPS','FirstTI','LastTI','StaticTail','Verdict');
	for trial = 1:opts.nTrials
		idx = find(logTrial == trial & logPhase == 1);
		newIdx = idx(logNew(idx));
		t = logVbl(idx); t = t - t(1);
		if isempty(newIdx)
			nNew = 0; activeFps = 0; maxGap = t(end); staticTail = t(end);
			firstTI = NaN; lastTI = NaN;
		else
			nNew = numel(newIdx);
			if nNew > 1
				activeFps = (nNew-1) / (logVbl(newIdx(end)) - logVbl(newIdx(1)));
				maxGap = max(diff(logVbl(newIdx)));
			else
				activeFps = 0; maxGap = t(end);
			end
			staticTail = t(end) - (logVbl(newIdx(end)) - logVbl(idx(1)));
			firstTI = logClock(newIdx(1)); lastTI = logClock(newIdx(end));
		end
		if nNew <= 1
			verdict = 'STATIC';
		else
			problems = {};
			if activeFps > 1.3*max(movie.fps,1); problems{end+1} = 'TOO FAST'; end %#ok<AGROW>
			if activeFps < 0.7*max(movie.fps,1); problems{end+1} = 'SLOW'; end %#ok<AGROW>
			if staticTail > 0.2; problems{end+1} = 'STATIC TAIL'; end %#ok<AGROW>
			if isnan(firstTI) || firstTI > 0.5/max(movie.fps,1); problems{end+1} = 'LATE START'; end %#ok<AGROW>
			if isempty(problems); verdict = 'OK'; else; verdict = strjoin(problems,'+'); end
		end
		res.trials(trial).trial = trial;
		res.trials(trial).nNewFrames = nNew;
		res.trials(trial).activeFps = activeFps;
		res.trials(trial).maxGap = maxGap;
		res.trials(trial).staticTail = staticTail;
		res.trials(trial).firstTimeIndex = firstTI;
		res.trials(trial).lastTimeIndex = lastTI;
		res.trials(trial).blankTicks = blankTicks(trial);
		res.trials(trial).firstDrawMs = logDrawMs(idx(1));
		res.trials(trial).maxDrawMs = max(logDrawMs(idx));
		res.trials(trial).verdict = verdict;
		fprintf('%-6i %-8.3f %-9i %-10i %-11.2f %-9.2f %-9.3f %-9.3f %-10.3f %s\n',...
			trial,t(end),nNew,res.movieFrames,activeFps,movie.fps,...
			firstTI,lastTI,staticTail,verdict);
	end
	fprintf('\nBlank frames per trial: %s (movie update dispatched on last empty frame)\n',...
		mat2str(blankTicks));
	fprintf('Draw time: first frame %s ms | max %s ms\n',...
		mat2str(round([res.trials.firstDrawMs],2)),mat2str(round([res.trials.maxDrawMs],2)));
	fprintf('Total new movie frames: %i over %.2f s of stimulus time\n',...
		sum(logNew),sum(logPhase)/res.fps);

	if opts.verbose
		fprintf('\n%-7s %-6s %-6s %-6s %-8s %-12s %-8s %s\n',...
			'frame','trial','stim','new','buf','movieClock','needPlay','movieUpd');
		for i = 1:k
			fprintf('%-7i %-6i %-6i %-6i %-8g %-12.4f %-8i %i\n',i,logTrial(i),...
				logPhase(i),logNew(i),logBuf(i),logClock(i),logNeed(i),logUpd(i));
		end
	end

	if opts.plot
		figure('Name','movieTrialHarness','Color','w','Position',[100 100 900 600]);
		subplot(2,1,1); hold on; grid on;
		plot(logVbl-logVbl(1),logClock,'k.-');
		yl = ylim;
		for trial = 1:opts.nTrials
			idx = find(logTrial==trial,1);
			plot([logVbl(idx)-logVbl(1) logVbl(idx)-logVbl(1)],yl,'r:');
		end
		xlabel('time (s)'); ylabel('movie clock (s)');
		title(sprintf('Movie clock vs time (red = trial boundary) | %i stimuli',nStim));
		subplot(2,1,2); hold on; grid on;
		plot(logVbl(logNew)-logVbl(1),logClock(logNew),'bo');
		yl = ylim;
		for trial = 1:opts.nTrials
			idx = find(logTrial==trial,1);
			plot([logVbl(idx)-logVbl(1) logVbl(idx)-logVbl(1)],yl,'r:');
		end
		xlabel('time (s)'); ylabel('time index of new frame (s)');
		title('New movie frames delivered');
	end
end

%=======================================================================
function v = bufVal(movie)
%> texture handle currently held as the draw buffer, NaN when empty
	if isempty(movie.buffertex) || ~isnumeric(movie.buffertex)
		v = NaN;
	else
		v = double(movie.buffertex);
	end
end

%=======================================================================
function t = movieClock(movie)
%> presentation timestamp of the last frame movieStimulus fetched: exact
%> frame identity from Screen('GetMovieImage'), not the playback clock
	if isempty(movie.frameTimeIndex) || ~isnumeric(movie.frameTimeIndex)
		t = NaN;
	else
		t = double(movie.frameTimeIndex);
	end
end

%=======================================================================
function cleanupAll(stims,sM)
%> reset stimuli while the screen is still open, then close it
	try reset(stims); end %#ok<TRYNC>
	try close(sM); end %#ok<TRYNC>
end