% ========================================================================
%> @class LSLManager
%> @brief LabStreamingLayer (LSL) interface for Opticka
%>
%> @section intro Introduction
%> LSLManager wraps the liblsl-Matlab toolbox
%> (https://github.com/labstreaminglayer/liblsl-Matlab) so Opticka can
%> send and receive LabStreamingLayer streams for any hardware we support.
%> It is a general outlet/inlet manager and also implements the Opticka
%> digital I/O contract (open/close/sendStrobe/prepareStrobe/triggerStrobe)
%> so it can be selected as `strobe.device = 'lsl'`.
%>
%> The liblsl-Matlab dependency is checked in the constructor. If it is not
%> on the MATLAB path, `LSLManager` raises an error (or, with
%> `silentMode = true`, a warning) explaining how to install it. Clone
%> liblsl-Matlab as a sibling of the opticka repository (e.g.
%> `~/Code/liblsl-Matlab`), run its `build_mex`, and `addOptickaToPath`
%> will add both its root and `bin/` folder to the path.
%>
%> @section quickstart Quick start
%> @code
%> % Sending events (opticka strobes) on a 1-channel Marker stream
%> l = LSLManager('streamName','Opticka', 'streamType','Markers');
%> l.open();                        % creates the primary outlet
%> l.sendStrobe(42);                % push sample 42, timestamped with LSL clock
%> l.close();
%>
%> % Receiving from another program
%> l = LSLManager();
%> s = l.resolveStreams('type','EEG', 1, 5);   % find an EEG stream
%> l.createInlet('eeg', s(1));
%> l.startRecording('eeg');
%> ...                             % l.update('eeg') or use l.useTimer = true
%> d = l.consumeTimeRange('eeg');  % struct with data/timestamps
%> l.stopRecording('eeg', true);
%> @end
%>
%> @section titallsl TittaLSL evaluation and collision notes
%> Titta's optional `LSL_streamer` (TittaLSL, Niehorster & Nyström, 2025,
%> doi:10.3758/s13428-025-02714-2) is a C++ library with its own MEX
%> (`TittaLSLMex_v1/v2`) built specifically around Tobii eye trackers. Its
%> MATLAB surface is the package `TittaLSL` with `TittaLSL.Sender` and
%> `TittaLSL.Receiver`, and it bundles its own copy of liblsl and the
%> Tobii SDK under `+TittaLSL/+detail`.
%>
%> Key facts taken from the TittaLSL source (LSL_streamer/src/TittaLSL.cpp):
%>  - Stream names are `Tobii_<stream>` (`Tobii_gaze`,
%>    `Tobii_externalSignal`, `Tobii_timeSync`, `Tobii_positioning`).
%>  - Source IDs are `TittaLSL:Tobii_<stream>@<serialNumber>`.
%>  - Content types are `Gaze` (37 channels, cf_double64, 36 eye fields plus
%>    device_time_stamp in seconds), `TTL` (4 channels, cf_int64),
%>    `TimeSync` (3 channels, cf_int64) and `Positioning` (8 channels,
%>    cf_float32).
%>  - `Sender` pushes with the eye tracker's system timestamp and can
%>    start/stop/destroy each stream; `Receiver` validates the
%>    `TittaLSL:Tobii_` source-id prefix, records into an internal C++
%>    buffer, and offers consumeN/peekN by sample count or time range plus
%>    local-time correction.
%>
%> Collision assessment:
%>  - Names: this class is `LSLManager` and uses no `TittaLSL` package,
%>    class or MEX name. Default stream names are `Opticka...` and source
%>    IDs are `Opticka:<stream>@<uuid>`, never `Tobii_...` or
%>    `TittaLSL:...`, so a TittaLSL receiver rejects our streams by design
%>    (it requires the `TittaLSL:Tobii_` prefix) and we never confuse a
%>    TittaLSL stream for a generic one.
%>  - MEX/functions: liblsl-Matlab's `lsl_*` functions and `lsl_outlet`,
%>    `lsl_inlet`, `lsl_streaminfo` classes do not overlap with Titta's
%>    `Titta`, `TittaMex` or `TittaLSL.*` names.
%>  - Shared library: both toolboxes ship liblsl 1.16.x (`liblsl.so.2` /
%>    `lsl.dll`). If TittaLSL is loaded first, a plain `lsl_loadlib()` can
%>    dlopen a second copy of liblsl in the same MATLAB process (tested on
%>    Linux: two `liblsl.so` mappings). To avoid this, when TittaLSL is
%>    detected on the path and `shareWithTittaLSL` is true (default),
%>    LSLManager makes liblsl-Matlab load Titta's own bundled liblsl file
%>    through a temporary bin shim, so both toolboxes share one runtime
%>    regardless of load order. Set `shareWithTittaLSL = false` to force
%>    liblsl-Matlab's own `bin/` library. `checkCollisions()` reports the
%>    current state.
%>  - Note: in our test environment (Ubuntu 26.04, MATLAB R2026b) the
%>    shipped TittaLSL MEX segfaults MATLAB at exit even when used alone;
%>    this is unrelated to LSLManager and is avoided by never loading
%>    TittaLSL unless a TittaLSL object is actually used.
%>
%> Feature equivalence to TittaLSL (generalised to any hardware):
%>  - Multi-stream outlets with full XDF-style metadata: `createOutlet`
%>    (arbitrary name/type/channel count/rate/format/source id; nested
%>    struct descriptions are converted to the stream `<desc>` XML).
%>  - Per-stream lifecycle: `createOutlet`, `hasOutlet`, `startOutlet`,
%>    `stopOutlet`, `isStreaming`, `destroyOutlet`.
%>  - Timestamped `pushSample`/`pushChunk` with the LSL clock, plus
%>    `getLSLTime` for converting PTB `GetSecs` timestamps into LSL time.
%>  - Stream discovery: `findStreams`, `resolveStreams`,
%>    `resolvePredicate`; inlets: `createInlet`, `openStream`, `pullSample`,
%>    `pullChunk`, `timeCorrection`, `setPostprocessing`, `getInletInfo`.
%>  - Receiver-style buffered recording with `startRecording`,
%>    `stopRecording`, `isRecording`, `update`, `peekN`/`consumeN`,
%>    `peekTimeRange`/`consumeTimeRange`, `clearBuffer`/`clearTimeRange`
%>    and both remote (LSL) and local (time-corrected) timestamps.
%>  - A TittaLSL-compatible 37-channel `Gaze` description for other eye
%>    trackers: `createGazeOutlet` and `pushGaze`.
%>  - Opticka IO contract: `sendStrobe`, `prepareStrobe`, `triggerStrobe`,
%>    `resetStrobe`, `sendTTL`, `timedTTL`, `strobeServer`, and the common
%>    fixation/response TTL helpers.
%>
%> @section caveats Caveats
%> - Buffered recording supports numeric channel formats only; use
%>   `pullSample` for `cf_string` streams.
%> - liblsl-Matlab's `lsl_outlet.wait_for_consumers` MEX is broken in the
%>   current liblsl-Matlab release (it requires 2 inputs but reads a third);
%>   `waitForConsumers` implements a polling wait with `have_consumers`
%>   instead.
%> - Buffered `startRecording` is poll-based at `update()`/peek/consume
%>   calls by default so no MATLAB timer interrupts a timing-critical
%>   display loop. Set `useTimer = true` to poll automatically at
%>   `timerPeriod` seconds (handy for non-timing-critical remote logs).
%>
%> Copyright ©2014-2026 Ian Max Andolina — released: LGPL3, see LICENCE.md
% ========================================================================
classdef LSLManager < optickaCore

	%--------------------PUBLIC PROPERTIES----------%
	properties
		%> log actions to the command window
		verbose = true
		%> if true, a missing dependency only warns (manager stays inert)
		silentMode (1,1) logical = false
		%> name of the primary outlet stream (created by open())
		streamName char = 'Opticka'
		%> content type for the primary outlet, e.g. 'Markers', 'Gaze', 'EEG'
		streamType char = 'Markers'
		%> number of channels in the primary outlet
		channelCount (1,1) double {mustBeInteger, mustBePositive} = 1
		%> nominal sample rate in Hz (0 = irregular event stream)
		sampleRate (1,1) double {mustBeNonnegative} = 0
		%> channel data format for the primary outlet
		channelFormat char {mustBeMember(channelFormat, ...
			{'cf_float32','cf_double64','cf_int32','cf_int16','cf_int8', ...
			'cf_int64','cf_string'})} = 'cf_float32'
		%> source id of the primary outlet (empty = auto Opticka:<name>@<uuid>)
		sourceId char = ''
		%> desired outlet chunk size in samples (0 = one chunk per push)
		chunkSize (1,1) double {mustBeInteger, mustBeNonnegative} = 1
		%> outlet max buffered data in seconds
		maxBuffered (1,1) double {mustBePositive} = 360
		%> nested struct converted to the primary stream <desc> metadata
		metadata struct = struct()
		%> optional explicit liblsl bin folder (empty = auto-detect)
		binaryPath char = ''
		%> when TittaLSL is on path, load its bundled liblsl so both share
		%> one shared-library instance instead of loading two copies
		shareWithTittaLSL (1,1) logical = true
		%> automatically call open() in the constructor
		autoOpen (1,1) logical = false
		%> default inlet max buffered data in seconds
		inletMaxBuffered (1,1) double {mustBePositive} = 360
		%> default inlet chunk size in samples (0 = sender chunking)
		inletChunkSize (1,1) double {mustBeInteger, mustBeNonnegative} = 0
		%> default inlet recover flag (reconnect recoverable streams)
		inletRecover (1,1) logical = true
		%> poll inlets automatically with a MATLAB timer while recording
		useTimer (1,1) logical = false
		%> timer period (seconds) when useTimer is true
		timerPeriod (1,1) double {mustBePositive} = 0.05
		%> default timeout (seconds) for non-blocking pullSample
		defaultTimeout (1,1) double {mustBeNonnegative} = 0
	end

	%--------------------READ-ONLY STATE----------%
	properties (SetAccess = protected, GetAccess = public, Transient = true)
		%> true once the library is loaded and an outlet/inlet is active
		isOpen (1,1) logical = false
		%> handle returned by lsl_loadlib
		lib = []
		%> numeric liblsl library version, e.g. 116 = v1.16
		lslVersion (1,1) double = 0
		%> liblsl version string, e.g. '1.16'
		lslVersionString char = ''
		%> primary outlet streaminfo (lsl_streaminfo)
		streamInfo = []
		%> primary outlet (lsl_outlet)
		outlet = []
		%> table of all outlets (struct array)
		outlets = struct('name',{},'type',{},'channelCount',{}, ...
			'sampleRate',{},'channelFormat',{},'sourceId',{}, ...
			'info',{},'outlet',{},'streaming',{},'nPushed',{})
		%> table of all inlets (struct array)
		inlets = struct('name',{},'type',{},'channelCount',{}, ...
			'sampleRate',{},'channelFormat',{},'sourceId',{}, ...
			'info',{},'inlet',{},'maxBuffered',{},'chunkSize',{}, ...
			'recover',{},'opened',{},'timeOffset',{},'recording',{}, ...
			'bufData',{},'bufTimestamps',{},'bufLocalTimestamps',{}, ...
			'bufCount',{},'bufCapacity',{},'timer',{})
		%> name of the outlet created by createGazeOutlet
		gazeStream char = ''
		%> whether TittaLSL (Titta LSL extension) is on the MATLAB path
		tittaOnPath (1,1) logical = false
		%> folder holding TittaLSL's bundled liblsl ('' if none found)
		tittaBinary char = ''
		%> true when liblsl-Matlab was pointed at TittaLSL's bundled lib
		usingTittaBinary (1,1) logical = false
		%> binary folder actually passed to lsl_loadlib
		lslBinaryPath char = ''
		%> offset (s) to add to PTB GetSecs times to get the LSL clock
		clockOffset (1,1) double = 0
		%> last strobe value prepared by prepareStrobe
		sendValue = []
		%> previous strobe value
		lastValue = []
		%> last error caught by the timer callback (for debugging)
		lastError char = ''
	end

	%--------------------PRIVATE PROPERTIES----------%
	properties (SetAccess = private, GetAccess = private)
		%> properties allowed to be modified during construction
		allowedProperties = {'verbose','silentMode','streamName', ...
			'streamType','channelCount','sampleRate','channelFormat', ...
			'sourceId','chunkSize','maxBuffered','metadata','binaryPath', ...
			'shareWithTittaLSL','autoOpen','inletMaxBuffered', ...
			'inletChunkSize','inletRecover','useTimer','timerPeriod', ...
			'defaultTimeout','name','comment'}
	end

	%=======================================================================
	methods %------------------PUBLIC METHODS
	%=======================================================================

		% ===================================================================
		%> @brief Class constructor
		%>
		%> Checks that the liblsl-Matlab dependency is installed and loads
		%> the liblsl shared library. With `silentMode = true` a missing
		%> dependency only warns and leaves the manager inert.
		%>
		%> @param varargin name-value pairs (see allowedProperties)
		% ===================================================================
		function me = LSLManager(varargin)
			args = optickaCore.addDefaults(varargin, struct('name','LSL Manager'));
			me = me@optickaCore(args);
			me.parseArgs(args, me.allowedProperties);
			me.detectTittaLSL();
			me.checkDependency();
			if me.autoOpen && ~me.silentMode
				me.open();
			end
		end

		% ===================================================================
		%> @brief Verify liblsl-Matlab is installed and load the library
		%>
		%> Checks for the lsl_* functions and MEX files on the MATLAB path and
		%> loads the shared liblsl library via `lsl_loadlib`. Throws
		%> `LSLManager:missingDependency` (or warns in silentMode) if the
		%> toolbox is not installed or cannot be loaded.
		% ===================================================================
		function checkDependency(me)
			if ~isempty(me.lib); return; end

			required = {'lsl_loadlib','lsl_loadlib_','lsl_library_version', ...
				'lsl_create_streaminfo','lsl_create_outlet','lsl_create_inlet', ...
				'lsl_destroy_outlet','lsl_destroy_inlet','lsl_destroy_streaminfo', ...
				'lsl_push_sample','lsl_push_chunk','lsl_pull_sample_d', ...
				'lsl_pull_chunk_d','lsl_resolve_all_','lsl_resolve_byprop_', ...
				'lsl_resolve_bypred_','lsl_local_clock','lsl_get_name', ...
				'lsl_get_type'};
			missing = {};
			for i = 1:numel(required)
				if exist(required{i}, 'file') == 0
					missing{end+1} = required{i}; %#ok<AGROW>
				end
			end
			if ~isempty(missing)
				msg = sprintf(['LSLManager requires the liblsl-Matlab toolbox.\n' ...
					'Install it from https://github.com/labstreaminglayer/liblsl-Matlab:\n' ...
					'  1. git clone https://github.com/labstreaminglayer/liblsl-Matlab\n' ...
					'  2. cd liblsl-Matlab; build_mex   (in MATLAB)\n' ...
					'  3. add its root folder (and its bin/ folder) to the MATLAB path.\n' ...
					'     Cloning it as a sibling of opticka (~/Code/liblsl-Matlab) lets\n' ...
					'     addOptickaToPath add it automatically.\n' ...
					'Missing: %s'], strjoin(missing, ', '));
				if me.silentMode
					warning('LSLManager:missingDependency', '%s', msg);
					return
				end
				error('LSLManager:missingDependency', '%s', msg);
			end

			binPath = me.binaryPath;
			if isempty(binPath)
				binPath = me.prepareTittaSharedBin();
			else
				me.usingTittaBinary = false;
				me.lslBinaryPath = binPath;
			end

			try
				if isempty(binPath)
					me.lib = lsl_loadlib();
				else
					me.lib = lsl_loadlib(binPath);
				end
			catch ME
				msg = sprintf(['LSLManager: could not load the liblsl shared library.\n' ...
					'Check the liblsl bin folder contains liblsl.so / liblsl.dylib / lsl.dll\n' ...
					'and see https://github.com/labstreaminglayer/liblsl-Matlab#troubleshooting\n' ...
					'Original error: %s'], ME.message);
				me.lib = [];
				if me.silentMode
					warning('LSLManager:libraryLoadFailed', '%s', msg);
					return
				end
				error('LSLManager:libraryLoadFailed', '%s', msg);
			end

			me.lslVersion = double(lsl_library_version(me.lib));
			major = floor(me.lslVersion / 100);
			minor = mod(me.lslVersion, 100);
			me.lslVersionString = sprintf('%d.%d', major, minor);
			if isempty(me.lslBinaryPath)
				p = which('lsl_loadlib_');
				if ~isempty(p); me.lslBinaryPath = fileparts(p); end
			end
			if me.verbose
				fprintf('LSLManager: loaded liblsl v%s from %s\n', ...
					me.lslVersionString, me.lslBinaryPath);
			end
		end

		% ===================================================================
		%> @brief Report LSL/TittaLSL name and shared-library collision state
		%>
		%> @return info struct with fields: tittaOnPath, tittaBinary,
		%>   tittaLslVersion, lslVersion, lslVersionString, lslBinaryPath,
		%>   lslLoadlibPaths, lslShadowed, managerPaths, managerShadowed,
		%>   usingTittaBinary, noCollision
		% ===================================================================
		function info = checkCollisions(me)
			info = struct();
			info.tittaOnPath = me.tittaOnPath;
			info.tittaBinary = me.tittaBinary;
			info.usingTittaBinary = me.usingTittaBinary;
			info.lslVersion = me.lslVersion;
			info.lslVersionString = me.lslVersionString;
			info.lslBinaryPath = me.lslBinaryPath;

			w = which('lsl_loadlib','-all');
			if ischar(w); w = cellstr(w); end
			info.lslLoadlibPaths = w;
			info.lslShadowed = numel(w) > 1;

			w = which('LSLManager','-all');
			if ischar(w); w = cellstr(w); end
			info.managerPaths = w;
			info.managerShadowed = numel(w) > 1;

			info.tittaLslVersion = me.tittaBundledLslVersion();
			info.noCollision = ~info.lslShadowed && ~info.managerShadowed;
		end

		% ===================================================================
		%> @brief Open the manager: ensure library, create primary outlet
		%>
		%> Creates the primary outlet from streamName/streamType/channelCount/
		%> sampleRate/channelFormat/sourceId/metadata if no outlet with
		%> streamName exists, calibrates the PTB→LSL clock offset and sets
		%> isOpen. Additional outlets can be created with createOutlet.
		%>
		%> @return status true if open
		% ===================================================================
		function status = open(me, varargin)
			status = false;
			if me.silentMode && isempty(me.lib)
				warning('LSLManager:silent','LSLManager is in silent mode; not opening');
				return
			end
			if isempty(me.lib); me.checkDependency(); end
			if isempty(me.lib); return; end

			if me.findOutletIndex(me.streamName) == 0
				ok = me.createOutlet(me.streamName, me.streamType, ...
					me.channelCount, me.sampleRate, me.channelFormat, ...
					me.sourceId, me.metadata, true);
				if ~ok; return; end
			end
			me.calibrateClock();
			me.isOpen = true;
			status = true;
		end

		% ===================================================================
		%> @brief Calibrate the offset between PTB GetSecs and the LSL clock
		%>
		%> Measures the offset so `getLSLTime(GetSecs)` (and hence events
		%> stamped with a recorded PTB time) lands on the same clock as
		%> liblsl's timestamps. Does nothing when GetSecs is unavailable.
		% ===================================================================
		function calibrateClock(me)
			me.clockOffset = 0;
			if isempty(me.lib); return; end
			if exist('GetSecs','file') == 0; return; end
			try
				n = 10;
				d = zeros(1,n);
				for i = 1:n
					if mod(i,2) == 0
						tP = GetSecs(); tL = lsl_local_clock(me.lib);
					else
						tL = lsl_local_clock(me.lib); tP = GetSecs();
					end
					d(i) = double(tL) - double(tP);
				end
				me.clockOffset = median(d);
				if me.verbose
					fprintf('LSLManager: PTB→LSL clock offset %.6f s\n', me.clockOffset);
				end
			catch
				me.clockOffset = 0;
			end
		end

		% ===================================================================
		%> @brief Get a time on the LSL clock
		%>
		%> @param ptbTime optional PTB GetSecs timestamp to convert
		%> @return t current LSL clock (no input) or converted PTB time
		% ===================================================================
		function t = getLSLTime(me, ptbTime)
			if nargin < 2 || isempty(ptbTime)
				if isempty(me.lib)
					error('LSLManager:noLibrary','LSL library is not loaded');
				end
				t = double(lsl_local_clock(me.lib));
			else
				t = double(ptbTime) + me.clockOffset;
			end
		end

		% ===================================================================
		%> @brief Close all inlets/outlets and release the library handle
		% ===================================================================
		function close(me)
			for k = numel(me.inlets):-1:1
				me.stopInletTimer(k);
				try
					rec = me.inlets(k);
					delete(rec.inlet);
				catch
				end
			end
			me.inlets = struct('name',{},'type',{},'channelCount',{}, ...
				'sampleRate',{},'channelFormat',{},'sourceId',{}, ...
				'info',{},'inlet',{},'maxBuffered',{},'chunkSize',{}, ...
				'recover',{},'opened',{},'timeOffset',{},'recording',{}, ...
				'bufData',{},'bufTimestamps',{},'bufLocalTimestamps',{}, ...
				'bufCount',{},'bufCapacity',{},'timer',{});
			for k = 1:numel(me.outlets)
				try
					rec = me.outlets(k);
					delete(rec.outlet);
					delete(rec.info);
				catch
				end
			end
			me.outlets = struct('name',{},'type',{},'channelCount',{}, ...
				'sampleRate',{},'channelFormat',{},'sourceId',{}, ...
				'info',{},'outlet',{},'streaming',{},'nPushed',{});
			me.outlet = [];
			me.streamInfo = [];
			me.gazeStream = '';
			me.lib = [];
			me.isOpen = false;
		end

		% ===================================================================
		%> @brief Create an LSL outlet stream
		%>
		%> @param name stream name (default streamName)
		%> @param type content type (default streamType)
		%> @param channelCount channel count (default channelCount)
		%> @param sampleRate nominal rate in Hz, 0 = irregular (default sampleRate)
		%> @param channelFormat cf_float32|cf_double64|cf_int32|cf_int16|cf_int8|
		%>   cf_int64|cf_string (default channelFormat)
		%> @param sourceId unique source id (empty = Opticka:<name>@<uuid>)
		%> @param desc nested struct of metadata for the stream description
		%> @param doStartSending initially streaming (default true)
		%> @return success true if created
		% ===================================================================
		function success = createOutlet(me, name, type, channelCount, ...
				sampleRate, channelFormat, sourceId, desc, doStartSending)
			arguments (Input)
				me
				name char = ''
				type char = ''
				channelCount double = []
				sampleRate double = []
				channelFormat char = ''
				sourceId char = ''
				desc = []
				doStartSending (1,1) logical = true
			end
			success = false;
			if me.silentMode && isempty(me.lib); return; end
			if isempty(me.lib); me.checkDependency(); end
			if isempty(me.lib); return; end

			if isempty(name); name = me.streamName; end
			if isempty(type); type = me.streamType; end
			if isempty(channelCount); channelCount = me.channelCount; end
			if isempty(sampleRate); sampleRate = me.sampleRate; end
			if isempty(channelFormat); channelFormat = me.channelFormat; end
			if isempty(desc); desc = me.metadata; end
			if isempty(sourceId)
				sourceId = sprintf('Opticka:%s@%s', name, me.uuid);
			end
			validFormats = {'cf_float32','cf_double64','cf_int32','cf_int16', ...
				'cf_int8','cf_int64','cf_string'};
			if ~any(strcmp(channelFormat, validFormats))
				error('LSLManager:badChannelFormat', ...
					'Unknown channelFormat "%s"; use one of: %s', ...
					channelFormat, strjoin(validFormats, ', '));
			end
			if me.findOutletIndex(name) > 0
				warning('LSLManager:outletExists', ...
					'Outlet "%s" already exists; use destroyOutlet first', name);
				return
			end

			try
				info = lsl_streaminfo(me.lib, name, type, channelCount, ...
					sampleRate, channelFormat, sourceId);
				me.appendDescription(info.desc(), desc);
				outlet = lsl_outlet(info, me.chunkSize, me.maxBuffered);
			catch ME
				error('LSLManager:createOutletFailed', ...
					'Could not create outlet "%s": %s', name, ME.message);
			end

			rec = me.makeOutletRecord(name, type, channelCount, sampleRate, ...
				channelFormat, sourceId, info, outlet, logical(doStartSending), 0);
			me.outlets(end+1) = rec;
			if strcmp(name, me.streamName) || isempty(me.outlet)
				me.outlet = outlet;
				me.streamInfo = info;
			end
			me.isOpen = true;
			success = true;
			if me.verbose
				fprintf('LSLManager: outlet "%s" created (type=%s, channels=%d, rate=%g, format=%s)\n', ...
					name, type, channelCount, sampleRate, channelFormat);
			end
		end

		% ===================================================================
		%> @brief Destroy an outlet stream
		%> @param name outlet name (default primary outlet)
		%> @return success true if an outlet was destroyed
		% ===================================================================
		function success = destroyOutlet(me, name)
			arguments (Input)
				me
				name char = ''
			end
			success = false;
			k = me.resolveOutletIndex(name);
			if k == 0; return; end
			rec = me.outlets(k);
			try delete(rec.outlet); catch; end
			try delete(rec.info); catch; end
			if strcmp(rec.name, me.gazeStream); me.gazeStream = ''; end
			me.outlets(k) = [];
			if isempty(me.outlets)
				me.outlet = [];
				me.streamInfo = [];
				if isempty(me.inlets); me.isOpen = false; end
			else
				idx = me.findOutletIndex(me.streamName);
				if idx == 0; idx = 1; end
				me.outlet = me.outlets(idx).outlet;
				me.streamInfo = me.outlets(idx).info;
			end
			success = true;
		end

		% ===================================================================
		%> @brief Does an outlet with this name exist?
		%> @param name outlet name
		%> @return success true if found
		% ===================================================================
		function success = hasOutlet(me, name)
			arguments (Input)
				me
				name char
			end
			success = me.findOutletIndex(name) > 0;
		end

		% ===================================================================
		%> @brief TittaLSL Sender-compatible alias for hasOutlet
		% ===================================================================
		function success = hasStream(me, name)
			arguments (Input)
				me
				name char
			end
			success = me.findOutletIndex(name) > 0;
		end

		% ===================================================================
		%> @brief Resume sending samples on an outlet
		%> @param name outlet name (default primary outlet)
		%> @return success true if found
		% ===================================================================
		function success = startOutlet(me, name)
			arguments (Input)
				me
				name char = ''
			end
			k = me.resolveOutletIndex(name);
			success = k > 0;
			if ~success; return; end
			me.outlets(k).streaming = true;
		end

		% ===================================================================
		%> @brief Pause sending samples on an outlet (outlet stays discoverable)
		%> @param name outlet name (default primary outlet)
		%> @return success true if found
		% ===================================================================
		function success = stopOutlet(me, name)
			arguments (Input)
				me
				name char = ''
			end
			k = me.resolveOutletIndex(name);
			success = k > 0;
			if ~success; return; end
			me.outlets(k).streaming = false;
		end

		% ===================================================================
		%> @brief Is this outlet currently streaming?
		%> @param name outlet name (default primary outlet)
		%> @return streaming logical
		% ===================================================================
		function streaming = isStreaming(me, name)
			arguments (Input)
				me
				name char = ''
			end
			streaming = false;
			k = me.resolveOutletIndex(name);
			if k == 0; return; end
			streaming = logical(me.outlets(k).streaming);
		end

		% ===================================================================
		%> @brief Push one sample to an outlet
		%>
		%> Usage: pushSample(sample), pushSample(sample, timestamp),
		%> pushSample(sample, timestamp, pushthrough), or prefix any form
		%> with the outlet name: pushSample(name, sample, ...).
		%>
		%> @param varargin sample and optional timestamp/pushthrough
		%> @return success true if pushed
		% ===================================================================
		function success = pushSample(me, varargin)
			success = false;
			if me.silentMode || isempty(varargin); return; end
			if isempty(me.lib); me.checkDependency(); end
			if isempty(me.lib); return; end
			args = varargin;
			name = '';
			if numel(args) >= 2 && (ischar(args{1}) || isstring(args{1}))
				name = char(args{1});
				args = args(2:end);
			end
			k = me.resolveOutletIndex(name);
			if k == 0; return; end
			rec = me.outlets(k);
			sample = args{1};
			timestamp = [];
			if numel(args) >= 2 && ~isempty(args{2}); timestamp = double(args{2}); end
			pushthrough = true;
			if numel(args) >= 3 && ~isempty(args{3}); pushthrough = logical(args{3}); end
			if isempty(timestamp); timestamp = me.getLSLTime(); end
			if ~rec.streaming
				if me.verbose; fprintf('LSLManager: outlet "%s" is stopped; sample not sent\n', rec.name); end
				return
			end

			if strcmp(rec.channelFormat, 'cf_string')
				if ischar(sample) || isstring(sample); sample = cellstr(sample); end
				if ~iscell(sample)
					error('LSLManager:badSample', ...
						'String stream "%s" needs a cell array of char samples', rec.name);
				end
			else
				if ~isnumeric(sample)
					error('LSLManager:badSample', ...
						'Outlet "%s" needs a numeric sample', rec.name);
				end
				sample = double(sample);
				if numel(sample) ~= rec.channelCount
					error('LSLManager:channelMismatch', ...
						'Outlet "%s" expects %d samples per push, got %d', ...
						rec.name, rec.channelCount, numel(sample));
				end
			end
			if numel(sample) ~= rec.channelCount
				error('LSLManager:channelMismatch', ...
					'Outlet "%s" expects %d channels, got %d', ...
					rec.name, rec.channelCount, numel(sample));
			end

			try
				rec.outlet.push_sample(sample, timestamp, double(pushthrough));
			catch ME
				error('LSLManager:pushFailed', ...
					'Pushing to outlet "%s" failed: %s', rec.name, ME.message);
			end
			rec.nPushed = rec.nPushed + 1;
			me.outlets(k) = rec;
			success = true;
		end

		% ===================================================================
		%> @brief Push a chunk of samples to an outlet
		%>
		%> Usage: pushChunk(chunk, timestamps, pushthrough) or prefix with the
		%> outlet name. chunk is channels x samples (one column per sample).
		%> timestamps may be a scalar (applied for regular-rate streams) or a
		%> vector with one time per sample. Empty timestamps use the LSL clock.
		%>
		%> @param varargin chunk and optional timestamps/pushthrough
		%> @return success true if pushed
		% ===================================================================
		function success = pushChunk(me, varargin)
			success = false;
			if me.silentMode || isempty(varargin); return; end
			if isempty(me.lib); me.checkDependency(); end
			if isempty(me.lib); return; end
			args = varargin;
			name = '';
			if numel(args) >= 2 && (ischar(args{1}) || isstring(args{1}))
				name = char(args{1});
				args = args(2:end);
			end
			k = me.resolveOutletIndex(name);
			if k == 0; return; end
			rec = me.outlets(k);
			chunk = args{1};
			if ~isnumeric(chunk)
				error('LSLManager:badChunk', ...
					'pushChunk only supports numeric data (strings sample-by-sample)');
			end
			chunk = double(chunk);
			if rec.channelCount == 1 && isvector(chunk) && size(chunk,1) ~= 1
				chunk = chunk(:)';
			end
			if size(chunk,1) ~= rec.channelCount
				error('LSLManager:channelMismatch', ...
					'Outlet "%s" expects %d rows (channels), got %d', ...
					rec.name, rec.channelCount, size(chunk,1));
			end
			n = size(chunk,2);
			if n == 0; success = true; return; end
			timestamps = [];
			if numel(args) >= 2 && ~isempty(args{2}); timestamps = double(args{2}); end
			pushthrough = true;
			if numel(args) >= 3 && ~isempty(args{3}); pushthrough = logical(args{3}); end
			if isempty(timestamps)
				timestamps = me.getLSLTime();
			end
			if isscalar(timestamps)
				if rec.sampleRate > 0
					timestamps = timestamps - (n-1)/rec.sampleRate ...
						+ (0:(n-1))/rec.sampleRate;
				else
					timestamps = repmat(timestamps, 1, n);
				end
			end
			if numel(timestamps) ~= n
				error('LSLManager:badTimestamps', ...
					'Need one timestamp per sample (%d), got %d', n, numel(timestamps));
			end
			if ~rec.streaming; return; end
			try
				rec.outlet.push_chunk(chunk, timestamps, double(pushthrough));
			catch ME
				error('LSLManager:pushFailed', ...
					'Pushing chunk to outlet "%s" failed: %s', rec.name, ME.message);
			end
			rec.nPushed = rec.nPushed + n;
			me.outlets(k) = rec;
			success = true;
		end

		% ===================================================================
		%> @brief Are there any consumers connected to this outlet?
		%> @param name outlet name (default primary outlet)
		%> @return connected true if at least one consumer is registered
		% ===================================================================
		function connected = haveConsumers(me, name)
			arguments (Input)
				me
				name char = ''
			end
			connected = false;
			k = me.resolveOutletIndex(name);
			if k == 0; return; end
			connected = logical(me.outlets(k).outlet.have_consumers());
		end

		% ===================================================================
		%> @brief Wait (poll) until a consumer connects to this outlet
		%>
		%> liblsl-Matlab's own wait_for_consumers MEX is broken (reads a
		%> nonexistent third input), so this polls have_consumers.
		%>
		%> @param name outlet name (default primary outlet)
		%> @param timeout seconds to wait (default 5)
		%> @return success true if a consumer is connected
		% ===================================================================
		function success = waitForConsumers(me, name, timeout)
			arguments (Input)
				me
				name char = ''
				timeout (1,1) double {mustBeNonnegative} = 5
			end
			success = false;
			k = me.resolveOutletIndex(name);
			if k == 0; return; end
			rec = me.outlets(k);
			t0 = tic;
			while true
				success = logical(rec.outlet.have_consumers());
				if success; return; end
				if toc(t0) >= timeout; return; end
				pause(0.01);
			end
		end

		% ===================================================================
		%> @brief Get a summary of this outlet's stream info
		%> @param name outlet name (default primary outlet)
		%> @return info struct of stream info fields (incl. xml and handle)
		% ===================================================================
		function info = getOutletInfo(me, name)
			arguments (Input)
				me
				name char = ''
			end
			k = me.resolveOutletIndex(name);
			if k == 0
				info = me.emptyStreamInfoStruct();
				return
			end
			rec = me.outlets(k);
			s = me.summariseStreams({rec.outlet.info()}, true);
			info = s(1);
		end

		% ===================================================================
		%> @brief Resolve all LSL streams on the network
		%>
		%> @param timeout seconds to search (default 1)
		%> @param typeFilter optional content type filter, e.g. 'EEG' or 'Markers'
		%> @return streams struct array (name, type, channelCount, sampleRate,
		%>   channelFormat, sourceId, uid, sessionId, createdAt, xml, info)
		% ===================================================================
		function streams = findStreams(me, timeout, typeFilter)
			arguments (Input)
				me
				timeout (1,1) double {mustBeNonnegative} = 1
				typeFilter char = ''
			end
			streams = me.emptyStreamInfoStruct();
			if me.silentMode && isempty(me.lib); return; end
			if isempty(me.lib); me.checkDependency(); end
			if isempty(me.lib); return; end
			infos = lsl_resolve_all(me.lib, timeout);
			streams = me.summariseStreams(infos, false);
			if ~isempty(typeFilter) && ~isempty(streams)
				streams = streams(strcmpi({streams.type}, typeFilter));
			end
		end

		% ===================================================================
		%> @brief Resolve LSL streams matching a stream-info property
		%>
		%> @param prop property name: 'name', 'type', 'source_id', ...
		%> @param value expected property value
		%> @param minimum minimum number of results to wait for (default 1)
		%> @param timeout seconds to wait (default 5)
		%> @return streams struct array (as findStreams)
		% ===================================================================
		function streams = resolveStreams(me, prop, value, minimum, timeout)
			arguments (Input)
				me
				prop char
				value char
				minimum (1,1) double {mustBeNonnegative} = 1
				timeout (1,1) double {mustBeNonnegative} = 5
			end
			streams = me.emptyStreamInfoStruct();
			if me.silentMode && isempty(me.lib); return; end
			if isempty(me.lib); me.checkDependency(); end
			if isempty(me.lib); return; end
			infos = lsl_resolve_byprop(me.lib, prop, value, minimum, timeout);
			streams = me.summariseStreams(infos, false);
		end

		% ===================================================================
		%> @brief Resolve LSL streams matching an XPath predicate
		%>
		%> @param pred predicate string, e.g. 'type=''EEG'' and name=''BioSemi'''
		%> @param minimum minimum number of results (default 1)
		%> @param timeout seconds to wait (default 5)
		%> @return streams struct array (as findStreams)
		% ===================================================================
		function streams = resolvePredicate(me, pred, minimum, timeout)
			arguments (Input)
				me
				pred char
				minimum (1,1) double {mustBeNonnegative} = 1
				timeout (1,1) double {mustBeNonnegative} = 5
			end
			streams = me.emptyStreamInfoStruct();
			if me.silentMode && isempty(me.lib); return; end
			if isempty(me.lib); me.checkDependency(); end
			if isempty(me.lib); return; end
			infos = lsl_resolve_bypred(me.lib, pred, minimum, timeout);
			streams = me.summariseStreams(infos, false);
		end

		% ===================================================================
		%> @brief Create an inlet from a resolved stream info
		%>
		%> @param name local inlet name used by all inlet methods
		%> @param streamInfo lsl_streaminfo handle, or a struct returned by
		%>   findStreams/resolveStreams (its .info field is used)
		%> @param maxBuffered max buffered data in seconds (default inletMaxBuffered)
		%> @param chunkSize requested chunk size (default inletChunkSize)
		%> @param recover recover lost recoverable streams (default inletRecover)
		%> @return success true if created
		% ===================================================================
		function success = createInlet(me, name, streamInfo, maxBuffered, chunkSize, recover)
			arguments (Input)
				me
				name char
				streamInfo
				maxBuffered (1,1) double {mustBePositive} = me.inletMaxBuffered
				chunkSize (1,1) double {mustBeNonnegative, mustBeInteger} = me.inletChunkSize
				recover (1,1) logical = me.inletRecover
			end
			success = false;
			if me.silentMode && isempty(me.lib); return; end
			if isempty(me.lib); me.checkDependency(); end
			if isempty(me.lib); return; end
			if isstruct(streamInfo) && isfield(streamInfo,'info')
				streamInfo = streamInfo.info;
			end
			if ~isa(streamInfo, 'lsl_streaminfo')
				error('LSLManager:badStreamInfo', ...
					'streamInfo must be an lsl_streaminfo or a struct from findStreams');
			end
			if isempty(name)
				error('LSLManager:badName','Inlet name must not be empty');
			end
			if me.findInletIndex(name) > 0
				warning('LSLManager:inletExists', ...
					'Inlet "%s" already exists; use destroyInlet first', name);
				return
			end
			try
				inlet = lsl_inlet(streamInfo, maxBuffered, chunkSize, double(recover));
			catch ME
				error('LSLManager:createInletFailed', ...
					'Could not create inlet "%s": %s', name, ME.message);
			end
			rec = me.makeInletRecord(name, streamInfo, inlet, ...
				maxBuffered, chunkSize, recover);
			me.inlets(end+1) = rec;
			me.isOpen = true;
			success = true;
			if me.verbose
				fprintf('LSLManager: inlet "%s" created for stream "%s" (%s, %d ch)\n', ...
					name, rec.name, rec.type, rec.channelCount);
			end
		end

		% ===================================================================
		%> @brief Destroy an inlet and its buffer
		%> @param name inlet name (default first inlet)
		%> @return success true if destroyed
		% ===================================================================
		function success = destroyInlet(me, name)
			arguments (Input)
				me
				name char = ''
			end
			success = false;
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			me.stopInletTimer(k);
			rec = me.inlets(k);
			try delete(rec.inlet); catch; end
			me.inlets(k) = [];
			if isempty(me.inlets) && isempty(me.outlets); me.isOpen = false; end
			success = true;
		end

		% ===================================================================
		%> @brief Open the inlet data stream (subscribe from now on)
		%> @param name inlet name (default first inlet)
		%> @param timeout seconds to wait for the stream (default 2)
		%> @return success true if opened
		% ===================================================================
		function success = openStream(me, name, timeout)
			arguments (Input)
				me
				name char = ''
				timeout (1,1) double {mustBeNonnegative} = 2
			end
			success = false;
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			rec.inlet.open_stream(timeout);
			rec.opened = true;
			rec.timeOffset = me.queryTimeCorrection(rec, min([timeout, 2]));
			me.inlets(k) = rec;
			success = true;
		end

		% ===================================================================
		%> @brief Close the inlet data stream (buffered samples are dropped)
		%> @param name inlet name (default first inlet)
		% ===================================================================
		function closeStream(me, name)
			arguments (Input)
				me
				name char = ''
			end
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			try rec.inlet.close_stream(); catch; end
			rec.opened = false;
			me.inlets(k) = rec;
		end

		% ===================================================================
		%> @brief Pull one sample from an inlet (blocking up to timeout)
		%>
		%> @param name inlet name (default first inlet)
		%> @param timeout seconds to wait, 0 = non-blocking (default 0)
		%> @param binaryBlobs for cf_string streams return uint8 blobs
		%> @return sample row vector / cell array of char ([] on timeout)
		%> @return timestamp LSL timestamp of the sample ([] on timeout)
		%> @return localTimestamp timestamp + timeOffset ([] on timeout)
		% ===================================================================
		function [sample, timestamp, localTimestamp] = pullSample(me, name, timeout, binaryBlobs)
			arguments (Input)
				me
				name char = ''
				timeout (1,1) double {mustBeNonnegative} = me.defaultTimeout
				binaryBlobs (1,1) logical = false
			end
			sample = []; timestamp = []; localTimestamp = [];
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			[sample, timestamp] = rec.inlet.pull_sample(timeout, binaryBlobs);
			if ~isempty(sample)
				timestamp = double(timestamp);
				localTimestamp = timestamp + rec.timeOffset;
			else
				sample = [];
				timestamp = [];
			end
		end

		% ===================================================================
		%> @brief Pull all currently available samples from an inlet
		%>
		%> @param name inlet name (default first inlet)
		%> @return chunk channels x samples double matrix ([] if none)
		%> @return timestamps 1 x samples LSL timestamps
		%> @return localTimestamps 1 x samples corrected timestamps
		% ===================================================================
		function [chunk, timestamps, localTimestamps] = pullChunk(me, name)
			arguments (Input)
				me
				name char = ''
			end
			chunk = []; timestamps = []; localTimestamps = [];
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			try
				[chunk, timestamps] = rec.inlet.pull_chunk();
			catch ME
				error('LSLManager:pullFailed', ...
					'Pulling chunk from inlet "%s" failed: %s', rec.name, ME.message);
			end
			if ~isempty(chunk)
				timestamps = double(timestamps);
				localTimestamps = timestamps + rec.timeOffset;
			else
				chunk = []; timestamps = [];
			end
		end

		% ===================================================================
		%> @brief Query and cache the time correction offset for an inlet
		%> @param name inlet name (default first inlet)
		%> @param timeout seconds to wait for first estimate (default 2)
		%> @return offset seconds to add to remote timestamps (NaN→cached)
		% ===================================================================
		function offset = timeCorrection(me, name, timeout)
			arguments (Input)
				me
				name char = ''
				timeout (1,1) double {mustBeNonnegative} = 2
			end
			k = me.resolveInletIndex(name);
			if k == 0; offset = 0; return; end
			rec = me.inlets(k);
			offset = double(rec.inlet.time_correction(timeout));
			if isnan(offset)
				offset = rec.timeOffset;
			else
				rec.timeOffset = offset;
				me.inlets(k) = rec;
			end
		end

		% ===================================================================
		%> @brief Set timestamp post-processing flags for an inlet
		%> @param name inlet name (default first inlet)
		%> @param flags bitmask: 0 none, 1 clock sync, 2 dejitter,
		%>   4 monotonic, 8 threadsafe, 15 all (default 0)
		% ===================================================================
		function setPostprocessing(me, name, flags)
			arguments (Input)
				me
				name char = ''
				flags (1,1) double {mustBeInteger, mustBeNonnegative} = 0
			end
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			rec.inlet.set_postprocessing(flags);
		end

		% ===================================================================
		%> @brief Get the full stream info of an inlet (including desc)
		%> @param name inlet name (default first inlet)
		%> @param timeout seconds to wait (default 2)
		%> @return info struct (as findStreams, xml populated)
		% ===================================================================
		function info = getInletInfo(me, name, timeout)
			arguments (Input)
				me
				name char = ''
				timeout (1,1) double {mustBeNonnegative} = 2
			end
			k = me.resolveInletIndex(name);
			if k == 0
				info = me.emptyStreamInfoStruct();
				return
			end
			rec = me.inlets(k);
			full = rec.inlet.info(timeout);
			s = me.summariseStreams({full}, true);
			info = s(1);
		end

		% ===================================================================
		%> @brief Drain all available samples from LSL into the inlet buffer
		%>
		%> Call this periodically while recording when useTimer is false
		%> (peek*/consume*/bufferSize call it automatically when recording).
		%>
		%> @param name inlet name (default first inlet)
		%> @return n number of new samples appended to the buffer
		% ===================================================================
		function n = update(me, name)
			arguments (Input)
				me
				name char = ''
			end
			n = 0;
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			[rec, n] = me.drainInlet(rec);
			me.inlets(k) = rec;
		end

		% ===================================================================
		%> @brief Start buffered recording from an inlet
		%>
		%> Opens the stream if needed, measures time correction and sets
		%> recording. With useTimer = true a MATLAB timer polls update() every
		%> timerPeriod seconds; otherwise you call update() or any
		%> peek*/consume* method to drain samples into the buffer.
		%>
		%> @param name inlet name (default first inlet; non-char input is
		%>   treated as the Opticka IO-contract value argument and ignored)
		%> @return success true if recording
		% ===================================================================
		function success = startRecording(me, name)
			if nargin < 2 || ~(ischar(name) || isstring(name))
				name = '';
			end
			name = char(name);
			success = false;
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			if rec.recording; success = true; return; end
			if strcmp(rec.channelFormat, 'cf_string')
				error('LSLManager:stringBuffer', ...
					'Buffered recording is not supported for cf_string stream "%s"; use pullSample', ...
					rec.name);
			end
			if ~rec.opened
				rec.inlet.open_stream(2);
				rec.opened = true;
				rec.timeOffset = me.queryTimeCorrection(rec, 2);
			end
			rec.recording = true;
			if me.useTimer
				if ~isempty(rec.timer) && isa(rec.timer,'timer')
					try delete(rec.timer); catch; end
				end
				rec.timer = timer('ExecutionMode','fixedSpacing', ...
					'BusyMode','drop', 'Period', me.timerPeriod, ...
					'TimerFcn', @(~,~) me.timerTick(rec.name), ...
					'Name', ['LSLManager_' rec.name]);
				start(rec.timer);
			end
			me.inlets(k) = rec;
			success = true;
		end

		% ===================================================================
		%> @brief Stop buffered recording from an inlet
		%>
		%> Stops the timer, drains any remaining samples into the buffer,
		%> closes the inlet stream (queued LSL data is dropped) and sets
		%> recording false. Buffered data remain available until clearBuffer
		%> or doClearBuffer = true.
		%>
		%> @param name inlet name (default first inlet; non-char ignored)
		%> @param doClearBuffer clear the buffer after stopping (default false)
		%> @return success true if stopped
		% ===================================================================
		function success = stopRecording(me, name, doClearBuffer)
			if nargin < 2 || ~(ischar(name) || isstring(name))
				name = '';
			end
			name = char(name);
			if nargin < 3 || isempty(doClearBuffer); doClearBuffer = false; end
			doClearBuffer = logical(doClearBuffer);
			success = false;
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			me.stopInletTimer(k);
			rec = me.inlets(k);
			if rec.recording
				[rec, ~] = me.drainInlet(rec);
			end
			rec.recording = false;
			if rec.opened
				try rec.inlet.close_stream(); catch; end
				rec.opened = false;
			end
			if doClearBuffer
				rec.bufCount = 0;
			end
			me.inlets(k) = rec;
			success = true;
		end

		% ===================================================================
		%> @brief Is this inlet currently recording to its buffer?
		%> @param name inlet name (default first inlet)
		%> @return recording logical
		% ===================================================================
		function recording = isRecording(me, name)
			arguments (Input)
				me
				name char = ''
			end
			recording = false;
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			recording = logical(me.inlets(k).recording);
		end

		% ===================================================================
		%> @brief Number of samples currently in the inlet buffer
		%> @param name inlet name (default first inlet)
		%> @return n sample count
		% ===================================================================
		function n = bufferSize(me, name)
			arguments (Input)
				me
				name char = ''
			end
			n = 0;
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			if rec.recording
				[rec, ~] = me.drainInlet(rec);
				me.inlets(k) = rec;
			end
			n = rec.bufCount;
		end

		% ===================================================================
		%> @brief Peek N samples from the buffer without removing them
		%>
		%> Usage: peekN(name, N, side), peekN(name, N), peekN(N) ...
		%> N default 1, side 'last'|'end' or 'first'|'start' (default 'last').
		%>
		%> @param varargin optional name, N, side
		%> @return data struct with fields data (channels x samples),
		%>   timestamps, localTimestamps, nSamples
		% ===================================================================
		function data = peekN(me, varargin)
			[name, args] = me.parseInletCall(varargin);
			N = 1; side = 'last';
			if numel(args) >= 1 && ~isempty(args{1}); N = args{1}; end
			if numel(args) >= 2 && ~isempty(args{2}); side = char(args{2}); end
			data = me.peekConsumeN(name, N, side, false);
		end

		% ===================================================================
		%> @brief Consume N samples from the buffer (removes them)
		%>
		%> Defaults match TittaLSL: N = all samples, side = 'first'('start').
		%>
		%> @param varargin optional name, N, side
		%> @return data struct (as peekN)
		% ===================================================================
		function data = consumeN(me, varargin)
			[name, args] = me.parseInletCall(varargin);
			N = Inf; side = 'first';
			if numel(args) >= 1 && ~isempty(args{1}); N = args{1}; end
			if numel(args) >= 2 && ~isempty(args{2}); side = char(args{2}); end
			data = me.peekConsumeN(name, N, side, true);
		end

		% ===================================================================
		%> @brief Peek samples within a timestamp range (inclusive)
		%>
		%> Usage: peekTimeRange(name, startT, endT, timeIsLocalTime)
		%> Defaults: startT = 0, endT = Inf, timeIsLocalTime = true.
		%>
		%> @param varargin optional name, startT, endT, timeIsLocalTime
		%> @return data struct (as peekN)
		% ===================================================================
		function data = peekTimeRange(me, varargin)
			[name, args] = me.parseInletCall(varargin);
			[data, ~] = me.peekTimeRangeImpl(name, args, false);
		end

		% ===================================================================
		%> @brief Consume samples within a timestamp range (inclusive)
		% ===================================================================
		function data = consumeTimeRange(me, varargin)
			[name, args] = me.parseInletCall(varargin);
			[data, ~] = me.peekTimeRangeImpl(name, args, true);
		end

		% ===================================================================
		%> @brief Clear all samples from an inlet buffer
		%> @param name inlet name (default first inlet)
		% ===================================================================
		function clearBuffer(me, name)
			arguments (Input)
				me
				name char = ''
			end
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			rec.bufCount = 0;
			me.inlets(k) = rec;
		end

		% ===================================================================
		%> @brief Clear samples within a timestamp range from an inlet buffer
		%>
		%> Usage: clearTimeRange(name, startT, endT, timeIsLocalTime)
		%> Defaults: startT = 0, endT = Inf, timeIsLocalTime = true.
		% ===================================================================
		function clearTimeRange(me, varargin)
			[name, args] = me.parseInletCall(varargin);
			k = me.resolveInletIndex(name);
			if k == 0; return; end
			rec = me.inlets(k);
			if rec.recording
				[rec, ~] = me.drainInlet(rec);
			end
			startT = 0; endT = Inf; useLocal = true;
			if numel(args) >= 1 && ~isempty(args{1}); startT = double(args{1}); end
			if numel(args) >= 2 && ~isempty(args{2}); endT = double(args{2}); end
			if numel(args) >= 3 && ~isempty(args{3}); useLocal = logical(args{3}); end
			idx = me.bufferRangeIndices(rec, startT, endT, useLocal);
			rec = me.removeBufferIndices(rec, idx);
			me.inlets(k) = rec;
		end

		% ===================================================================
		%> @brief Create a TittaLSL-compatible 37-channel Gaze outlet
		%>
		%> The channel layout, labels, types and units mirror TittaLSL's
		%> Tobii gaze stream so any eye tracker we support can send an
		%> equivalent stream: left eye (18), right eye (18) and
		%> device_time_stamp in seconds (1), all cf_double64.
		%>
		%> @param name stream name (default [streamName '_gaze'])
		%> @param sampleRate eye tracker rate in Hz
		%> @param sourceId unique source id (empty = Opticka:<name>@<uuid>)
		%> @param acquisition struct added under <acquisition> in the desc
		%> @return success true if created
		% ===================================================================
		function success = createGazeOutlet(me, name, sampleRate, sourceId, acquisition)
			arguments (Input)
				me
				name char = ''
				sampleRate (1,1) double {mustBeNonnegative} = 0
				sourceId char = ''
				acquisition struct = struct()
			end
			if isempty(name); name = [me.streamName '_gaze']; end
			desc = struct();
			if ~isempty(fieldnames(acquisition))
				desc.acquisition = acquisition;
			end
			desc.channels = struct('channel', me.gazeChannelDescription());
			success = me.createOutlet(name, 'Gaze', 37, sampleRate, ...
				'cf_double64', sourceId, desc, true);
			if success
				me.gazeStream = name;
			end
		end

		% ===================================================================
		%> @brief Push a gaze sample to the gaze outlet from createGazeOutlet
		%>
		%> @param sample 37-element numeric vector in TittaLSL gaze order, or
		%>   a struct (see gazeToVector for the fields)
		%> @param timestamp optional LSL timestamp (default current LSL clock)
		%> @param name optional outlet name (default the gaze outlet)
		%> @return success true if pushed
		% ===================================================================
		function success = pushGaze(me, sample, timestamp, name)
			arguments (Input)
				me
				sample
				timestamp double = []
				name char = ''
			end
			if isempty(name); name = me.gazeStream; end
			if isempty(name)
				error('LSLManager:noGazeOutlet', ...
					'No gaze outlet; call createGazeOutlet first');
			end
			if isstruct(sample)
				vec = me.gazeToVector(sample);
			elseif isnumeric(sample)
				vec = double(sample(:));
			else
				error('LSLManager:badGaze', ...
					'sample must be a 37-element vector or a gaze struct');
			end
			if numel(vec) ~= 37
				error('LSLManager:badGaze', ...
					'Gaze sample needs 37 values, got %d', numel(vec));
			end
			success = me.pushSample(name, vec, timestamp);
		end

		% ===================================================================
		%> @brief Convert a gaze struct to the 37-channel TittaLSL layout
		%>
		%> Fields (all optional, missing fields default to 0/false):
		%>   leftGazePoint [x y] normalised display area
		%>   leftGazePointUser [x y z] mm, leftGazePointValid
		%>   leftPupilDiameter mm, leftPupilValid
		%>   leftGazeOrigin [x y z] mm, leftGazeOriginValid
		%>   leftEyeOpenness mm, leftEyeOpennessValid
		%>   right* (same fields), deviceTimeStamp (seconds)
		%>
		%> @param g gaze struct
		%> @return vec 1x37 double vector
		% ===================================================================
		function vec = gazeToVector(me, g)
			vec = zeros(1,37);
			eyes = {'left','right'};
			for e = 1:2
				p = eyes{e};
				base = (e-1)*18;
				gp = me.fieldOr(g, [p 'GazePoint'], [0 0]);
				gpu = me.fieldOr(g, [p 'GazePointUser'], [0 0 0]);
				gpValid = double(logical(me.fieldOr(g, [p 'GazePointValid'], false)));
				pupil = double(me.fieldOr(g, [p 'PupilDiameter'], 0));
				pupilValid = double(logical(me.fieldOr(g, [p 'PupilValid'], false)));
				go = me.fieldOr(g, [p 'GazeOrigin'], [0 0 0]);
				goValid = double(logical(me.fieldOr(g, [p 'GazeOriginValid'], false)));
				openness = double(me.fieldOr(g, [p 'EyeOpenness'], 0));
				openValid = double(logical(me.fieldOr(g, [p 'EyeOpennessValid'], false)));
				vec(base+(1:18)) = [ ...
					double(gp(1)), double(gp(2)), ...
					double(gpu(1)), double(gpu(2)), double(gpu(3)), ...
					gpValid, 1, ...
					pupil, pupilValid, 1, ...
					double(go(1)), double(go(2)), double(go(3)), ...
					goValid, 1, ...
					openness, openValid, 1];
			end
			vec(37) = double(me.fieldOr(g, 'deviceTimeStamp', 0));
		end

		% ===================================================================
		%> @brief Opticka IO contract: send a strobe value as an LSL event
		%> @param value strobe value (pushed to the primary outlet)
		% ===================================================================
		function sendStrobe(me, value)
			if nargin < 2 || isempty(value) || me.silentMode; return; end
			if me.findOutletIndex(me.streamName) == 0
				if me.verbose
					warning('LSLManager:noOutlet', ...
						'No primary outlet "%s"; call open() before sendStrobe', me.streamName);
				end
				return
			end
			me.lastValue = me.sendValue;
			me.sendValue = value;
			me.pushSample(me.streamName, value);
			if me.verbose
				fprintf('>>>LSL STROBE Value %g sent!\n', value);
			end
		end

		% ===================================================================
		%> @brief Opticka IO contract: prepare a strobe for triggerStrobe
		%> @param value strobe value
		% ===================================================================
		function prepareStrobe(me, value)
			if nargin < 2 || isempty(value); return; end
			me.lastValue = me.sendValue;
			me.sendValue = value;
		end

		% ===================================================================
		%> @brief Opticka IO contract: trigger a prepared strobe over LSL
		%> @param value optional new value, otherwise uses sendValue
		% ===================================================================
		function triggerStrobe(me, value)
			if nargin < 2 || isempty(value)
				value = me.sendValue;
			end
			if isempty(value) || me.silentMode; return; end
			if me.findOutletIndex(me.streamName) == 0; return; end
			me.pushSample(me.streamName, value);
			if me.verbose
				fprintf('>>>LSL STROBE Value %g triggered!\n', value);
			end
		end

		% ===================================================================
		%> @brief Opticka IO contract: reset the prepared strobe state
		% ===================================================================
		function resetStrobe(me)
			me.sendValue = 0;
			me.lastValue = [];
		end

		% ===================================================================
		%> @brief Opticka IO contract: send a TTL value (alias for sendStrobe)
		%> @param value TTL / event code
		% ===================================================================
		function sendTTL(me, value)
			if nargin < 2 || isempty(value); return; end
			me.sendStrobe(value);
		end

		% ===================================================================
		%> @brief Opticka IO contract: timed TTL
		%>
		%> LSL is an event stream: a TTL is represented by a timestamped sample
		%> rather than a pulse of a given width, so time is ignored.
		%>
		%> @param value TTL / event code
		%> @param time ignored (kept for interface compatibility)
		% ===================================================================
		function timedTTL(me, value, time) %#ok<INUSD>
			if nargin < 2 || isempty(value); return; end
			me.sendStrobe(value);
		end

		% ===================================================================
		%> @brief Opticka IO contract: strobe server alias
		%> @param value strobe value
		% ===================================================================
		function strobeServer(me, value)
			if nargin < 2 || isempty(value); return; end
			me.sendStrobe(value);
		end

		% ===================================================================
		%> @brief Opticka IO contract: mark fixation start (DTL code 3)
		% ===================================================================
		function startFixation(me)
			me.sendStrobe(3);
		end

		% ===================================================================
		%> @brief Opticka IO contract: mark a correct response (code 4)
		% ===================================================================
		function correct(me)
			me.sendStrobe(4);
		end

		% ===================================================================
		%> @brief Opticka IO contract: mark an incorrect response (code 6)
		% ===================================================================
		function incorrect(me)
			me.sendStrobe(6);
		end

		% ===================================================================
		%> @brief Opticka IO contract: mark a fixation break (code 5)
		% ===================================================================
		function breakFixation(me)
			me.sendStrobe(5);
		end

		% ===================================================================
		%> @brief Delete method: close all streams gracefully
		% ===================================================================
		function delete(me)
			try
				me.close();
			catch
			end
		end

	end

	%=======================================================================
	methods (Access = private) %------------------PRIVATE METHODS
	%=======================================================================

		% ===================================================================
		%> @brief Detect TittaLSL on the MATLAB path and its bundled liblsl
		% ===================================================================
		function detectTittaLSL(me)
			me.tittaOnPath = false;
			me.tittaBinary = '';
			tittaFile = which('TittaLSL.Sender');
			if isempty(tittaFile)
				tittaFile = which('TittaLSL.Receiver');
			end
			if isempty(tittaFile)
				return
			end
			me.tittaOnPath = true;
			detailDir = fullfile(fileparts(tittaFile), '+detail');
			if isfolder(detailDir)
				libName = me.platformLslLibraryName();
				if exist(fullfile(detailDir, libName), 'file') == 2
					me.tittaBinary = detailDir;
				end
			end
		end

		% ===================================================================
		%> @brief Platform file name of the liblsl shared library
		% ===================================================================
		function name = platformLslLibraryName(~)
			if ispc
				name = 'lsl.dll';
			elseif ismac
				name = 'liblsl.dylib';
			else
				name = 'liblsl.so';
			end
		end

		% ===================================================================
		%> @brief Parse TittaLSL's bundled liblsl version from file names
		%> @return v version [major minor patch] or [] when unknown
		% ===================================================================
		function v = tittaBundledLslVersion(me)
			v = [];
			if isempty(me.tittaBinary); return; end
			d = dir(fullfile(me.tittaBinary, 'liblsl.*'));
			best = [];
			for i = 1:numel(d)
				tok = regexp(d(i).name, 'liblsl\.(\d+)\.(\d+)\.(\d+)', 'tokens');
				if ~isempty(tok)
					cur = str2double(tok{1});
					if isempty(best) || cur(1) > best(1) || ...
							(cur(1) == best(1) && cur(2) > best(2))
						best = cur;
					end
				end
			end
			v = best;
		end

		% ===================================================================
		%> @brief Build a temporary bin folder pointing at TittaLSL's liblsl
		%>
		%> When TittaLSL is on the path and shareWithTittaLSL is true, copy
		%> TittaLSL's bundled liblsl into a temp bin dir with an include/
		%> folder so lsl_loadlib loads the exact same shared object. That way
		%> both toolboxes share one liblsl runtime (liblsl's SONAME is the
		%> same), avoiding two independent runtimes in the MATLAB process.
		%>
		%> @return binPath folder to pass to lsl_loadlib ('' if not sharing)
		% ===================================================================
		function binPath = prepareTittaSharedBin(me)
			binPath = '';
			me.usingTittaBinary = false;
			me.lslBinaryPath = '';
			if ~(me.shareWithTittaLSL && me.tittaOnPath && ~isempty(me.tittaBinary))
				return
			end
			libName = me.platformLslLibraryName();
			src = fullfile(me.tittaBinary, libName);
			if exist(src, 'file') ~= 2; return; end
			try
				shimDir = fullfile(tempdir, 'opticka_lslbin');
				if ~isfolder(shimDir); mkdir(shimDir); end
				incDir = fullfile(shimDir, 'include');
				if ~isfolder(incDir); mkdir(incDir); end
				dst = fullfile(shimDir, libName);
				if ispc
					%> on Windows the loader matches by module basename (lsl.dll),
					%> so a copy still shares the already-loaded module
					sd = dir(src); dd = dir(dst);
					if isempty(dd) || dd.datenum < sd.datenum || dd.bytes ~= sd.bytes
						copyfile(src, dst);
					end
				else
					%> symlink to the exact shared object so dlopen reuses the
					%> already-loaded TittaLSL copy (and vice versa), whichever
					%> order the two toolboxes load in
					if isfile(dst) || isfolder(dst); delete(dst); end
					[st, ~] = system(sprintf('ln -snf "%s" "%s"', src, dst));
					if st ~= 0 || exist(dst, 'file') ~= 2
						copyfile(src, dst);
					end
				end
			catch
				return
			end
			binPath = shimDir;
			me.usingTittaBinary = true;
			me.lslBinaryPath = binPath;
		end

		% ===================================================================
		%> @brief Append nested struct metadata to a stream description node
		%> @param node lsl_xml_ptr (usually info.desc())
		%> @param desc struct tree; struct arrays create repeated children
		% ===================================================================
		function appendDescription(me, node, desc)
			if isempty(desc) || ~isstruct(desc); return; end
			fn = fieldnames(desc);
			for i = 1:numel(fn)
				name = fn{i};
				val = desc.(name);
				if isstruct(val)
					for j = 1:numel(val)
						child = node.append_child(name);
						me.appendDescription(child, val(j));
					end
				else
					if iscell(val) && isscalar(val)
						val = val{1};
					end
					if isstring(val); val = char(val); end
					if isnumeric(val) || islogical(val)
						if isscalar(val)
							val = num2str(val);
						else
							val = mat2str(val);
						end
					end
					if ischar(val)
						node.append_child_value(name, val);
					end
				end
			end
		end

		% ===================================================================
		%> @brief Build the TittaLSL-compatible 37-channel gaze description
		%> @return ch 1x37 struct array with fields label, eye, type, unit
		% ===================================================================
		function ch = gazeChannelDescription(~)
			ch = struct('label',{},'eye',{},'type',{},'unit',{});
			eyes = {'left','right'};
			for e = 1:2
				s = eyes{e};
				suf = [s '_eye'];
				ch(end+1) = struct('label',['x.position_on_display_area.gaze_point.' suf], ...
					'eye',s,'type','ScreenX','unit','normalized'); %#ok<AGROW>
				ch(end+1) = struct('label',['y.position_on_display_area.gaze_point.' suf], ...
					'eye',s,'type','ScreenY','unit','normalized'); %#ok<AGROW>
				ch(end+1) = struct('label',['x.position_in_user_coordinates.gaze_point.' suf], ...
					'eye',s,'type','IntersectionX','unit','mm'); %#ok<AGROW>
				ch(end+1) = struct('label',['y.position_in_user_coordinates.gaze_point.' suf], ...
					'eye',s,'type','IntersectionY','unit','mm'); %#ok<AGROW>
				ch(end+1) = struct('label',['z.position_in_user_coordinates.gaze_point.' suf], ...
					'eye',s,'type','IntersectionZ','unit','mm'); %#ok<AGROW>
				ch(end+1) = struct('label',['valid.gaze_point.' suf], ...
					'eye',s,'type','ValidFlag','unit','bool'); %#ok<AGROW>
				ch(end+1) = struct('label',['available.gaze_point.' suf], ...
					'eye',s,'type','AvailableFlag','unit','bool'); %#ok<AGROW>
				ch(end+1) = struct('label',['diameter.pupil.' suf], ...
					'eye',s,'type','Diameter','unit','mm'); %#ok<AGROW>
				ch(end+1) = struct('label',['valid.pupil.' suf], ...
					'eye',s,'type','ValidFlag','unit','bool'); %#ok<AGROW>
				ch(end+1) = struct('label',['available.pupil.' suf], ...
					'eye',s,'type','AvailableFlag','unit','bool'); %#ok<AGROW>
				ch(end+1) = struct('label',['x.position_in_user_coordinates.gaze_origin.' suf], ...
					'eye',s,'type','PupilX','unit','mm'); %#ok<AGROW>
				ch(end+1) = struct('label',['y.position_in_user_coordinates.gaze_origin.' suf], ...
					'eye',s,'type','PupilY','unit','mm'); %#ok<AGROW>
				ch(end+1) = struct('label',['z.position_in_user_coordinates.gaze_origin.' suf], ...
					'eye',s,'type','PupilZ','unit','mm'); %#ok<AGROW>
				ch(end+1) = struct('label',['valid.gaze_origin.' suf], ...
					'eye',s,'type','ValidFlag','unit','bool'); %#ok<AGROW>
				ch(end+1) = struct('label',['available.gaze_origin.' suf], ...
					'eye',s,'type','AvailableFlag','unit','bool'); %#ok<AGROW>
				ch(end+1) = struct('label',['diameter.eye_openness.' suf], ...
					'eye',s,'type','EyeLidDistance','unit','mm'); %#ok<AGROW>
				ch(end+1) = struct('label',['valid.eye_openness.' suf], ...
					'eye',s,'type','ValidFlag','unit','bool'); %#ok<AGROW>
				ch(end+1) = struct('label',['available.eye_openness.' suf], ...
					'eye',s,'type','AvailableFlag','unit','bool'); %#ok<AGROW>
			end
			ch(end+1) = struct('label','device_time_stamp','eye','', ...
				'type','TimeStamp','unit','s');
		end

		% ===================================================================
		%> @brief Get a struct field or a default if missing/empty
		% ===================================================================
		function val = fieldOr(~, s, name, def)
			if isfield(s, name) && ~isempty(s.(name))
				val = s.(name);
			else
				val = def;
			end
		end

		% ===================================================================
		%> @brief Empty stream-info struct array
		% ===================================================================
		function s = emptyStreamInfoStruct(~)
			s = struct('name',{},'type',{},'channelCount',{}, ...
				'sampleRate',{},'channelFormat',{},'sourceId',{}, ...
				'uid',{},'sessionId',{},'createdAt',{},'xml',{},'info',{});
		end

		% ===================================================================
		%> @brief Convert lsl_streaminfo handles to a struct array
		%> @param infos cell array (or array) of lsl_streaminfo handles
		%> @param withXml also retrieve the XML description (default true)
		% ===================================================================
		function s = summariseStreams(me, infos, withXml)
			if nargin < 3; withXml = true; end
			s = me.emptyStreamInfoStruct();
			if isempty(infos); return; end
			if isa(infos, 'lsl_streaminfo')
				infos = num2cell(infos);
			end
			for i = 1:numel(infos)
				info = infos{i};
				s(i).name = char(info.name());
				s(i).type = char(info.type());
				s(i).channelCount = double(info.channel_count());
				s(i).sampleRate = double(info.nominal_srate());
				s(i).channelFormat = char(info.channel_format());
				s(i).sourceId = char(info.source_id());
				try s(i).uid = char(info.uid()); catch; s(i).uid = ''; end
				try s(i).sessionId = char(info.session_id()); catch; s(i).sessionId = ''; end
				try s(i).createdAt = double(info.created_at()); catch; s(i).createdAt = 0; end
				if withXml
					try s(i).xml = char(info.as_xml()); catch; s(i).xml = ''; end
				end
				s(i).info = info;
			end
		end

		% ===================================================================
		%> @brief Build an outlet record with the canonical field order
		% ===================================================================
		function rec = makeOutletRecord(~, name, type, channelCount, sampleRate, ...
				channelFormat, sourceId, info, outlet, streaming, nPushed)
			rec = struct('name',name,'type',type,'channelCount',channelCount, ...
				'sampleRate',sampleRate,'channelFormat',channelFormat, ...
				'sourceId',sourceId,'info',info,'outlet',outlet, ...
				'streaming',streaming,'nPushed',nPushed);
		end

		% ===================================================================
		%> @brief Build an inlet record with the canonical field order
		% ===================================================================
		function rec = makeInletRecord(~, name, streamInfo, inlet, ...
				maxBuffered, chunkSize, recover)
			ch = double(streamInfo.channel_count());
			rec = struct('name',name, ...
				'type',char(streamInfo.type()), ...
				'channelCount',ch, ...
				'sampleRate',double(streamInfo.nominal_srate()), ...
				'channelFormat',char(streamInfo.channel_format()), ...
				'sourceId',char(streamInfo.source_id()), ...
				'info',streamInfo,'inlet',inlet, ...
				'maxBuffered',maxBuffered,'chunkSize',chunkSize, ...
				'recover',logical(recover),'opened',false,'timeOffset',0, ...
				'recording',false, ...
				'bufData',zeros(ch,0),'bufTimestamps',zeros(1,0), ...
				'bufLocalTimestamps',zeros(1,0), ...
				'bufCount',0,'bufCapacity',0,'timer',[]);
		end

		% ===================================================================
		%> @brief Index of an outlet by name (0 if not found)
		% ===================================================================
		function k = findOutletIndex(me, name)
			k = 0;
			if isempty(me.outlets); return; end
			if isstring(name); name = char(name); end
			k = find(strcmp({me.outlets.name}, name), 1);
			if isempty(k); k = 0; end
		end

		% ===================================================================
		%> @brief Index of an inlet by name (0 if not found)
		% ===================================================================
		function k = findInletIndex(me, name)
			k = 0;
			if isempty(me.inlets); return; end
			if isstring(name); name = char(name); end
			k = find(strcmp({me.inlets.name}, name), 1);
			if isempty(k); k = 0; end
		end

		% ===================================================================
		%> @brief Resolve an outlet name ('' = primary) to an index or 0
		% ===================================================================
		function k = resolveOutletIndex(me, name)
			if isstring(name); name = char(name); end
			if isempty(name)
				k = me.findOutletIndex(me.streamName);
				if k == 0 && ~isempty(me.outlets); k = 1; end
			else
				k = me.findOutletIndex(name);
				if k == 0
					names = strjoin({me.outlets.name}, ', ');
					error('LSLManager:unknownOutlet', ...
						'Unknown outlet "%s"; available outlets: %s', name, names);
				end
			end
		end

		% ===================================================================
		%> @brief Resolve an inlet name ('' = first) to an index or error
		% ===================================================================
		function k = resolveInletIndex(me, name)
			if isstring(name); name = char(name); end
			if isempty(name)
				if isempty(me.inlets)
					error('LSLManager:noInlets','No inlet exists; call createInlet first');
				end
				k = 1;
				return
			end
			k = me.findInletIndex(name);
			if k == 0
				names = strjoin({me.inlets.name}, ', ');
				error('LSLManager:unknownInlet', ...
					'Unknown inlet "%s"; available inlets: %s', name, names);
			end
		end

		% ===================================================================
		%> @brief Separate optional inlet name from positional arguments
		% ===================================================================
		function [name, rest] = parseInletCall(~, args)
			name = '';
			rest = args;
			if ~isempty(args) && (ischar(args{1}) || isstring(args{1})) && ...
					~isempty(args{1})
				name = char(args{1});
				rest = args(2:end);
			end
		end

		% ===================================================================
		%> @brief Query time correction from an inlet record (safe)
		% ===================================================================
		function offset = queryTimeCorrection(~, rec, timeout)
			try
				offset = double(rec.inlet.time_correction(timeout));
			catch
				offset = rec.timeOffset;
			end
			if isnan(offset); offset = rec.timeOffset; end
		end

		% ===================================================================
		%> @brief Drain all available samples from LSL into an inlet record
		% ===================================================================
		function [rec, n] = drainInlet(me, rec)
			n = 0;
			if strcmp(rec.channelFormat, 'cf_string')
				return
			end
			try
				[chunk, ts] = rec.inlet.pull_chunk();
			catch ME
				me.lastError = ME.message;
				return
			end
			if isempty(chunk) || isempty(ts); return; end
			n = size(chunk,2);
			rec = me.appendBuffer(rec, chunk, double(ts(:)'));
		end

		% ===================================================================
		%> @brief Append a numeric sample chunk to the inlet buffer
		% ===================================================================
		function rec = appendBuffer(~, rec, chunk, ts)
			m = size(chunk,2);
			if size(chunk,1) ~= rec.channelCount
				error('LSLManager:channelMismatch', ...
					'Inlet "%s" gave %d channels, expected %d', ...
					rec.name, size(chunk,1), rec.channelCount);
			end
			if rec.bufCount + m > rec.bufCapacity
				newCap = max(1024, max(2*rec.bufCapacity, rec.bufCount + m));
				newData = zeros(rec.channelCount, newCap);
				newTs = zeros(1, newCap);
				newLts = zeros(1, newCap);
				if rec.bufCount > 0
					newData(:,1:rec.bufCount) = rec.bufData(:,1:rec.bufCount);
					newTs(1:rec.bufCount) = rec.bufTimestamps(1:rec.bufCount);
					newLts(1:rec.bufCount) = rec.bufLocalTimestamps(1:rec.bufCount);
				end
				rec.bufData = newData;
				rec.bufTimestamps = newTs;
				rec.bufLocalTimestamps = newLts;
				rec.bufCapacity = newCap;
			end
			idx = rec.bufCount + (1:m);
			rec.bufData(:, idx) = chunk;
			rec.bufTimestamps(idx) = ts;
			rec.bufLocalTimestamps(idx) = ts + rec.timeOffset;
			rec.bufCount = rec.bufCount + m;
		end

		% ===================================================================
		%> @brief Build a data struct for a set of buffer indices
		% ===================================================================
		function s = bufferStruct(~, rec, idx)
			if isempty(idx)
				s = struct('data', zeros(rec.channelCount,0), ...
					'timestamps', zeros(1,0), 'localTimestamps', zeros(1,0), ...
					'nSamples', 0);
				return
			end
			s = struct('data', rec.bufData(:,idx), ...
				'timestamps', rec.bufTimestamps(idx), ...
				'localTimestamps', rec.bufLocalTimestamps(idx), ...
				'nSamples', numel(idx));
		end

		% ===================================================================
		%> @brief Remove selected sample indices from an inlet buffer
		% ===================================================================
		function rec = removeBufferIndices(~, rec, idx)
			if isempty(idx) || rec.bufCount == 0; return; end
			n = rec.bufCount;
			if numel(idx) >= n
				rec.bufCount = 0;
				return
			end
			keep = true(1,n);
			keep(idx) = false;
			nk = sum(keep);
			rec.bufData(:,1:nk) = rec.bufData(:,keep);
			rec.bufTimestamps(1:nk) = rec.bufTimestamps(keep);
			rec.bufLocalTimestamps(1:nk) = rec.bufLocalTimestamps(keep);
			rec.bufCount = nk;
		end

		% ===================================================================
		%> @brief Indices of buffered samples within a timestamp range
		% ===================================================================
		function idx = bufferRangeIndices(~, rec, startT, endT, useLocal)
			idx = [];
			n = rec.bufCount;
			if n == 0; return; end
			if useLocal
				t = rec.bufLocalTimestamps(1:n);
			else
				t = rec.bufTimestamps(1:n);
			end
			idx = find(t >= startT & t <= endT);
		end

		% ===================================================================
		%> @brief Shared implementation of peekN / consumeN
		% ===================================================================
		function data = peekConsumeN(me, name, N, side, doConsume)
			k = me.resolveInletIndex(name);
			rec = me.inlets(k);
			if rec.recording
				[rec, ~] = me.drainInlet(rec);
				me.inlets(k) = rec;
			end
			n = rec.bufCount;
			if n == 0
				data = me.bufferStruct(rec, []);
				return
			end
			if isinf(N) || N >= n
				m = n;
			else
				m = max(0, floor(double(N)));
			end
			if m == 0
				data = me.bufferStruct(rec, []);
				return
			end
			switch lower(char(side))
				case {'first','start'}
					idx = 1:m;
				case {'last','end'}
					idx = (n-m+1):n;
				otherwise
					error('LSLManager:badSide', ...
						'Side must be ''first''/''start'' or ''last''/''end''');
			end
			data = me.bufferStruct(rec, idx);
			if doConsume
				rec = me.removeBufferIndices(rec, idx);
				me.inlets(k) = rec;
			end
		end

		% ===================================================================
		%> @brief Shared implementation of peekTimeRange / consumeTimeRange
		% ===================================================================
		function [data, rec] = peekTimeRangeImpl(me, name, args, doConsume)
			k = me.resolveInletIndex(name);
			rec = me.inlets(k);
			if rec.recording
				[rec, ~] = me.drainInlet(rec);
			end
			startT = 0; endT = Inf; useLocal = true;
			if numel(args) >= 1 && ~isempty(args{1}); startT = double(args{1}); end
			if numel(args) >= 2 && ~isempty(args{2}); endT = double(args{2}); end
			if numel(args) >= 3 && ~isempty(args{3}); useLocal = logical(args{3}); end
			idx = me.bufferRangeIndices(rec, startT, endT, useLocal);
			data = me.bufferStruct(rec, idx);
			if doConsume
				rec = me.removeBufferIndices(rec, idx);
			end
			me.inlets(k) = rec;
		end

		% ===================================================================
		%> @brief Stop and delete an inlet timer by index
		% ===================================================================
		function stopInletTimer(me, k)
			if k < 1 || k > numel(me.inlets); return; end
			rec = me.inlets(k);
			if ~isempty(rec.timer) && isa(rec.timer, 'timer')
				try stop(rec.timer); catch; end
				try delete(rec.timer); catch; end
			end
			if k <= numel(me.inlets)
				rec.timer = [];
				me.inlets(k) = rec;
			end
		end

		% ===================================================================
		%> @brief Timer callback: drain an inlet without throwing errors
		% ===================================================================
		function timerTick(me, name)
			try
				me.update(name);
			catch ME
				me.lastError = ME.message;
				if me.verbose
					fprintf('LSLManager timer error: %s\n', ME.message);
				end
			end
		end

	end

end
