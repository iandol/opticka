% ========================================================================
%> @brief movieStimulus is the class for movie based stimulus objects
%>
%> Wraps the Psychtoolbox movie engine (Screen OpenMovie / PlayMovie /
%> GetMovieImage / SetMovieTimeIndex, i.e. GStreamer underneath) in the
%> baseStimulus API, with double buffering so that a movie can be drawn
%> alongside other stimuli without blocking the display loop.
%>
%> == Playback model =====================================================
%> A movie is only decoded while it is being shown:
%>   - setup() -> loadMovie() opens the file and arms needPlayMovie.
%>   - draw() starts playback (Screen PlayMovie rate 1) on the first frame
%>     of a presentation and fetches that frame with waitForImage=1, so the
%>     presentation starts on the frame at t=0.
%>   - update() (called by runMOC during the inter-trial blank, or by a
%>     state file at a trial transition) pauses the movie, rewinds it to
%>     t=0, releases the buffered textures and re-arms needPlayMovie for
%>     the next presentation.
%>
%> == Caveats ============================================================
%> [1] NEVER poll a paused movie across flips. While playback is paused,
%>     Screen('GetMovieImage') ignores the movie clock and hands out the
%>     preloaded frame queue one texture per call, i.e. one frame per
%>     display refresh. A 25 fps movie polled at 60 Hz therefore plays
%>     2.4x too fast, then sits static on its last frame once the queue is
%>     exhausted. This is why update() re-arms needPlayMovie and draw()
%>     always starts playback before polling. Do not "fix" a static movie
%>     by polling harder; start playback instead.
%> [2] blocking = 1 makes GetMovieImage wait for each frame. It is only
%>     useful for offline/benchmark work: while waiting no other stimulus
%>     is animated and the loop can stall for hundreds of ms at a loop
%>     point. Leave blocking = 0 for experiments.
%> [3] For compressed movies with B-frames (H.264 in .mp4/.mov) GStreamer
%>     needs 1-2 frames of reorder delay after a seek, so the first frame
%>     presented after a rewind (and at each loop point) is typically 2
%>     frames into the movie (~80 ms at 25 fps). This is a movie engine
%>     limitation, reproducible with Screen('SetMovieTimeIndex') and
%>     'fortimeindex' outside Opticka; PNG/MJPEG .avi files start exactly
%>     on frame 0.
%> [4] The first frame of a presentation is fetched with waitForImage=1 to
%>     guarantee it is on screen at the first flip. For very large frames
%>     (1080p+) that fetch can cost ~20 ms (texture upload) and may drop
%>     the first stimulus frame; set blockFirstFrame = false when starting
%>     two frames later matters more than an exact frame-0 onset.
%> [5] preloadSecs only sizes the decoder read-ahead buffer: it does not
%>     decouple presentation from the movie clock, and a large buffer makes
%>     the paused-queue behaviour of [1] worse.
%> [6] Frame pacing is driven by the movie clock, which PTB only advances
%>     while playback is active; do not pause and restart a movie within a
%>     single presentation.
%>
%> Use frameTimeIndex (exact presentation timestamp of the last fetched
%> frame) and framesShown (count of delivered frames) to verify playback.
%> tests/movieTrialHarness.m runs a complete MOC-style trial loop and
%> reports frames/pacing per trial, tests/MovieStimulusTest.m holds the
%> regression tests for [1].
%>
%> Copyright ©2014-2026 Ian Max Andolina — released: LGPL3, see LICENCE.md
% ========================================================================	
classdef movieStimulus < baseStimulus	
	properties %--------------------PUBLIC PROPERTIES----------%
		type = 'movie'
		%> the direction of the whole object - i.e. the motion direction 
		%> object can move in (different to the angle).
		direction double  = 0
		%> do we lock the texture angle to the direction? If so what is the offset
		%> (0 = parallel, 90 = orthogonal etc.)
		lockAngle double = []
		%> the name / path of a file or folder, if empty a default movie will be used
		filePath char = ''
		%> add a circular mask on the movie?
		circularMask logical = false
		%> sigma for circular mask smoothing in pixels
		sigma double            = 30
		%> selection if nVideos > 0
		selection double		= 0
		%> autoShuffle: time in secs to shuffle to a new video, 0 disables
		autoShuffle				= 0
		%> do we block when getting a frame? Default 0 (non-blocking): a new
		%> frame texture is drawn when PTB delivers it and the previous one is
		%> kept in buffertex otherwise, so other stimuli keep animating and
		%> presentation is paced by the movie clock. Set to 1 only for
		%> offline/benchmark work: GetMovieImage then waits for every frame,
		%> which stalls the whole display loop (hundreds of ms at a loop
		%> point) and drops frames of the other stimuli. See class help [2].
		blocking double = 0
		%> fetch the first frame of each presentation with waitForImage=1 so
		%> the movie starts on frame 0 at the first flip. Costs one short wait
		%> per presentation (tens of ms for 1080p+ frames); disable when a
		%> late start matters less than the onset frame budget. See [4].
		blockFirstFrame logical = true
		%> how to handle looping (1 = PTB default). Looping requires a seek
		%> back to the start, so with H.264 movies the loop point also skips
		%> the first 1-2 frames (see class help [3]).
		loopStrategy double		= 1
		%> pixel format for opening movie? 6 is more efficient if H264
		%> used. 1 = Luminance/Greyscale image, 2 = Luminance+Alpha, 
		%> 3 = RGB 8 bit per channel, 4 = RGBA8, 5 = YUV 4:2:2 packed pixel format 
		%> on some graphics hardware, 6 = YUV-I420 planar format, using GLSL shaders 
		%> for color space conversion on suitable graphics cards. 
		%> 7 or 8 = Y8-Y800 planar format, using GLSL shaders, 
		%> 9 = 16 bit Luminance, 10 = 16 bpc RGBA image
		pixelFormat double = []
		%> how many seconds to preload, -1 tries all, 1 secs is PTB default.
		%> This only sizes the decoder read-ahead buffer; frames are still
		%> released against the movie clock while playing. A large buffer
		%> makes the paused-movie behaviour in the class help [1] worse.
		preloadSecs double = 1
		%> additional special flags, numbers can be added together
		%> 1 = Use YUV video decoding instead of RGBA
		%> 2 = disable sound
		%> 4 = disable hardware
		%> 8 = skip all B-Frames during decoding to reduce processor load on very slow machines
		%> 16 = convert all video textures immediately into a format which makes them useable as offscreen windows
		%> 32,64,128 = different loop strategies
		%> 256 = prevent automatic deinterlacing of video
		%> 512 = marks the movie as encoded in Psychtoolbox's own proprietary 16 bpc high precision format
		%> 1024 = video frames are encoded as raw Bayer sensor data
		specialFlagsOpen double = 0
		%> special flags for 'GetMovieImage'
		%> 1 = use GL_TEXTURE_2D
		%> 2 = high precision
		%> 8 = no mipmap with GL_TEXTURE_2D
		%> 32 = prevent closing the texture by a call to Screen('Close')
		specialFlagsFrame double = []
		%> special flags for 'GetMovieImage'
		%> 1 = don't return any time info (maybe slightly faster?)
		%> 2 = don't return any textures, for bechmarking.
		%> Set to 0 to get frameTimeIndex and PTB's skipped-frame detector;
		%> with 1 frameTimeIndex is always 0 and frame drops are not reported.
		specialFlags2Frame double = 1
		%> live mask out a colour? e.g. [0 0 0]
		mask double				= []
		%> mask tolerance
		maskTolerance double	= [];
		%> if movie has transparency, optionally enforce opengl blending?
		enforceBlending logical = false
	end

	properties (Hidden = true)
		%> async setting for OpenMovie, see OpenMovie help. Flag 4 disables the
		%> automatic frame dropping used to keep audio/video sync, in which case
		%> you must pace presentation yourself against frameTimeIndex.
		async				= []
	end
	
	properties (SetAccess = protected, GetAccess = public)
		%> list of imagenames if selection > 0
		filePaths		= {}
		%> number of videos
		nVideos			= 0
		%> current randomly selected movie
		currentFile		= ''
		%> scale is dependent on stimulus size and movie width
		scale			= 1
		family			= 'movie'
		%> handle from OpenMovie
		movie
		%> details
		duration
		fps
		width
		height
		%> estimated frame count (duration * fps). PTB's exact count is only
		%> returned when OpenMovie is asked for it, which is slow as it counts
		%> every frame, so it is estimated here.
		count
		%> presentation timestamp (seconds) of the most recently fetched
		%> movie frame: the exact frame identity from Screen GetMovieImage.
		%> -1 when no new frame was delivered by that call; always 0 when
		%> specialFlags2Frame == 1 (no time info requested).
		frameTimeIndex
		%> number of movie frames actually delivered to the screen since
		%> setup/reset. Use it to verify each trial played its frames: expect
		%> ~duration*fps frames per presentation, not screen refresh rate.
		framesShown double = 0
	end
	
	properties (SetAccess = protected, GetAccess = public, Transient = true, Hidden = true)
		typeList		= {'movie'}
		filePathList	= 'filerequestor';
		%> do we need to 'PlayMovie'?
		needPlayMovie	= false
		%> texture buffer for non-blocking movie playback, this is the
		%> previous frame until a new frame is available
		buffertex		= []
		%> circular mask texture
		masktex			= []
		%> shader for masking
		colorMaskShader
		%> circular mask shader
		maskshader
		%> 
		shuffleTime		= inf
	end

	properties (SetAccess = protected, GetAccess = ?baseStimulus)
		%> properties to not show in the UI panel
		ignorePropertiesUI = {'alpha','type','frameTimeIndex','framesShown'}
	end
	
	properties (SetAccess = protected, GetAccess = protected)
		thisMovie			= ''
		msrcMode			= 'GL_SRC_ALPHA'
		mdstMode			= 'GL_ONE_MINUS_SRC_ALPHA'
		%> allowed properties passed to object upon construction
		allowedProperties = {'filePath', 'blocking', 'blockFirstFrame', 'pixelFormat', 'preloadSecs', ...
			'specialFlagsOpen', 'specialFlagsFrame', 'specialFlags2Frame', 'loopStrategy', ...
			'mask', 'maskTolerance', 'enforceBlending', 'direction','selection','circularMask', 'sigma'}
		%> properties to not create transient copies of during setup phase
		ignoreProperties = {'masktex','circularMask','buffertex', 'colorMaskShader', 'maskshader', 'screenVals', 'movie', 'duration', ...
			'fps', 'width', 'height', 'count', 'frameTimeIndex', 'framesShown', 'scale', 'filePath', 'pixelFormat', ...
			'preloadSecs', 'specialFlagsOpen', 'specialFlagsFrame', 'specialFlags2Frame', ...
			'loopStrategy','needPlayMovie'}
	end
	
	%=======================================================================
	methods %------------------PUBLIC METHODS
	%=======================================================================
	
		% ===================================================================
		%> @brief Class constructor
		%>
		%> This parses any input values and initialises the object.
		%>
		%> @param varargin are passed as a list of parametoer or a structure 
		%> of properties which is parsed.
		%>
		%> @return instance of opticka class.
		% ===================================================================
		function me = movieStimulus(varargin)
			args = optickaCore.addDefaults(varargin,...
				struct('name','movie','size',0));
			me=me@baseStimulus(args); %we call the superclass constructor first
			me.parseArgs(args, me.allowedProperties);
			
			me.isRect = true; %uses a rect for drawing
			me.szIsPx = false; % sizeOut will be in deg
			
			checkfilePath(me);
			
			me.ignoreProperties = [me.ignorePropertiesBase me.ignoreProperties];
			me.salutation('constructor','Movie Stimulus initialisation complete');
		end
		
		% ===================================================================
		%> @brief Setup this object in preperation for use
		%> When displaying a stimulus object, the main properties that are to be
		%> modified are copied into cache copies of the property, both to convert from 
		%> user-friendly visual description (c/d, Hz, degrees) to
		%> computer pixels metrics; and to be animated and modified as independant
		%> variables. So xPosition is copied to xPositionOut and converted from
		%> degrees to pixels. The animation and drawing functions use these modified
		%> properties, and when they are updated, for example to change to a new
		%> xPosition, internal methods ensure reconversion and update any dependent
		%> properties. This method initialises the object in preperation for display.
		%>
		%> @param sM screenManager object for reference
		% ===================================================================
		function setup(me, sM)
			
			reset(me);
			me.inSetup = true; me.isSetup = false;
			if isempty(me.isVisible); me.show; end
			
			me.sM = sM;
			if ~sM.isOpen; error('Screen needs to be Open!'); end
			
			checkfilePath(me);
			
			% On ARM set the default pixelFormat to 6 for shader based decode.
			% On a RaspberryPi-4 this makes a world of difference when playing
			% HD movies, between slow-motion 2 fps and proper 24 fps playback.
			if isempty(me.pixelFormat) && IsARM
				me.pixelFormat = 6;
			end
			
			me.ppd=sM.ppd;
			me.screenVals = sM.screenVals;
			me.texture = []; %we need to reset this
			
			fn = sort(fieldnames(me));
			for j=1:numel(fn)
				if ~matches(fn{j}, me.ignoreProperties)%create a temporary dynamic property
					p = addprop(me, [fn{j} 'Out']);
					if strcmp(fn{j},'xPosition');p.SetMethod = @set_xPositionOut;end
					if strcmp(fn{j},'yPosition');p.SetMethod = @set_yPositionOut;end
					me.([fn{j} 'Out']) = me.(fn{j}); %copy our property value to our tempory copy
				end
			end
			
			addRuntimeProperties(me);
			
			me.colorMaskShader = [];
			if ~isempty(me.mask)
				me.colorMaskShader = CreateSinglePassImageProcessingShader(me.sM.win, 'BackgroundMaskOut', me.mask, me.maskTolerance);
			end

			if me.autoShuffle > 0
				me.selection = randi(me.nVideos);
			end
			
			me.inSetup = false; me.isSetup = true;
			loadMovie(me);
			computePosition(me)
			setRect(me);
			if me.doAnimator
				me.animator.setup(me.sM);
				me.syncAnimator();
			end
			makeMaskShader(me);

			function set_xPositionOut(me, value)
				me.xPositionOut = value * me.ppd;
			end
			function set_yPositionOut(me,value)
				me.yPositionOut = value*me.ppd; 
			end
		end

		% ===================================================================
		%> @brief Update this stimulus object structure for screenManager
		%>
		% ===================================================================
		function update(me)
			me.rewindAnimator();
			%> Stop and rewind movie playback, then arm needPlayMovie so that
			%> draw() restarts playback (Screen PlayMovie) on the first frame
			%> of the next presentation. Pausing alone is not enough: a paused
			%> movie hands out its preloaded frame queue at display refresh
			%> rate (class help caveat [1]), so it would play too fast and
			%> then sit static on its last frame. Never poll a paused movie
			%> across flips; always start playback first.
			if ~isempty(me.movie)
				try Screen('PlayMovie', me.movie, 0); end
				try Screen('SetMovieTimeIndex', me.movie, 0); end %reset movie time
				me.needPlayMovie = true;
			end
			if ~isempty(me.texture) && me.texture > 0 && Screen(me.texture,'WindowKind') == -1
				try Screen('Close',me.texture); end %#ok<*TRYNC>
			end
			if ~isempty(me.buffertex) && me.buffertex > 0 && Screen(me.buffertex,'WindowKind') == -1
				try Screen('Close',me.buffertex); end 
			end
			me.texture = []; me.buffertex = [];
			me.frameTimeIndex = [];
			resetTicks(me);
			if ~matches(me.currentFile,me.filePaths{getP(me, 'selection')})
				me.currentFile = me.filePaths{getP(me, 'selection')};
				loadMovie(me);
			end
			if me.sizeOut > 0
				me.scale = me.sizeOut / (me.width / me.ppd);
			end
			computePosition(me);
			setRect(me);
		end
		
		% ===================================================================
		%> @brief Update only position info with pixels, faster and doesn't reset movie
		%>
		% ===================================================================
		function updatePositions(me,x,y)
			me.xFinal = x;
			me.yFinal = y;
			if length(me.mvRect) == 4
				me.mvRect=CenterRectOnPointd(me.mvRect, me.xFinal, me.yFinal);
			end
		end

		% ===================================================================
		%> @brief makeMaskShader
		%> Create and configure the shader for applying a circular mask.
		% ===================================================================
		function makeMaskShader(me)
			if me.circularMask
				if isempty(me.width) || isempty(me.height) || me.width == 0 || me.height == 0
					% Movie dimensions are not yet known, cannot create shader.
					% This can happen if makeMaskShader is called before a movie is loaded.
					% Consider logging a warning if verbose logging is enabled.
					if me.verbose; fprintf('~~~ movieStimulus:makeMaskShader: Movie dimensions not available, skipping shader creation.\n'); end
					me.maskshader = [];
					return;
				end
				
				% Ensure previous shader is cleared if it exists
				if ~isempty(me.maskshader) && me.maskshader > 0
					try
						glDeleteProgram(me.maskshader);
					catch ME
						% Suppress errors if shader handle is invalid, e.g., context lost
						if me.verbose; fprintf('~~~ movieStimulus:makeMaskShader: Error deleting old shader: %s\n', ME.message); end
					end
					me.maskshader = [];
				end

				try
					shaderPath = which('circularMask.frag');
					if isempty(shaderPath)
						error('movieStimulus:makeMaskShader: circularMask.frag not found on MATLAB path.');
					end
					% Assuming circularMask.frag is a fragment shader only and PTB's default vertex shader is okay.
					% If it requires a specific vertex shader, LoadGLSLProgramFromFiles would take two arguments.
					me.maskshader = LoadGLSLProgramFromFiles(shaderPath, 1); % The '1' flag indicates to only log errors
					
					if me.maskshader == 0 % Shader compilation/linking failed
						error('movieStimulus:makeMaskShader: Failed to load or compile circularMask.frag.');
					end

					glUseProgram(me.maskshader);
					glUniform1i(glGetUniformLocation(me.maskshader, 'Image'), 0); % Texture unit 0
					glUniform2f(glGetUniformLocation(me.maskshader, 'Center'), me.width/2, me.height/2);
					glUniform1f(glGetUniformLocation(me.maskshader, 'Radius'), floor(min([me.width me.height])/2));
					glUniform1f(glGetUniformLocation(me.maskshader, 'Sigma'), me.sigma);
					glUseProgram(0); % Unbind shader
					
					if me.verbose; fprintf('~~~ movieStimulus:makeMaskShader: Circular mask shader created and configured.\n'); end

				catch ME
					warning('movieStimulus:makeMaskShader: Failed to create circular mask shader: %s', ME.message);
					me.maskshader = [];
				end
			else
				% If circularMask is false, ensure any existing shader is cleared.
				if ~isempty(me.maskshader) && me.maskshader > 0
					try
						glDeleteProgram(me.maskshader);
					catch ME
						if me.verbose; fprintf('~~~ movieStimulus:makeMaskShader: Error deleting old shader (mask disabled): %s\n', ME.message); end
					end
				end
				me.maskshader = [];
			end
		end
		
		% ===================================================================
		%> @brief Draw this stimulus object
		%>
		% ===================================================================
		function draw(me)
			if me.isVisible && me.tick >= me.delayTicks && me.tick < me.offTicks
				firstFrame = false;
				if me.needPlayMovie && ~isempty(me.movie)
					Screen('PlayMovie', me.movie, 1, me.loopStrategy);
					me.shuffleTime = GetSecs;
					me.needPlayMovie = false;
					%> Fetch the first frame of this presentation with
					%> waitForImage=1 so the movie starts on frame 0 rather than
					%> waiting for the decoder during the trial. Costs a short
					%> wait (see class help [4]); H.264 still starts 1-2 frames
					%> late because of the decoder reorder delay ([3]).
					firstFrame = true;
				end

				if ~isempty(me.lockAngle); angle = me.directionOut+me.lockAngle; else; angle = me.angleOut; end

				if me.enforceBlending; Screen('BlendFunction', me.sM.win, me.msrcMode, me.mdstMode); end
				
				activeShader = me.colorMaskShader; % Default to colorMaskShader
				if me.circularMask && ~isempty(me.maskshader)
					activeShader = me.maskshader;
				end

				%> wait only for the first frame of a presentation or when
				%> blocking is requested, otherwise poll so the rest of the
				%> display loop keeps running (class help [1], [2])
				[me.texture, me.frameTimeIndex] = Screen('GetMovieImage', me.sM.win, me.movie, ...
					double(me.blocking || (firstFrame && me.blockFirstFrame)), [], ...
					me.specialFlagsFrame, me.specialFlags2Frame);
				if isequal(me.texture, -1) && me.loopStrategy > 0
					%> -1 means the movie is stopped at its end (no more
					%> frames will become ready). This happens if update()
					%> was not dispatched for this stimulus during the
					%> inter-trial blank, so rewind and restart playback
					%> here rather than sitting static on the last frame.
					Screen('SetMovieTimeIndex', me.movie, 0);
					Screen('PlayMovie', me.movie, 1, me.loopStrategy);
					[me.texture, me.frameTimeIndex] = Screen('GetMovieImage', me.sM.win, me.movie, ...
						1, [], me.specialFlagsFrame, me.specialFlags2Frame);
				end
				if ~isempty(me.texture) && me.texture > 0
					if ~isempty(me.buffertex) && me.buffertex > 0 ...
					&& Screen(me.buffertex,'WindowKind') == -1
						Screen('Close', me.buffertex);
					end
					Screen('DrawTexture', me.sM.win, me.texture, [], me.mvRect,...
						angle,[],[],[],activeShader);
					me.buffertex = me.texture; %copy new texture to buffer
					me.texture = [];
					me.framesShown = me.framesShown + 1;
				elseif ~isempty(me.buffertex) && me.buffertex > 0
					Screen('DrawTexture', me.sM.win, me.buffertex, [], me.mvRect,...
						angle,[],[],[],activeShader)
				end

				if me.enforceBlending; Screen('BlendFunction', me.sM.win, me.sM.srcMode, me.sM.dstMode); end

				me.drawTick = me.drawTick + 1;
			end
			if me.autoShuffle > 0 && GetSecs > (me.shuffleTime + me.autoShuffle)
				if me.verbose; fprintf('SHUFFLE MOVIE!\n'); end
				me.shuffleMovie();
				me.shuffleTime = GetSecs;
				me.tick = 0;
			end
			if me.isVisible; me.tick = me.tick + 1; end
		end
		
		% ===================================================================
		%> @brief Animate an structure for screenManager
		%>
		% ===================================================================
		function animate(me)
			if me.isVisible && me.tick >= me.delayTicks
				if me.mouseOverride
					getMousePosition(me);
					if me.mouseValid
						me.mvRect = CenterRectOnPoint(me.mvRect, me.mouseX, me.mouseY);
					end
					return
				end
				if me.doAnimator
					me.applyAnimator();
				elseif me.doMotion == 1
					me.mvRect=OffsetRect(me.mvRect,me.dX_,me.dY_);
				end
			end
		end
		
		% ===================================================================
		%> @brief Reset an structure for screenManager
		%>
		% ===================================================================
		function reset(me)
			resetTicks(me);
			me.scale = 1;
			me.mvRect = [];
			me.dstRect = [];
			me.removeTmpProperties;
			ndrop=-1;
			if ~isempty(me.texture) && me.texture>0 ...
					&& Screen(me.texture,'WindowKind')==-1
				try Screen('Close',me.texture); end
			end
			if ~isempty(me.buffertex) && me.buffertex>0 ...
					&& Screen(me.buffertex,'WindowKind')==-1
				try Screen('Close',me.buffertex); end
			end
			me.buffertex = []; me.texture = []; ndrop = 0;
			if ~isempty(me.movie)
				try ndrop = Screen('Playmovie', me.movie, 0); end %#ok<*TRYNC>
				if isempty(ndrop); ndrop = -1; end
				fprintf('---> Number of dropped movie frames: %i\n',ndrop)
				try Screen('CloseMovie', me.movie); end
			end
			me.shuffleTime = inf;
			me.needPlayMovie = false;

			% Clear the color mask shader (previously me.shader)
			if ~isempty(me.colorMaskShader) && me.colorMaskShader > 0
				try
					glDeleteProgram(me.colorMaskShader); 
				catch ME
					% Suppress errors, e.g., if GL context is already gone
					if me.verbose; fprintf('~~~ movieStimulus:reset: Error deleting colorMaskShader: %s\n', ME.message); end
				end
				me.colorMaskShader = []; % Ensure it's reset
			end

			% Clear the circular mask shader
			if ~isempty(me.maskshader) && me.maskshader > 0
				try
					glDeleteProgram(me.maskshader);
				catch ME
					% Suppress errors
					if me.verbose; fprintf('~~~ movieStimulus:reset: Error deleting maskshader: %s\n', ME.message); end
				end
				me.maskshader = []; % Ensure it's reset
			end
			
			me.movie = [];
			me.duration = [];
			me.fps = [];
			me.width = [];
			me.height = [];
			me.frameTimeIndex = [];
			me.framesShown = 0;
			me.inSetup = false; me.isSetup = false;
		end

		% ===================================================================
		%> @brief find a file or directory
		%>
		% ===================================================================
		function findFile(me, dir)
			if ~isprop(me, 'filePath'); return; end
			if ~exist('dir','var'); dir = true; end
			if dir
				p = uigetdir('Select Files Dir');
				f = '';
			else
				[f,p] = uigetfile({ '*.*',  'All Files (*.*)'},'Select File');
			end
			if ischar(f)
				me.filePath = [p f];
			end
			me.filePaths = {};
			me.currentFile = '';
			checkfilePath(me);
			fprintf('--->>> Found movie[s]:\n');
			for i = 1:length(me.filePaths)
				fprintf('\t %s\n',me.filePaths{i});
			end
		end

		% ===================================================================
		%> @brief switch to a new movie
		%>
		% ===================================================================
		function shuffleMovie(me)
			if me.nVideos < 2; return; end
			oldn = me.getP('selection');
			while true
				n = randi(me.nVideos);
				if n ~= oldn; break; end
			end
			me.setP('selection',n);
			update(me);
		end
		
	end %---END PUBLIC METHODS---%
	
	%=======================================================================
	methods ( Access = protected ) %-------PROTECTED METHODS-----%
	%=======================================================================
	
		% ===================================================================
		%> @brief loadMovie
		% ===================================================================
		function loadMovie(me)
			if ~me.isSetup; return; end
			if ~isempty(me.movie)
				try ndrop=Screen('Playmovie', me.movie, 0); end %#ok<*TRYNC>
				fprintf('---> Number of dropped movie frames: %i\n',ndrop)
				try Screen('CloseMovie', me.movie); end
				me.movie = []; me.width = []; me.height = [];
			end
			t=tic;
			% [ moviePtr [duration] [fps] [width] [height] [count] [aspectRatio] [hdrStaticMetaData]]=Screen('OpenMovie', 
			% windowPtr, moviefile [, async=0] [, preloadSecs=1] [, specialFlags1=0][, pixelFormat=4][, maxNumberThreads=-1][, movieOptions]);
			[me.movie, me.duration, me.fps, me.width, me.height] = Screen('OpenMovie', ...
				me.sM.win, me.currentFile, me.async, me.preloadSecs, me.specialFlagsOpen, me.pixelFormat);

			%> PTB only returns the exact frame count when asked for it, which
			%> is slow (it counts every frame), so estimate it for reporting
			me.count = round(me.duration * me.fps);

			fprintf('\n--->>> movieStimulus: %s\n	%.2f seconds duration, %i frames @ %f fps, w x h = %i x %i, in %ims\n', ...
				me.currentFile, me.duration, me.count, me.fps, me.width, me.height, round(toc(t)*1e3));
			fprintf('\tBlocking: %i | Loop: %i | Preloadsecs: %i | Pixelformat: %i | Flags: %i\n', me.blocking, ...
				me.loopStrategy, me.preloadSecs, me.pixelFormat, me.specialFlagsOpen);
			
			makeMaskShader(me); % Call the new method here

			if ~isempty(me.movie)
				me.needPlayMovie = true; 
			else
				me.needPlayMovie = false; % Corrected typo
			end
		end

		% ===================================================================
		%> @brief setRect
		%>  setRect makes the PsychRect based on the texture and screen values
		%>  This is overridden from parent class so we can scale texture
		%>  using the size value
		% ===================================================================
		function setRect(me)
			if ~isempty(me.movie)
				if me.sizeOut > 0
					me.scale = me.sizeOut / (me.width / me.ppd);
				end
				me.dstRect = ScaleRect([0 0 me.width me.height], me.scale, me.scale);
				if me.mouseOverride && me.mouseValid
					me.dstRect = CenterRectOnPointd(me.dstRect, me.mouseX, me.mouseY);
				else
					me.dstRect=CenterRectOnPointd(me.dstRect, me.xFinal, me.yFinal);
				end
				if me.verbose
					fprintf('---> stimulus TEXTURE dstRect = %5.5g %5.5g %5.5g %5.5g\n',me.dstRect(1), me.dstRect(2),me.dstRect(3),me.dstRect(4));
				end
				me.mvRect = me.dstRect;
				me.szPx = RectWidth(me.mvRect);
			end
		end
		
		% ===================================================================
		%> @brief 
		%>
		% ===================================================================
		function checkfilePath(me)
			me.filePaths = {};
			me.filePath = regexprep(me.filePath, '^~\/', [getenv('HOME') filesep]);
			%> fall back to our default movie when nothing usable was given:
			%> no path at all, or a path that is neither a file nor a folder
			%> (previously that left filePaths empty and setup() failed later
			%> with an obscure "Index exceeds array bounds")
			if isempty(me.filePath) || (me.selection <= 1 ...
					&& exist(me.filePath,'file') ~= 2 && exist(me.filePath,'dir') ~= 7)
				p = mfilename('fullpath');
				p = fileparts(p);
				me.filePath = [p filesep 'monkey-dance.avi'];
				me.filePaths{1} = me.filePath;
				me.selection = 1;
				fprintf('---> movieStimulus: Didn''t find specified file so replacing with default movie %s\n',me.filePath);
			elseif exist(me.filePath,'dir') == 7
				findFiles(me);
				if me.autoShuffle
					me.selection = randi(me.nVideos);
				end
			elseif me.selection > 1
				[p,f,e]=fileparts(me.filePath);
				for i = 1:me.selection
					me.filePaths{i} = [p filesep f num2str(i) e];
					if ~exist(me.filePaths{i},'file');warning('Movie %s not available!',me.filePaths{i});end
				end
			elseif exist(me.filePath,'file') == 2
				me.selection = 1;
				me.filePaths{1} = me.filePath;
			end
			me.currentFile = me.filePaths{me.selection};
			me.nVideos = length(me.filePaths);
		end

		% ===================================================================
		%> @brief findFiles
		%>  
		% ===================================================================
		function findFiles(me)	
			if exist(me.filePath,'dir') == 7
				d = dir(me.filePath);
				n = 0;
				for i = 1: length(d)
					if d(i).isdir; continue; end
					[~,f,e]=fileparts(d(i).name);
					if regexpi(e,'mp4|avi|mpeg')
						n = n + 1;
						me.filePaths{n} = [me.filePath filesep f e];
						me.filePaths{n} = regexprep(me.filePaths{n},'\/\/','/');
					end
				end
				me.nVideos = length(me.filePaths);
				if me.selection < 1 || me.selection > me.nVideos; me.selection = 1; end
			end
		end
		
	end %-------END PROTECTED METHODS-----%

end %-------END CLASSDEF-----%