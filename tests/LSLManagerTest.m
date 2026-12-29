% ========================================================================
%> @class LSLManagerTest
%> @brief Class-based unit tests for LSLManager (liblsl-Matlab wrapper).
%>
%> Tests construction/dependency checks, outlet/inlet round trips, stream
%> metadata, buffered recording (peek/consume/clear by count and time
%> range), the Opticka strobe IO contract, the TittaLSL-compatible gaze
%> outlet, string streams and timer-based recording.
%>
%> Requires the liblsl-Matlab toolbox on the MATLAB path (root + bin/);
%> tests are skipped when it is not installed.
%>
%> Run with:
%>   >> runtests('tests/LSLManagerTest.m')
%>   >> addpath('tests')
%>   >> runOptickaTests('LSLManagerTest')
%>
%> Copyright (c) 2026 Ian Max Andolina — LGPL3, see LICENCE.md
% ========================================================================
classdef LSLManagerTest < matlab.unittest.TestCase

	properties
		%> managers created during a test, closed in teardown
		managers = {}
	end

	methods (TestClassSetup)
		function setupPath(testCase)
			addOptickaToPath;
			assumeTrue(testCase, exist('lsl_loadlib','file') ~= 0 && ...
				exist('lsl_loadlib_','file') ~= 0, ...
				'liblsl-Matlab is not installed; skipping LSLManagerTest');
		end
	end

	methods (TestMethodTeardown)
		function closeManagers(testCase)
			for i = numel(testCase.managers):-1:1
				try testCase.managers{i}.close(); catch; end %#ok<CTCH>
				try delete(testCase.managers{i}); catch; end %#ok<CTCH>
			end
			testCase.managers = {};
		end
	end

	methods (Test, TestTags = {'CI'})

		% ---------------------------------------------------------------
		%> @brief Construction loads liblsl and reports dependency state
		% ---------------------------------------------------------------
		function testConstructionAndDependency(testCase)
			l = testCase.makeManager();
			testCase.verifyFalse(l.isOpen);
			testCase.verifyTrue(l.lslVersion >= 100);
			testCase.verifyFalse(isempty(l.lslVersionString));
			testCase.verifyEmpty(l.outlet);
			testCase.verifyEmpty(l.outlets);
			testCase.verifyEmpty(l.inlets);
			testCase.verifyFalse(startsWith(l.streamName, 'Tobii_'));
			testCase.verifyFalse(startsWith(l.streamName, 'TittaLSL'));
			ci = l.checkCollisions();
			testCase.verifyFalse(ci.lslShadowed);
			testCase.verifyFalse(ci.managerShadowed);
			testCase.verifyTrue(ci.noCollision);
		end

		% ---------------------------------------------------------------
		%> @brief Outlet -> resolve -> inlet -> sample/chunk round trip
		% ---------------------------------------------------------------
		function testOutletInletRoundtrip(testCase)
			name = testCase.uniqueName('LSLTestRound');
			l = testCase.makeManager();
			l.streamName = name;
			l.streamType = 'Markers';
			l.channelCount = 2;
			l.sampleRate = 100;
			testCase.verifyTrue(l.open());
			testCase.verifyTrue(l.isOpen);
			testCase.verifyTrue(l.hasOutlet(name));
			testCase.verifyTrue(l.hasStream(name));

			info = l.getOutletInfo(name);
			testCase.verifyEqual(info.name, name);
			testCase.verifyEqual(info.type, 'Markers');
			testCase.verifyEqual(info.channelCount, 2);
			testCase.verifyEqual(info.sampleRate, 100);
			testCase.verifyEqual(info.channelFormat, 'cf_float32');
			testCase.verifyTrue(startsWith(info.sourceId, 'Opticka:'));
			testCase.verifyTrue(contains(info.sourceId, '@'));

			r = testCase.makeManager();
			streams = r.resolveStreams('name', name, 1, 5);
			testCase.verifyNumElements(streams, 1);
			testCase.verifyEqual(streams(1).name, name);
			testCase.verifyEqual(streams(1).type, 'Markers');
			testCase.verifyEqual(streams(1).channelCount, 2);
			testCase.verifyEqual(streams(1).sampleRate, 100);
			testCase.verifyEqual(streams(1).channelFormat, 'cf_float32');
			testCase.verifyEqual(streams(1).sourceId, info.sourceId);
			testCase.verifyTrue(r.createInlet('in', streams(1)));
			r.openStream('in', 5);
			testCase.verifyTrue(l.waitForConsumers(name, 5));

			t0 = l.getLSLTime();
			testCase.verifyTrue(l.pushSample([1.5 2.5], t0));
			[sample, ts, lts] = r.pullSample('in', 5);
			testCase.verifyEqual(sample, [1.5 2.5], 'AbsTol', 1e-6);
			testCase.verifyEqual(ts, t0, 'AbsTol', 1e-9);
			testCase.verifyEqual(lts, ts + r.inlets(1).timeOffset, 'AbsTol', 1e-9);

			chunk = [1 2 3; 4 5 6];
			ct = t0 + [0.01 0.02 0.03];
			testCase.verifyTrue(l.pushChunk(chunk, ct));
			[got, gts] = testCase.collectChunk(r, 'in', 2, 3, 5);
			testCase.verifyEqual(got, chunk, 'AbsTol', 1e-6);
			testCase.verifyEqual(gts, ct, 'AbsTol', 1e-9);

			testCase.verifyTrue(l.destroyOutlet(name));
			testCase.verifyFalse(l.hasOutlet(name));
			testCase.verifyFalse(l.hasStream(name));
			testCase.verifyTrue(r.destroyInlet('in'));
		end

		% ---------------------------------------------------------------
		%> @brief Nested metadata becomes stream desc XML and is discoverable
		% ---------------------------------------------------------------
		function testMetadataAndDiscovery(testCase)
			name = testCase.uniqueName('LSLTestMeta');
			l = testCase.makeManager();
			desc = struct('manufacturer','Opticka', 'model','TestRig', ...
				'channels', struct('channel', struct( ...
				'label', {'C3','C4','Cz'}, ...
				'unit', {'microvolts','microvolts','microvolts'}, ...
				'type', {'EEG','EEG','EEG'})));
			testCase.verifyTrue(l.createOutlet(name, 'EEG', 3, 250, ...
				'cf_float32', '', desc, true));
			info = l.getOutletInfo(name);
			testCase.verifyEqual(info.channelCount, 3);
			testCase.verifyTrue(contains(info.xml, '<label>C3</label>'));
			testCase.verifyTrue(contains(info.xml, 'Opticka'));
			testCase.verifyTrue(contains(info.xml, 'microvolts'));

			streams = l.findStreams(2, 'EEG');
			testCase.verifyTrue(any(strcmp({streams.name}, name)));

			r = testCase.makeManager();
			streams = r.resolveStreams('name', name, 1, 5);
			testCase.verifyTrue(r.createInlet('eeg', streams(1)));
			full = r.getInletInfo('eeg', 5);
			testCase.verifyEqual(full.channelCount, 3);
			testCase.verifyTrue(contains(full.xml, '<label>C4</label>'));

			% predicate resolver with a name condition
			streams = r.resolvePredicate(sprintf('name=''%s''', name), 1, 5);
			testCase.verifyNumElements(streams, 1);
		end

		% ---------------------------------------------------------------
		%> @brief Receiver-style buffered peek/consume by count and time
		% ---------------------------------------------------------------
		function testBufferedRecording(testCase)
			name = testCase.uniqueName('LSLTestBuf');
			l = testCase.makeManager();
			l.streamName = name;
			l.channelCount = 2;
			l.sampleRate = 1000;
			testCase.verifyTrue(l.open());

			r = testCase.makeManager();
			streams = r.resolveStreams('name', name, 1, 5);
			testCase.verifyTrue(r.createInlet('buf', streams(1)));
			testCase.verifyTrue(r.startRecording('buf'));
			testCase.verifyTrue(l.waitForConsumers(name, 5));

			t0 = l.getLSLTime();
			for i = 1:10
				testCase.verifyTrue(l.pushSample([i; i*2], t0 + i*0.01));
			end
			testCase.waitUntil(@() r.bufferSize('buf') >= 10, 5, ...
				'buffered recording did not receive 10 samples');
			testCase.verifyTrue(r.isRecording('buf'));
			testCase.verifyEqual(r.bufferSize('buf'), 10);

			d = r.peekN('buf', 3, 'last');
			testCase.verifyEqual(d.nSamples, 3);
			testCase.verifyEqual(d.data, [8 9 10; 16 18 20], 'AbsTol', 1e-6);
			testCase.verifyEqual(d.timestamps, t0 + [0.08 0.09 0.10], 'AbsTol', 1e-6);
			testCase.verifyEqual(d.localTimestamps, ...
				d.timestamps + r.inlets(1).timeOffset, 'AbsTol', 1e-6);

			d = r.peekN('buf', 2, 'first');
			testCase.verifyEqual(d.data, [1 2; 2 4], 'AbsTol', 1e-6);

			d = r.consumeN('buf', 4, 'first');
			testCase.verifyEqual(d.nSamples, 4);
			testCase.verifyEqual(d.data, [1 2 3 4; 2 4 6 8], 'AbsTol', 1e-6);
			testCase.verifyEqual(r.bufferSize('buf'), 6);

			d = r.consumeTimeRange('buf', t0+0.045, t0+0.075, false);
			testCase.verifyEqual(d.nSamples, 3);
			testCase.verifyEqual(d.data, [5 6 7; 10 12 14], 'AbsTol', 1e-6);
			testCase.verifyEqual(r.bufferSize('buf'), 3);

			d = r.peekTimeRange('buf', t0+0.085, t0+0.105, false);
			testCase.verifyEqual(d.nSamples, 2);
			testCase.verifyEqual(d.data, [9 10; 18 20], 'AbsTol', 1e-6);

			d = r.peekN('buf');
			testCase.verifyEqual(d.nSamples, 1);
			testCase.verifyEqual(d.data, [10; 20], 'AbsTol', 1e-6);

			r.clearTimeRange('buf', t0+0.085, t0+0.105, false);
			testCase.verifyEqual(r.bufferSize('buf'), 1);

			r.clearBuffer('buf');
			testCase.verifyEqual(r.bufferSize('buf'), 0);

			testCase.verifyTrue(r.stopRecording('buf', true));
			testCase.verifyFalse(r.isRecording('buf'));
			testCase.verifyEqual(r.bufferSize('buf'), 0);
		end

		% ---------------------------------------------------------------
		%> @brief Opticka IO contract: prepare/trigger/send strobe + TTL
		% ---------------------------------------------------------------
		function testStrobeIOContract(testCase)
			name = testCase.uniqueName('LSLTestIO');
			l = testCase.makeManager();
			l.streamName = name;
			l.channelCount = 1;
			l.sampleRate = 0;
			testCase.verifyTrue(l.open());

			r = testCase.makeManager();
			streams = r.resolveStreams('name', name, 1, 5);
			testCase.verifyTrue(r.createInlet('in', streams(1)));
			r.openStream('in', 5);
			testCase.verifyTrue(l.waitForConsumers(name, 5));

			l.prepareStrobe(7);
			testCase.verifyEqual(l.sendValue, 7);
			testCase.verifyEmpty(l.lastValue);
			l.triggerStrobe();
			l.sendStrobe(42);
			l.sendTTL(9);
			[samples, ~] = testCase.collectSamples(r, 'in', 3, 5);
			testCase.verifyEqual(samples, [7 42 9], 'AbsTol', 1e-6);
			testCase.verifyEqual(l.sendValue, 9);
			testCase.verifyEqual(l.lastValue, 42);

			l.resetStrobe();
			testCase.verifyEqual(l.sendValue, 0);
			testCase.verifyEmpty(l.lastValue);

			l.startFixation(); l.correct(); l.incorrect(); l.breakFixation();
			[samples, ~] = testCase.collectSamples(r, 'in', 4, 5);
			testCase.verifyEqual(samples, [3 4 6 5], 'AbsTol', 1e-6);
		end

		% ---------------------------------------------------------------
		%> @brief TittaLSL-compatible 37-channel gaze outlet and pushGaze
		% ---------------------------------------------------------------
		function testGazeOutletAndPush(testCase)
			l = testCase.makeManager();
			l.streamName = testCase.uniqueName('LSLTestGazeBase');
			testCase.verifyTrue(l.createGazeOutlet('', 120));
			gName = l.gazeStream;
			testCase.verifyEqual(gName, [l.streamName '_gaze']);
			info = l.getOutletInfo(gName);
			testCase.verifyEqual(info.type, 'Gaze');
			testCase.verifyEqual(info.channelCount, 37);
			testCase.verifyEqual(info.channelFormat, 'cf_double64');
			testCase.verifyEqual(info.sampleRate, 120);
			testCase.verifyTrue(contains(info.xml, 'gaze_point.left_eye'));
			testCase.verifyTrue(contains(info.xml, 'gaze_point.right_eye'));
			testCase.verifyTrue(contains(info.xml, 'device_time_stamp'));

			r = testCase.makeManager();
			streams = r.resolveStreams('name', gName, 1, 5);
			testCase.verifyTrue(r.createInlet('gaze', streams(1)));
			r.openStream('gaze', 5);
			testCase.verifyTrue(l.waitForConsumers(gName, 5));

			g = struct( ...
				'leftGazePoint',[0.25 0.75], 'leftGazePointUser',[1 2 3], ...
				'leftGazePointValid',true, 'leftPupilDiameter',3.5, ...
				'leftPupilValid',true, 'leftGazeOrigin',[4 5 6], ...
				'leftGazeOriginValid',true, 'leftEyeOpenness',7.5, ...
				'leftEyeOpennessValid',true, ...
				'rightGazePoint',[0.5 0.25], 'rightGazePointUser',[7 8 9], ...
				'rightGazePointValid',false, 'rightPupilDiameter',4.5, ...
				'rightPupilValid',false, 'rightGazeOrigin',[9 8 7], ...
				'rightGazeOriginValid',false, 'rightEyeOpenness',6.5, ...
				'rightEyeOpennessValid',false, 'deviceTimeStamp',12.5);
			t0 = l.getLSLTime();
			testCase.verifyTrue(l.pushGaze(g, t0));
			[p, pt] = r.pullSample('gaze', 5);
			testCase.verifyNumElements(p, 37);
			testCase.verifyEqual(p(1:2), [0.25 0.75], 'AbsTol', 1e-9);
			testCase.verifyEqual(p(3:5), [1 2 3], 'AbsTol', 1e-9);
			testCase.verifyEqual(p(6), 1);
			testCase.verifyEqual(p(7), 1);
			testCase.verifyEqual(p(8), 3.5);
			testCase.verifyEqual(p(9), 1);
			testCase.verifyEqual(p(11:13), [4 5 6], 'AbsTol', 1e-9);
			testCase.verifyEqual(p(16), 7.5);
			testCase.verifyEqual(p(19:20), [0.5 0.25], 'AbsTol', 1e-9);
			testCase.verifyEqual(p(24), 0);
			testCase.verifyEqual(p(26), 4.5);
			testCase.verifyEqual(p(34), 6.5);
			testCase.verifyEqual(p(37), 12.5, 'AbsTol', 1e-9);
			testCase.verifyEqual(pt, t0, 'AbsTol', 1e-9);

			vec = (1:37)';
			t1 = l.getLSLTime();
			testCase.verifyTrue(l.pushGaze(vec, t1));
			[p, pt] = r.pullSample('gaze', 5);
			testCase.verifyEqual(p, vec', 'AbsTol', 1e-9);
			testCase.verifyEqual(pt, t1, 'AbsTol', 1e-9);
		end

		% ---------------------------------------------------------------
		%> @brief String channel streams push/pull sample-by-sample
		% ---------------------------------------------------------------
		function testStringStream(testCase)
			name = testCase.uniqueName('LSLTestStr');
			l = testCase.makeManager();
			l.streamName = name;
			l.channelCount = 2;
			l.channelFormat = 'cf_string';
			l.sampleRate = 0;
			testCase.verifyTrue(l.open());

			r = testCase.makeManager();
			streams = r.resolveStreams('name', name, 1, 5);
			testCase.verifyEqual(streams(1).channelFormat, 'cf_string');
			testCase.verifyTrue(r.createInlet('str', streams(1)));
			r.openStream('str', 5);
			testCase.verifyTrue(l.waitForConsumers(name, 5));

			testCase.verifyTrue(l.pushSample({'hello','world'}));
			[p, ts] = r.pullSample('str', 5);
			testCase.verifyTrue(iscell(p));
			testCase.verifyEqual(p, {'hello','world'});
			testCase.verifyTrue(ts > 0);

			% buffered recording is numeric-only
			testCase.verifyError(@() r.startRecording('str'), ...
				'LSLManager:stringBuffer');
		end

		% ---------------------------------------------------------------
		%> @brief stopOutlet pauses pushes, startOutlet resumes, destroy removes
		% ---------------------------------------------------------------
		function testOutletLifecycle(testCase)
			name = testCase.uniqueName('LSLTestLife');
			l = testCase.makeManager();
			l.streamName = name;
			l.channelCount = 1;
			testCase.verifyTrue(l.open());
			testCase.verifyTrue(l.isStreaming(name));
			testCase.verifyTrue(l.stopOutlet(name));
			testCase.verifyFalse(l.isStreaming(name));
			testCase.verifyFalse(l.pushSample(5));

			r = testCase.makeManager();
			streams = r.resolveStreams('name', name, 1, 5);
			testCase.verifyTrue(r.createInlet('in', streams(1)));
			r.openStream('in', 2);
			testCase.verifyTrue(l.waitForConsumers(name, 5));
			testCase.verifyTrue(l.startOutlet(name));
			testCase.verifyTrue(l.isStreaming(name));
			testCase.verifyTrue(l.pushSample(11));
			[p, ~] = r.pullSample('in', 5);
			testCase.verifyEqual(p, 11, 'AbsTol', 1e-6);

			testCase.verifyTrue(l.destroyOutlet(name));
			testCase.verifyFalse(l.hasOutlet(name));
		end

		% ---------------------------------------------------------------
		%> @brief useTimer polls inlets automatically while recording
		% ---------------------------------------------------------------
		function testTimerRecording(testCase)
			name = testCase.uniqueName('LSLTestTimer');
			l = testCase.makeManager();
			l.streamName = name;
			l.channelCount = 1;
			l.sampleRate = 100;
			testCase.verifyTrue(l.open());

			r = testCase.makeManager('useTimer', true, 'timerPeriod', 0.05);
			streams = r.resolveStreams('name', name, 1, 5);
			testCase.verifyTrue(r.createInlet('in', streams(1)));
			testCase.verifyTrue(r.startRecording('in'));
			testCase.verifyTrue(l.waitForConsumers(name, 5));
			for i = 1:5
				testCase.verifyTrue(l.pushSample(i, l.getLSLTime()));
				pause(0.02);
			end
			testCase.waitUntil(@() r.bufferSize('in') >= 5, 5, ...
				'timer did not buffer samples');
			d = r.consumeN('in');
			testCase.verifyEqual(d.data, 1:5, 'AbsTol', 1e-6);
			testCase.verifyTrue(r.stopRecording('in', true));
			testCase.verifyFalse(r.isRecording('in'));
		end

	end

	methods (Access = private)

		% ---------------------------------------------------------------
		%> @brief Construct a manager tracked for teardown
		% ---------------------------------------------------------------
		function l = makeManager(testCase, varargin)
			l = LSLManager('verbose', false, varargin{:});
			testCase.managers{end+1} = l;
		end

		% ---------------------------------------------------------------
		%> @brief Unique stream name to avoid stale network entries
		% ---------------------------------------------------------------
		function name = uniqueName(testCase, prefix) %#ok<INUSD>
			name = sprintf('%s_%d_%d', prefix, round(rand()*1e7), randi(9999));
		end

		% ---------------------------------------------------------------
		%> @brief Poll a condition until true or timeout
		% ---------------------------------------------------------------
		function waitUntil(testCase, fn, timeout, msg)
			t = tic;
			while toc(t) < timeout
				if fn(); return; end
				pause(0.01);
			end
			testCase.verifyTrue(fn(), msg);
		end

		% ---------------------------------------------------------------
		%> @brief Pull n single-channel samples with a per-sample timeout
		% ---------------------------------------------------------------
		function [vals, tss] = collectSamples(testCase, r, name, n, timeout)
			vals = zeros(1,n); tss = zeros(1,n);
			for i = 1:n
				[s, t] = r.pullSample(name, timeout);
				if isempty(s)
					testCase.verifyTrue(false, ...
						sprintf('timed out waiting for sample %d/%d on "%s"', i, n, name));
					return
				end
				vals(i) = s;
				tss(i) = t;
			end
		end

		% ---------------------------------------------------------------
		%> @brief Collect a multi-channel chunk of n samples
		% ---------------------------------------------------------------
		function [chunk, timestamps] = collectChunk(testCase, r, name, chans, n, timeout)
			chunk = zeros(chans, 0);
			timestamps = zeros(1, 0);
			t = tic;
			while size(chunk,2) < n && toc(t) < timeout
				[c, ts] = r.pullChunk(name);
				if ~isempty(c)
					chunk = [chunk c]; %#ok<AGROW>
					timestamps = [timestamps ts]; %#ok<AGROW>
				else
					pause(0.01);
				end
			end
			testCase.verifyEqual(size(chunk,2), n, ...
				sprintf('expected %d samples on "%s"', n, name));
		end

	end
end
