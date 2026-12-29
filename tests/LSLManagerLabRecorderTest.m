% ========================================================================
%> @class LSLManagerLabRecorderTest
%> @brief End-to-end tests: LSLManager outlets recorded by a live LabRecorder
%>
%> These tests drive the official LabRecorder (1.19+) over its remote-control
%> (RCS) TCP protocol: select LSLManager streams, start/stop recording, and
%> then read the resulting XDF back with `readXdfMini` to verify that stream
%> metadata, samples and timestamps match what LSLManager pushed. This
%> validates the whole LSL path against a real LSL consumer rather than
%> only the liblsl-Matlab loopback.
%>
%> Two modes:
%>  - Default (spawn): launches `LabRecorderCLI --rcs --no-stdin` on a free
%>    port with `-o` pointing into a temp folder, then kills it in teardown.
%>  - Attach (opt-in): set `LABRECORDER_RCS_PORT` to the RCS port of an
%>    already-running LabRecorder (GUI or CLI) and the tests connect to it
%>    instead of launching a new process. If the port cannot be reached
%>    (e.g. the env var is still set after LabRecorder was closed) the
%>    tests warn and fall back to spawning LabRecorderCLI; if no CLI is
%>    available they are skipped. The test sends the RCS command
%>    `filename {root:...} {template:...}` to point its recording into a
%>    temp folder, and detects completion by polling RCS (`select none`
%>    then `start` -> `ERROR no streams selected`). The running instance
%>    is NOT terminated, but its stream selection and output path ARE
%>    changed — start it idle (not recording).
%>    MATLAB: setenv('LABRECORDER_RCS_PORT','22345');
%>    GUI: tick "Enable RCS" (or launch with a config containing
%>    `RCSEnabled=1`); default port 22345.
%>
%> After a successful recording the XDF is copied to
%> `~/OptickaFiles/SavedData/LSLManagerLabRecorderTest/` and its full path
%> is printed to the command window so it can be opened later.
%>
%> The recording test runs for ~5 s and covers four streams: a Markers
%> outlet with explicit markers plus strobed words sent through the
%> Opticka IO contract (`sendStrobe`, `prepareStrobe`/`triggerStrobe`,
%> `sendTTL`), a 3-channel 100 Hz EEG stream, a 37-channel Gaze stream, and
%> a `cf_string` Text stream with timestamped text messages.
%>
%> Requirements:
%>  - Spawn mode: `LabRecorderCLI` with `--rcs` (LabRecorder >= 1.19.0), on
%>    PATH, in `~/.local/bin`, or set via `LABRECORDER_CLI`.
%>  - Attach mode: a running LabRecorder with RCS enabled (no CLI needed).
%>  - The liblsl-Matlab toolbox (as for LSLManagerTest).
%>
%> The tests are tagged `labrecorder` so they are excluded from GitHub CI
%> (LabRecorder is not installed there) and self-skip via `assumeTrue`
%> when no LabRecorderCLI is available and attach is unavailable. Run
%> locally with:
%>   >> runOptickaTests('LSLManagerLabRecorderTest')
%>   >> setenv('LABRECORDER_RCS_PORT','22345');
%>      runOptickaTests('LSLManagerLabRecorderTest')
%>
%> Notes on the LabRecorder 1.19 RCS protocol (as implemented by RCS server
%> in libs/lslrecorder/src/remote_control.cpp):
%>  - TCP, newline-terminated commands, replies are the bare strings
%>    `OK`, `WARNING ...` or `ERROR ...` with no trailing newline.
%>  - Commands: `select all`, `select none`, `select <lsl predicate>`,
%>    `start`, `stop`, `update`, `filename {root:...} {template:...} ...`.
%>  - `stop` replies immediately; the file is finalized when the log shows
%>    `Finished <file>` (streams catch up to the stop time first).
%>  - Sample timestamps pushed after the stop-time instant are not
%>    recorded, so tests stamp samples in the past (relative to `stop`).
%>
%> Copyright (c) 2026 Ian Max Andolina — LGPL3, see LICENCE.md
% ========================================================================
classdef LSLManagerLabRecorderTest < matlab.unittest.TestCase

	properties
		%> LSLManager instances to close in teardown
		managers = {}
		%> temp folders to remove in teardown
		tmpDirs = {}
		%> running LabRecorderCLI processes: struct(pid,sock,logfile,xdf,port)
		recorders = {}
		%> path to LabRecorderCLI ('' when unavailable)
		labRecorder = ''
		%> Attach-mode RCS port (NaN = spawn a new LabRecorderCLI)
		attachPort = NaN
	end

	methods (TestClassSetup)
		function setup(testCase)
			addOptickaToPath;
			envPort = strtrim(getenv('LABRECORDER_RCS_PORT'));
			if ~isempty(envPort)
				attachPort = str2double(envPort);
				assumeTrue(testCase, ~isnan(attachPort) && ...
					attachPort >= 1 && attachPort <= 65535, ...
					'LABRECORDER_RCS_PORT must be a valid TCP port number');
				testCase.attachPort = attachPort;
			end
			lab = testCase.findLabRecorderCLI();
			if ~isempty(lab)
				[st, helpTxt] = system(sprintf('"%s" --help', lab));
				if st ~= 0 || ~contains(helpTxt, '--rcs')
					assumeTrue(testCase, ~isnan(testCase.attachPort), ...
						'LabRecorderCLI does not support --rcs (needs LabRecorder >= 1.19.0)');
					lab = '';
				end
			else
				assumeTrue(testCase, ~isnan(testCase.attachPort), ...
					'LabRecorderCLI not found; skipping LabRecorder integration tests');
			end
			testCase.labRecorder = lab;
		end
	end

	methods (TestMethodTeardown)
		function cleanup(testCase)
			for i = 1:numel(testCase.recorders)
				testCase.stopRecorder(testCase.recorders{i});
			end
			testCase.recorders = {};
			for i = numel(testCase.managers):-1:1
				try testCase.managers{i}.close(); catch; end %#ok<CTCH>
				try delete(testCase.managers{i}); catch; end %#ok<CTCH>
			end
			testCase.managers = {};
			for i = 1:numel(testCase.tmpDirs)
				try rmdir(testCase.tmpDirs{i}, 's'); catch; end %#ok<CTCH>
			end
			testCase.tmpDirs = {};
		end
	end

	methods (Test, TestTags = {'labrecorder'})

		% ---------------------------------------------------------------
		%> @brief Record ~5 s of Markers/strobes + EEG + Gaze + Text, verify XDF
		% ---------------------------------------------------------------
		function testRecordLSLManagerStreamsToXdfViaRCS(testCase)
			% --- outlets: Markers, 3-ch EEG, 37-ch Gaze, cf_string Text
			markerName = testCase.uniqueName('LRLabRecMarkers');
			eegName = testCase.uniqueName('LRLabRecEEG');
			textName = testCase.uniqueName('LRLabRecText');
			l = testCase.makeManager();
			l.streamName = markerName;
			l.streamType = 'Markers';
			l.channelCount = 1;
			l.sampleRate = 0;
			testCase.verifyTrue(l.open());
			eegDesc = struct('manufacturer','Opticka', 'model','LSLTestRig', ...
				'channels', struct('channel', struct( ...
				'label', {'C3','C4','Cz'}, ...
				'unit', {'microvolts','microvolts','microvolts'}, ...
				'type', {'EEG','EEG','EEG'})));
			testCase.verifyTrue(l.createOutlet(eegName, 'EEG', 3, 100, ...
				'cf_float32', '', eegDesc, true));
			testCase.verifyTrue(l.createGazeOutlet('', 120));
			gazeName = l.gazeStream;
			textDesc = struct('manufacturer','Opticka', ...
				'description','Text message test stream');
			testCase.verifyTrue(l.createOutlet(textName, 'Text', 1, 0, ...
				'cf_string', '', textDesc, true));

			% --- launch the real LabRecorder CLI in RCS mode (or attach)
			tmp = testCase.makeTempDir();
			xdf = fullfile(tmp, 'lslmanager_recording.xdf');
			logfile = fullfile(tmp, 'labrecorder.log');
			port = testCase.rcsPort();
			ctx = testCase.startLabRecorder(port, xdf, logfile);

			% --- select our streams (RCS) and start recording
			testCase.verifyEqual(testCase.rcsCmd(ctx, 'select none'), 'OK');
			testCase.verifyEqual(testCase.rcsCmd(ctx, 'update'), 'OK');
			testCase.verifyEqual(testCase.selectStream(ctx, markerName), 'OK');
			testCase.verifyEqual(testCase.selectStream(ctx, eegName), 'OK');
			testCase.verifyEqual(testCase.selectStream(ctx, gazeName), 'OK');
			testCase.verifyEqual(testCase.selectStream(ctx, textName), 'OK');
			testCase.verifyEqual(testCase.rcsCmd(ctx, 'start'), 'OK');

			% --- wait for LabRecorder's inlets to connect before pushing
			testCase.verifyTrue(l.waitForConsumers(markerName, 5));
			testCase.verifyTrue(l.waitForConsumers(eegName, 5));
			testCase.verifyTrue(l.waitForConsumers(gazeName, 5));
			testCase.verifyTrue(l.waitForConsumers(textName, 5));

			% --- ~5 s recording: queued EEG chunks, live strobed words and
			%     cf_string text messages, with initial marker/gaze samples
			recordDuration = 5.0;
			segDur = 0.5;
			nSeg = round(recordDuration / segDur);
			nPerChunk = round(100 * segDur); % 50 samples @ 100 Hz
			nEeg = nSeg * nPerChunk;
			eeg = [1:nEeg; 1001:1000+nEeg; -(1:nEeg)];
			tLoopStart = l.getLSLTime();
			ets = tLoopStart - 0.6 + (0:nEeg-1)/100; % all stamped in past
			t0 = tLoopStart - 1.0;
			mvals = [7 42 9 100];
			mts = t0 + [0 0.05 0.10 0.15];
			for i = 1:numel(mvals)
				testCase.verifyTrue(l.pushSample(markerName, mvals(i), mts(i)));
			end
			g = struct('leftGazePoint',[0.25 0.75], ...
				'leftGazePointUser',[1 2 3], 'leftGazePointValid',true, ...
				'leftPupilDiameter',3.5, 'leftPupilValid',true, ...
				'leftGazeOrigin',[4 5 6], 'leftGazeOriginValid',true, ...
				'leftEyeOpenness',7.5, 'leftEyeOpennessValid',true, ...
				'rightGazePoint',[0.5 0.25], 'rightGazePointValid',false, ...
				'rightPupilDiameter',4.5, 'rightPupilValid',false, ...
				'rightEyeOpenness',6.5, 'rightEyeOpennessValid',false, ...
				'deviceTimeStamp',12.5);
			gts = t0 + [0.25 0.26];
			testCase.verifyTrue(l.pushGaze(g, gts(1)));
			testCase.verifyTrue(l.pushGaze((1:37)/10, gts(2)));

			% strobed words via the Opticka IO contract paths
			strobeWords = [17 63 255 4095]; % 8/10/12-bit style event words
			strobeSeg = [0 3 6 9];          % spread across the ~5 s
			strobeWin = zeros(numel(strobeWords), 2);
			% cf_string text messages, one every second
			msgs = {'block_start','stim_onset','response_42', ...
				'feedback_win','block_end'};
			msgSeg = [0 2 4 6 8];
			msgTs = zeros(1, numel(msgs));

			tLoop = tic;
			for j = 0:nSeg-1
				tSeg = tic;
				i1 = j*nPerChunk + 1;
				i2 = (j+1)*nPerChunk;
				testCase.verifyTrue(l.pushChunk(eegName, ...
					eeg(:, i1:i2), ets(i1:i2)));
				km = find(msgSeg == j, 1);
				if ~isempty(km)
					msgTs(km) = l.getLSLTime() - 0.02;
					testCase.verifyTrue(l.pushSample(textName, ...
						msgs{km}, msgTs(km)));
				end
				ks = find(strobeSeg == j, 1);
				if ~isempty(ks)
					strobeWin(ks, 1) = l.getLSLTime();
					if ks == 2
						l.prepareStrobe(strobeWords(ks));
						l.triggerStrobe();
					elseif ks == 3
						l.sendTTL(strobeWords(ks));
					else
						l.sendStrobe(strobeWords(ks));
					end
					strobeWin(ks, 2) = l.getLSLTime();
				end
				pause(max(0.05, segDur - toc(tSeg)));
			end
			elapsed = toc(tLoop);
			testCase.verifyGreaterThanOrEqual(elapsed, recordDuration - 0.5, ...
				sprintf('recording loop only lasted %.2f s', elapsed));
			pause(0.2);

			% --- stop and wait for LabRecorder to finalize the XDF
			testCase.verifyEqual(testCase.rcsCmd(ctx, 'stop'), 'OK');
			[finished, detail] = testCase.waitForFinished(ctx);
			if ~finished
				if ctx.attached
					msg = sprintf('LabRecorder (RCS port %d) did not finish: %s', ...
						ctx.port, detail);
				else
					msg = sprintf('LabRecorder did not finish recording. Log:\n%s', ...
						detail);
				end
				testCase.verifyTrue(false, msg);
				testCase.stopRecorder(ctx);
				return
			end
			testCase.stopRecorder(ctx);
			testCase.verifyTrue(isfile(xdf));

			% --- read the XDF back and verify metadata, samples, timestamps
			streams = readXdfMini(xdf);
			testCase.verifyEqual(numel(streams), 4);
			names = {streams.name};
			testCase.verifyTrue(all(ismember( ...
				{markerName, eegName, gazeName, textName}, names)));

			im = find(strcmp(names, markerName), 1);
			testCase.verifyEqual(streams(im).type, 'Markers');
			testCase.verifyEqual(streams(im).channelCount, 1);
			testCase.verifyEqual(streams(im).channelFormat, 'float32');
			testCase.verifyEqual(streams(im).sampleRate, 0);
			testCase.verifyEqual(streams(im).sourceId, l.outlets(1).sourceId);
			mvalsAll = streams(im).timeSeries(:)';
			mtsAll = streams(im).timestamps;
			testCase.verifyNumElements(mvalsAll, numel(mvals) + numel(strobeWords));
			testCase.verifyEqual(mvalsAll(1:numel(mvals)), mvals, 'AbsTol', 1e-6);
			testCase.verifyEqual(mtsAll(1:numel(mts)), mts, 'AbsTol', 1e-6);
			for k = 1:numel(strobeWords)
				idx = find(abs(mvalsAll - strobeWords(k)) < 1e-6);
				testCase.verifyNumElements(idx, 1, ...
					sprintf('strobe word %d not recorded exactly once', ...
					strobeWords(k)));
				if isscalar(idx)
					t = mtsAll(idx);
					testCase.verifyTrue(t >= strobeWin(k,1) - 1e-6 && ...
						t <= strobeWin(k,2) + 1e-6, ...
						sprintf('strobe word %d ts %.6f outside [%.6f %.6f]', ...
						strobeWords(k), t, strobeWin(k,1), strobeWin(k,2)));
				end
			end
			strobeTs = mtsAll(ismember(mvalsAll, strobeWords));
			testCase.verifyGreaterThan(max(strobeTs) - min(strobeTs), 4.0, ...
				'strobed words should span most of the ~5 s recording');

			ie = find(strcmp(names, eegName), 1);
			testCase.verifyEqual(streams(ie).type, 'EEG');
			testCase.verifyEqual(streams(ie).channelCount, 3);
			testCase.verifyEqual(streams(ie).channelFormat, 'float32');
			testCase.verifyEqual(streams(ie).sampleRate, 100);
			testCase.verifyEqual(size(streams(ie).timeSeries), [3 nEeg]);
			testCase.verifyEqual(streams(ie).timeSeries, eeg, 'AbsTol', 1e-5);
			testCase.verifyEqual(streams(ie).timestamps, ets, 'AbsTol', 1e-6);
			testCase.verifyTrue(contains(streams(ie).xml, '<label>C3</label>'));
			testCase.verifyTrue(contains(streams(ie).xml, 'LSLTestRig'));

			ig = find(strcmp(names, gazeName), 1);
			testCase.verifyEqual(streams(ig).type, 'Gaze');
			testCase.verifyEqual(streams(ig).channelCount, 37);
			testCase.verifyEqual(streams(ig).channelFormat, 'double64');
			testCase.verifyEqual(streams(ig).sampleRate, 120);
			testCase.verifyEqual(size(streams(ig).timeSeries), [37 2]);
			gv = streams(ig).timeSeries(:,1)';
			testCase.verifyEqual(gv(1:2), [0.25 0.75], 'AbsTol', 1e-9);
			testCase.verifyEqual(gv(3:5), [1 2 3], 'AbsTol', 1e-9);
			testCase.verifyEqual(gv(6), 1);
			testCase.verifyEqual(gv(8), 3.5);
			testCase.verifyEqual(gv(16), 7.5);
			testCase.verifyEqual(gv(19:20), [0.5 0.25], 'AbsTol', 1e-9);
			testCase.verifyEqual(gv(24), 0);
			testCase.verifyEqual(gv(26), 4.5);
			testCase.verifyEqual(gv(34), 6.5);
			testCase.verifyEqual(gv(37), 12.5, 'AbsTol', 1e-9);
			testCase.verifyEqual(streams(ig).timeSeries(:,2)', (1:37)/10, 'AbsTol', 1e-9);
			testCase.verifyEqual(streams(ig).timestamps, gts, 'AbsTol', 1e-6);
			testCase.verifyTrue(contains(streams(ig).xml, 'gaze_point.left_eye'));
			testCase.verifyTrue(contains(streams(ig).xml, 'device_time_stamp'));

			it = find(strcmp(names, textName), 1);
			testCase.verifyEqual(streams(it).type, 'Text');
			testCase.verifyEqual(streams(it).channelCount, 1);
			testCase.verifyEqual(streams(it).channelFormat, 'string');
			testCase.verifyEqual(streams(it).sampleRate, 0);
			testCase.verifyEqual(size(streams(it).timeSeries), [1 numel(msgs)]);
			testCase.verifyEqual(streams(it).timeSeries, msgs);
			testCase.verifyEqual(streams(it).timestamps, msgTs, 'AbsTol', 1e-6);
			testCase.verifyTrue(contains(streams(it).xml, ...
				'Text message test stream'));

			% --- keep a copy for manual inspection and print its path
			tag = 'spawn';
			if ctx.attached; tag = 'attach'; end
			testCase.preserveXdf(l, xdf, tag);
		end

		% ---------------------------------------------------------------
		%> @brief RCS replies to invalid commands/selection as expected
		% ---------------------------------------------------------------
		function testRCSCommandValidation(testCase)
			tmp = testCase.makeTempDir();
			logfile = fullfile(tmp, 'labrecorder.log');
			port = testCase.rcsPort();
			ctx = testCase.startLabRecorder(port, ...
				fullfile(tmp, 'unused.xdf'), logfile);

			testCase.verifyEqual(testCase.rcsCmd(ctx, 'select none'), 'OK');
			testCase.verifyEqual(testCase.rcsCmd(ctx, 'start'), ...
				'ERROR no streams selected');
			r = testCase.rcsCmd(ctx, ...
				"select name='NoSuchLSLStream_xyz987654'");
			testCase.verifyTrue(startsWith(r, 'WARNING'), ...
				sprintf('expected WARNING, got "%s"', r));
			testCase.verifyEqual(testCase.rcsCmd(ctx, 'bogus'), ...
				'ERROR unknown command');
			testCase.verifyEqual(testCase.rcsCmd(ctx, 'update'), 'OK');
			testCase.verifyEqual(testCase.rcsCmd(ctx, sprintf( ...
				'filename {root:%s} {template:x_%%n.xdf}', tmp)), 'OK');
			testCase.verifyEqual(testCase.rcsCmd(ctx, 'stop'), 'OK');
		end

	end

	methods (Access = private)

		% ---------------------------------------------------------------
		%> @brief Construct an LSLManager tracked for teardown
		% ---------------------------------------------------------------
		function l = makeManager(testCase, varargin)
			l = LSLManager('verbose', false, varargin{:});
			testCase.managers{end+1} = l;
		end

		% ---------------------------------------------------------------
		%> @brief Unique stream name to avoid stale network entries
		% ---------------------------------------------------------------
		function name = uniqueName(~, prefix)
			name = sprintf('%s_%d_%d', prefix, round(rand()*1e7), randi(9999));
		end

		% ---------------------------------------------------------------
		%> @brief Create and register a temporary directory for this test
		% ---------------------------------------------------------------
		function d = makeTempDir(testCase)
			d = tempname();
			mkdir(d);
			testCase.tmpDirs{end+1} = d;
		end

		% ---------------------------------------------------------------
		%> @brief Find LabRecorderCLI on PATH or in common install folders
		% ---------------------------------------------------------------
		function p = findLabRecorderCLI(~)
			p = '';
			cand = {};
			env = getenv('LABRECORDER_CLI');
			if ~isempty(env); cand{end+1} = env; end
			[st, out] = system('command -v LabRecorderCLI 2>/dev/null');
			if st == 0 && ~isempty(strtrim(out)); cand{end+1} = strtrim(out); end
			home = getenv('HOME');
			cand{end+1} = fullfile(home, '.local', 'bin', 'LabRecorderCLI');
			cand{end+1} = fullfile(home, '.local', 'opt', 'LabRecorderCLI', ...
				'bin', 'LabRecorderCLI');
			cand{end+1} = '/usr/local/bin/LabRecorderCLI';
			cand{end+1} = '/usr/bin/LabRecorderCLI';
			for i = 1:numel(cand)
				if isfile(cand{i}) && exist(cand{i}, 'file') == 2
					p = cand{i};
					return
				end
			end
		end

		% ---------------------------------------------------------------
		%> @brief Get an unused local TCP port from the OS
		% ---------------------------------------------------------------
		function port = freePort(~)
			ss = java.net.ServerSocket(0);
			port = double(ss.getLocalPort());
			ss.close();
		end

		% ---------------------------------------------------------------
		%> @brief RCS port to use: the attach port or a fresh free port
		% ---------------------------------------------------------------
		function port = rcsPort(testCase)
			if ~isnan(testCase.attachPort)
				port = testCase.attachPort;
			else
				port = testCase.freePort();
			end
		end

		% ---------------------------------------------------------------
		%> @brief Try once to connect a Java socket to an RCS port
		% ---------------------------------------------------------------
		function sock = tryConnect(~, port)
			sock = [];
			try
				s = java.net.Socket();
				addr = java.net.InetSocketAddress('127.0.0.1', int32(port));
				s.connect(addr, int32(250));
				sock = s;
			catch
			end
		end

		% ---------------------------------------------------------------
		%> @brief Try to connect to an already-running LabRecorder (attach mode)
		%> @return socket handle, or [] when the port is not reachable
		% ---------------------------------------------------------------
		function sock = attachConnect(testCase, port)
			sock = [];
			for i = 1:15
				sock = testCase.tryConnect(port);
				if ~isempty(sock); return; end
				pause(0.1);
			end
		end

		% ---------------------------------------------------------------
		%> @brief Get an RCS connection: attach to a running LabRecorder,
		%>   or launch a new LabRecorderCLI --rcs
		%>
		%> Attach mode (LABRECORDER_RCS_PORT set): connect to that port, do
		%> not launch or kill anything, and use the RCS `filename` command to
		%> point the recording at the requested xdf path.
		%> Spawn mode: launch LabRecorderCLI on `port` with `-o xdf` and kill
		%> it in teardown.
		% ---------------------------------------------------------------
		function ctx = startLabRecorder(testCase, port, xdf, logfile)
			if ~isnan(testCase.attachPort)
				sock = testCase.attachConnect(port);
				if ~isempty(sock)
					ctx = struct('pid', NaN, 'sock', sock, 'logfile', logfile, ...
						'xdf', xdf, 'port', port, 'attached', true);
					testCase.recorders{end+1} = ctx;
					root = fileparts(xdf);
					[~, base, ext] = fileparts(xdf);
					reply = testCase.rcsCmd(ctx, sprintf( ...
						'filename {root:%s} {template:%s}', root, [base ext]));
					if ~strcmp(reply, 'OK')
						error('LSLManagerLabRecorderTest:attachFilename', ...
							'LabRecorder rejected filename command: %s', reply);
					end
					return
				end
				if isempty(testCase.labRecorder)
					assumeTrue(testCase, false, sprintf( ...
						['Could not connect to LabRecorder RCS on port %d ' ...
						'(is LabRecorder running with "Enable RCS" ticked?) ' ...
						'and LabRecorderCLI is unavailable for spawn fallback'], port));
				end
				warning('LSLManagerLabRecorderTest:attachFallback', ...
					['Could not connect to LabRecorder RCS on port %d; ' ...
					'falling back to spawning LabRecorderCLI'], port);
				port = testCase.freePort();
			end
			cmd = sprintf(['%s --rcs --no-stdin --rcs-port %d -o "%s" ' ...
				'</dev/null >"%s" 2>&1 & echo $!'], ...
				testCase.labRecorder, port, xdf, logfile);
			[st, out] = system(cmd);
			if st ~= 0
				error('LSLManagerLabRecorderTest:launchFailed', ...
					'Could not launch LabRecorderCLI: %s', out);
			end
			pid = str2double(strtrim(out));
			if isnan(pid)
				error('LSLManagerLabRecorderTest:noPid', ...
					'Could not get LabRecorderCLI PID (got "%s")', out);
			end
			ctx = struct('pid', pid, 'sock', [], 'logfile', logfile, ...
				'xdf', xdf, 'port', port, 'attached', false);
			testCase.recorders{end+1} = ctx;
			for i = 1:100
				sock = testCase.tryConnect(port);
				if ~isempty(sock)
					testCase.recorders{end}.sock = sock;
					ctx.sock = sock;
					return
				end
				pause(0.1);
			end
			logTxt = '';
			try logTxt = fileread(logfile); catch; end %#ok<CTCH>
			error('LSLManagerLabRecorderTest:rcsConnect', ...
				'LabRecorderCLI did not open RCS port %d. Log:\n%s', port, logTxt);
		end

		% ---------------------------------------------------------------
		%> @brief Close the socket; in spawn mode terminate LabRecorderCLI
		%>
		%> Attach mode never kills the running instance (we did not start it).
		% ---------------------------------------------------------------
		function stopRecorder(testCase, ctx) %#ok<INUSD>
			try
				if ~isempty(ctx.sock); ctx.sock.close(); end
			catch
			end
			if ctx.attached
				return
			end
			try
				if isnan(ctx.pid); return; end
				system(sprintf('kill -TERM %d >/dev/null 2>&1', ctx.pid));
				for i = 1:30
					if system(sprintf('kill -0 %d >/dev/null 2>&1', ctx.pid)) ~= 0
						return
					end
					pause(0.1);
				end
				system(sprintf('kill -9 %d >/dev/null 2>&1', ctx.pid));
			catch
			end
		end

		% ---------------------------------------------------------------
		%> @brief Send an RCS command and return the reply string
		%>
		%> Replies have no trailing newline ("OK", "WARNING ..." or
		%> "ERROR ..."), so read available bytes after a short settle.
		% ---------------------------------------------------------------
		function reply = rcsCmd(testCase, ctx, cmd) %#ok<INUSL>
			cmd = char(cmd);
			out = ctx.sock.getOutputStream();
			in = ctx.sock.getInputStream();
			bytes = unicode2native([cmd newline], 'UTF-8');
			out.write(typecast(bytes, 'int8'));
			out.flush();
			reply = '';
			t = tic;
			while isempty(reply) && toc(t) < 8
				n = in.available();
				if n > 0
					pause(0.02);
					n = in.available();
					b = zeros(1, n, 'int32');
					for i = 1:n
						b(i) = in.read();
					end
					reply = strtrim(char(uint8(b)));
				else
					pause(0.01);
				end
			end
			if isempty(reply)
				error('LSLManagerLabRecorderTest:noReply', ...
					'No reply from LabRecorder RCS for command: %s', cmd);
			end
		end

		% ---------------------------------------------------------------
		%> @brief Select a stream by name, retrying if discovery lags
		% ---------------------------------------------------------------
		function r = selectStream(testCase, ctx, name)
			r = '';
			for attempt = 1:10
				r = testCase.rcsCmd(ctx, ...
					sprintf('select name=''%s''', name));
				if startsWith(r, 'OK')
					return
				end
				testCase.rcsCmd(ctx, 'update');
				pause(0.2);
			end
		end

		% ---------------------------------------------------------------
		%> @brief Wait for the recording to finalize after `stop`
		%>
		%> Spawn mode: watch the LabRecorder log for "Finished".
		%> Attach mode: there is no log, so clear the selection and poll
		%> `start`: while the GUI/CLI is finishing it replies "WARNING
		%> already recording"; once finalized with nothing selected it replies
		%> "ERROR no streams selected" (a safe, side-effect-free probe).
		% ---------------------------------------------------------------
		function [finished, detail] = waitForFinished(testCase, ctx)
			finished = false;
			detail = '';
			if ~ctx.attached
				[finished, detail] = testCase.waitForLog(ctx.logfile, 'Finished', 15);
				return
			end
			r = testCase.rcsCmd(ctx, 'select none');
			if ~strcmp(r, 'OK')
				detail = sprintf('select none failed: %s', r);
				return
			end
			t = tic;
			while toc(t) < 15
				r = testCase.rcsCmd(ctx, 'start');
				if startsWith(r, 'ERROR no streams selected')
					finished = true;
					return
				elseif startsWith(r, 'OK')
					testCase.rcsCmd(ctx, 'stop');
					detail = 'start probe unexpectedly began a recording (stopped)';
					return
				end
				pause(0.05);
			end
			detail = sprintf('timed out waiting to finish; last reply "%s"', r);
		end

		% ---------------------------------------------------------------
		%> @brief Copy a test XDF to a persistent folder and print its path
		%>
		%> The per-test temp folder is removed in teardown, so copy the XDF to
		%> `~/OptickaFiles/SavedData/LSLManagerLabRecorderTest/` and print the
		%> full path so it can be opened after the tests.
		% ---------------------------------------------------------------
		function dest = preserveXdf(testCase, l, xdf, tag)
			destDir = fullfile(l.paths.savedData, 'LSLManagerLabRecorderTest');
			if ~isfolder(destDir); mkdir(destDir); end
			stamp = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
			dest = fullfile(destDir, sprintf( ...
				'lslmanager_recording_%s_%s.xdf', tag, stamp));
			n = 1;
			while isfile(dest)
				dest = fullfile(destDir, sprintf( ...
					'lslmanager_recording_%s_%s_%d.xdf', tag, stamp, n));
				n = n + 1;
			end
			ok = copyfile(xdf, dest);
			testCase.verifyTrue(ok && isfile(dest), ...
				sprintf('Could not copy XDF to %s', dest));
			fprintf('\n>>> LSLManagerLabRecorderTest: saved XDF -> %s\n', dest);
		end

		% ---------------------------------------------------------------
		%> @brief Wait for a line in the LabRecorder log file
		% ---------------------------------------------------------------
		function [ok, txt] = waitForLog(testCase, logfile, needle, timeout) %#ok<INUSL>
			ok = false;
			txt = '';
			t = tic;
			while toc(t) < timeout
				if isfile(logfile)
					try txt = fileread(logfile); catch; end %#ok<CTCH>
					if contains(txt, needle)
						ok = true;
						return
					end
				end
				pause(0.05);
			end
		end

	end

end
