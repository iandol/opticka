% ========================================================================
%> @class EyelinkAnalysisTest
%> @brief Class-based unit tests for eyelinkAnalysis eye selection
%> (LEFT_EYE / RIGHT_EYE / BINOCULAR) and for the binocular sample and
%> event parsing paths.
%>
%> The EDF reader (edfmex) is bypassed: eyelinkAnalysis.setRaw() accepts a
%> synthetic structure with the same layout edfmex returns, so the parser can
%> be exercised for monocular LEFT, monocular RIGHT and BINOCULAR recordings
%> without a binary EDF fixture (no binocular EDF can be produced locally,
%> there is no asc2edf). A real EDF can be tested by pointing the
%> OPTICKA_EYELINK_EDF environment variable at one.
%>
%> Run with:
%>   >> addpath('tests')
%>   >> runOptickaTests('EyelinkAnalysisTest')
%>   >> runtests('tests/EyelinkAnalysisTest.m')
%>
%> Copyright (c) 2026 Ian Max Andolina — LGPL3, see LICENCE.md
% ========================================================================
classdef EyelinkAnalysisTest < matlab.unittest.TestCase

	methods (TestClassSetup)
		function setupPath(testCase)
			%> Add Opticka to the MATLAB path once for all tests
			addOptickaToPath;
			%> the full saccade classification needs the NystromHolmqvist2010
			%> toolbox; add it when it sits beside the repository
			try %#ok<*TRYNC>
				c = fullfile(fileparts(fileparts(optickaRoot)),'NystromHolmqvist2010');
				if exist(fullfile(c,'defaultParameters.m'),'file') == 2
					addpath(c);
				end
			end
		end
	end

	% ===================================================================
	% CI-SAFE TESTS (no PTB window required unless stated)
	% ===================================================================
	methods (Test, TestTags = {'CI'})

		% ---------------------------------------------------------------
		%> @brief the three Eyelink eye identifiers must be 0, 1 and 2
		% ---------------------------------------------------------------
		function testEyeConstants(testCase)
			verifyEqual(testCase, eyelinkManager.LEFT_EYE, 0, 'LEFT_EYE');
			verifyEqual(testCase, eyelinkManager.RIGHT_EYE, 1, 'RIGHT_EYE');
			verifyEqual(testCase, eyelinkManager.BINOCULAR, 2, 'BINOCULAR');
			verifyEqual(testCase, eyelinkAnalysis.EYES.LEFT, 0, 'EYES.LEFT');
			verifyEqual(testCase, eyelinkAnalysis.EYES.RIGHT, 1, 'EYES.RIGHT');
			verifyEqual(testCase, eyelinkAnalysis.EYES.BINOCULAR, 2, 'EYES.BINOCULAR');
		end

		% ---------------------------------------------------------------
		%> @brief eye name lookup must handle -1 without indexing errors
		% ---------------------------------------------------------------
		function testEyeNames(testCase)
			verifyEqual(testCase, eyelinkManager.eyeName(0), 'LEFT');
			verifyEqual(testCase, eyelinkManager.eyeName(1), 'RIGHT');
			verifyEqual(testCase, eyelinkManager.eyeName(2), 'BINOCULAR');
			verifyEqual(testCase, eyelinkManager.eyeName(-1), 'UNKNOWN');
			verifyEqual(testCase, eyelinkAnalysis.eyeName(2), 'BINOCULAR');
			verifyEqual(testCase, eyelinkAnalysis.eyeName(-1), 'UNKNOWN');
		end

		% ---------------------------------------------------------------
		%> @brief normaliseEye maps strings and 0/1/2 onto eye identifiers
		% ---------------------------------------------------------------
		function testNormaliseEye(testCase)
			verifyEqual(testCase, eyelinkManager.normaliseEye('left'), 0);
			verifyEqual(testCase, eyelinkManager.normaliseEye('LEFT'), 0);
			verifyEqual(testCase, eyelinkManager.normaliseEye('right'), 1);
			verifyEqual(testCase, eyelinkManager.normaliseEye('Right'), 1);
			verifyEqual(testCase, eyelinkManager.normaliseEye('both'), 2);
			verifyEqual(testCase, eyelinkManager.normaliseEye('binocular'), 2);
			verifyEqual(testCase, eyelinkManager.normaliseEye(0), 0);
			verifyEqual(testCase, eyelinkManager.normaliseEye(1), 1);
			verifyEqual(testCase, eyelinkManager.normaliseEye(2), 2);
			%> 3 is the RECORDINGS/BOTH encoding, NOT an eye identifier: it
			%> must warn rather than be silently accepted
			verifyWarning(testCase, @() eyelinkManager.normaliseEye(3), ...
				'eyelinkManager:eyeSelector');
			verifyEqual(testCase, eyelinkManager.normaliseEye(3), 0);
		end

		% ---------------------------------------------------------------
		%> @brief resolveEye intersects requested and available eyes
		% ---------------------------------------------------------------
		function testResolveEye(testCase)
			verifyEqual(testCase, eyelinkManager.resolveEye(2,2), 2, 'both -> both');
			verifyEqual(testCase, eyelinkManager.resolveEye(2,0), 0, 'both -> left only');
			verifyEqual(testCase, eyelinkManager.resolveEye(2,1), 1, 'both -> right only');
			verifyEqual(testCase, eyelinkManager.resolveEye(0,0), 0);
			verifyEqual(testCase, eyelinkManager.resolveEye(1,1), 1);
			verifyEqual(testCase, eyelinkManager.resolveEye(0,1), 1, 'left asked, right only');
			verifyEqual(testCase, eyelinkManager.resolveEye(1,0), 0, 'right asked, left only');
			verifyEqual(testCase, eyelinkManager.resolveEye(2,-1), 2, 'unknown availability');
		end

		% ---------------------------------------------------------------
		%> @brief calibration.eyeUsed is normalised on assignment
		% ---------------------------------------------------------------
		function testCalibrationNormalisation(testCase)
			eT = eyelinkManager('verbose',false,'isDummy',true);
			verifyEqual(testCase, eT.calibration.eyeUsed, 0, 'default LEFT_EYE');
			eT.calibration.eyeUsed = 'both';
			verifyEqual(testCase, eT.calibration.eyeUsed, 2, 'string both -> BINOCULAR');
			eT.calibration.eyeUsed = 'RIGHT';
			verifyEqual(testCase, eT.calibration.eyeUsed, 1, 'string RIGHT -> RIGHT_EYE');
			eT.calibration.eyeUsed = 2;
			verifyEqual(testCase, eT.calibration.eyeUsed, 2, 'numeric passthrough');
			verifyEqual(testCase, eT.eyeAvailable, -1, 'eyeAvailable unknown before init');
			verifyEmpty(testCase, eT.xLeft, 'xLeft empty before any sample');
			verifyEmpty(testCase, eT.xRight, 'xRight empty before any sample');
		end

		% ---------------------------------------------------------------
		%> @brief eyeUsed defaults to BINOCULAR and nothing is resolved yet
		% ---------------------------------------------------------------
		function testAnalysisDefaults(testCase)
			eA = eyelinkAnalysis('file','synthetic.edf','dir',tempdir);
			verifyEqual(testCase, eA.eyeUsed, 2, 'default eyeUsed = BINOCULAR');
			verifyEqual(testCase, eA.eyeAvailable, -1, 'eyeAvailable unknown');
			verifyEqual(testCase, eA.eyeUsedResolved, -1, 'eyeUsedResolved unknown');
		end

		% ---------------------------------------------------------------
		%> @brief RECORDINGS.eye = 3 detects a binocular recording
		% ---------------------------------------------------------------
		function testDetectBinocularRecording(testCase)
			eA = testCase.makeAnalysis('both');
			verifyEqual(testCase, eA.eyeAvailable, 2, 'both eyes recorded');
			verifyEqual(testCase, eA.eyeUsedResolved, 2, 'both eyes analysed');
		end

		% ---------------------------------------------------------------
		%> @brief RECORDINGS.eye = 1/2 detects monocular recordings
		% ---------------------------------------------------------------
		function testDetectMonocularRecording(testCase)
			eA = testCase.makeAnalysis('left');
			verifyEqual(testCase, eA.eyeAvailable, 0, 'left eye only');
			verifyEqual(testCase, eA.eyeUsedResolved, 0);
			eA = testCase.makeAnalysis('right');
			verifyEqual(testCase, eA.eyeAvailable, 1, 'right eye only');
			verifyEqual(testCase, eA.eyeUsedResolved, 1);
		end

		% ---------------------------------------------------------------
		%> @brief without RECORDINGS the whole gx trace is used to detect eyes
		% ---------------------------------------------------------------
		function testDetectFromSamples(testCase)
			raw = EyelinkAnalysisTest.syntheticEDF('both');
			raw = rmfield(raw,'RECORDINGS');
			eA = EyelinkAnalysisTest.fromRaw(raw);
			verifyEqual(testCase, eA.eyeAvailable, 2, 'detected from samples');
			raw = EyelinkAnalysisTest.syntheticEDF('right');
			raw = rmfield(raw,'RECORDINGS');
			eA = EyelinkAnalysisTest.fromRaw(raw);
			verifyEqual(testCase, eA.eyeAvailable, 1, 'right only from samples');
		end

		% ---------------------------------------------------------------
		%> @brief binocular EDF events must not be interleaved between eyes
		% ---------------------------------------------------------------
		function testBinocularEventDemultiplex(testCase)
			eA = testCase.makeAnalysis('both');
			eA.parseSimple;
			t = eA.trials(1);
			verifyEqual(testCase, numel(t.fixationsL), 2, 'two left fixations');
			verifyEqual(testCase, numel(t.fixationsR), 2, 'two right fixations');
			%> the summary list holds the PRIMARY eye only, not both eyes
			%> mixed together (the old behaviour gave 4)
			verifyEqual(testCase, numel(t.fixations), 2, 'primary fixations');
			verifyEqual(testCase, numel(t.saccadesL), 1, 'one left saccade');
			verifyEqual(testCase, numel(t.saccadesR), 1, 'one right saccade');
			verifyEqual(testCase, numel(t.saccades), 1, 'primary saccades');
			verifyEqual(testCase, t.nfix, 2, 'nfix counts primary only');
			verifyEqual(testCase, t.fixationsL(1).eye, 0, 'left event eye=0');
			verifyEqual(testCase, t.fixationsR(1).eye, 1, 'right event eye=1');
			verifyEqual(testCase, t.nfixL, 2, 'nfixL');
			verifyEqual(testCase, t.nfixR, 2, 'nfixR');
		end

		% ---------------------------------------------------------------
		%> @brief both eyes' sample data is stored, summary follows LEFT
		% ---------------------------------------------------------------
		function testBinocularSampleData(testCase)
			eA = testCase.makeAnalysis('both');
			eA.parseSimple;
			t = eA.trials(1);
			verifyNotEqual(testCase, t.gxL(1), t.gxR(1), 'eyes differ');
			verifyEqual(testCase, t.gx, t.gxL, 'summary gx is the left eye');
			verifyEqual(testCase, t.gy, t.gyL, 'summary gy is the left eye');
			verifyEqual(testCase, t.pa, t.paL, 'summary pa is the left eye');
			verifyEqual(testCase, length(t.gxL), length(t.times), 'per eye length');
			verifyEqual(testCase, length(t.gxR), length(t.times), 'per eye length');
		end

		% ---------------------------------------------------------------
		%> @brief plotting both eyes and the ROI path must not error
		% ---------------------------------------------------------------
		function testPlotBinocular(testCase)
			assumeTrue(testCase, ~isempty(getenv('DISPLAY')) || ispc || ismac, ...
				'Creating figures needs a display');
			eA = testCase.makeAnalysis('both');
			eA.parseSimple;
			eA.plotRaw;
			eA.plot;
			close all force;
			eA.ROI = [0 0 5];
			eA.parseROI;
			verifyTrue(testCase, isfield(eA.ROIInfo,'enteredROIR'), 'right eye ROI stored');
			verifyEqual(testCase, sum([eA.ROIInfo.enteredROI]), sum([eA.ROIInfo.enteredROIR]), ...
				'both eyes judged the same for a centred ROI');
			close all force;
		end

		% ---------------------------------------------------------------
		%> @brief requesting RIGHT on a binocular file analyses the right eye
		% ---------------------------------------------------------------
		function testBinocularRightRequest(testCase)
			eA = testCase.makeAnalysis('both','eyeUsed',1);
			verifyEqual(testCase, eA.eyeUsedResolved, 1, 'right eye selected');
			eA.parseSimple;
			t = eA.trials(1);
			verifyEqual(testCase, t.gx, t.gxR, 'summary gx is the right eye');
			verifyEqual(testCase, numel(t.fixations), 2, 'right eye fixations');
			verifyEqual(testCase, numel(t.fixationsL), 2, 'left eye still parsed');
		end

		% ---------------------------------------------------------------
		%> @brief requesting LEFT on a right-only file falls back to RIGHT
		% ---------------------------------------------------------------
		function testMonocularFallback(testCase)
			eA = eyelinkAnalysis('file','synthetic.edf','dir',tempdir,'eyeUsed',0);
			raw = EyelinkAnalysisTest.syntheticEDF('right');
			verifyWarning(testCase, @() eA.setRaw(raw), 'eyelinkAnalysis:eyeUnavailable');
			verifyEqual(testCase, eA.eyeUsedResolved, 1, 'fell back to right');
			eA.parseSimple;
			verifyEqual(testCase, numel(eA.trials(1).fixations), 2);
			verifyEmpty(testCase, eA.trials(1).fixationsL, 'no left events');
		end

		% ---------------------------------------------------------------
		%> @brief a right-only EDF stores the right eye as the summary
		% ---------------------------------------------------------------
		function testMonocularRightSampleData(testCase)
			eA = testCase.makeAnalysis('right');
			eA.parseSimple;
			t = eA.trials(1);
			verifyEqual(testCase, t.gx, t.gxR, 'summary gx is the right eye');
			verifyTrue(testCase, all(t.gxL < -30000), 'left eye is MISSING_DATA');
		end

		% ---------------------------------------------------------------
		%> @brief pupil conversion must not make MISSING_DATA complex
		% ---------------------------------------------------------------
		function testPupilConversionMissingData(testCase)
			eA = testCase.makeAnalysis('right');
			eA.useDiameter = {true, 9250, 8};
			eA.convertPupil;
			pa = eA.raw.FSAMPLE.pa;
			verifyFalse(testCase, any(~isreal(pa(:))), 'no complex pupil values');
			verifyEqual(testCase, pa(1,1), -32768, 'left eye MISSING_DATA untouched');
			verifyGreaterThan(testCase, pa(2,1), 0, 'right eye converted');
		end

		% ---------------------------------------------------------------
		%> @brief invalid eyeUsed is rejected and mapped to BINOCULAR
		% ---------------------------------------------------------------
		function testInvalidEyeUsed(testCase)
			eA = eyelinkAnalysis('file','synthetic.edf','dir',tempdir,'eyeUsed',7);
			verifyWarning(testCase, @() eA.setRaw(EyelinkAnalysisTest.syntheticEDF('both')), ...
				'eyelinkAnalysis:eyeSelector');
			verifyEqual(testCase, eA.eyeUsed, 2, 'reset to BINOCULAR');
		end

		% ---------------------------------------------------------------
		%> @brief setRaw validates its input
		% ---------------------------------------------------------------
		function testSetRawValidation(testCase)
			eA = eyelinkAnalysis('file','synthetic.edf','dir',tempdir);
			verifyWarning(testCase, @() eA.setRaw(struct('a',1)), 'eyelinkAnalysis:setRaw');
			verifyEmpty(testCase, eA.raw, 'raw unchanged after invalid input');
		end

		% ---------------------------------------------------------------
		%> @brief full parse including microsaccades (needs NH2010 toolbox)
		% ---------------------------------------------------------------
		function testMicrosaccadesBinocular(testCase)
			assumeTrue(testCase, ~isempty(which('runNH2010Classification')), ...
				'NystromHolmqvist2010 toolbox must be on the path');
			eA = testCase.makeAnalysis('both');
			eA.parse;
			t = eA.trials(1);
			verifyTrue(testCase, isfield(t,'msaccL'), 'msaccL present');
			verifyTrue(testCase, isfield(t,'msaccR'), 'msaccR present');
			verifyTrue(testCase, isfield(t,'monocularL'), 'monocularL present');
			verifyTrue(testCase, isfield(t,'monocularR'), 'monocularR present');
			verifyTrue(testCase, isfield(t,'dataL'), 'dataL present');
			verifyTrue(testCase, isfield(t,'dataR'), 'dataR present');
			verifyEqual(testCase, numel(eA.trials(1).radiusL), 2, 'left velocity radius');
			verifyEqual(testCase, numel(eA.trials(1).radiusR), 2, 'right velocity radius');
		end

		% ---------------------------------------------------------------
		%> @brief full parse of a monocular right file
		% ---------------------------------------------------------------
		function testMicrosaccadesMonocular(testCase)
			assumeTrue(testCase, ~isempty(which('runNH2010Classification')), ...
				'NystromHolmqvist2010 toolbox must be on the path');
			eA = testCase.makeAnalysis('right');
			eA.parse;
			t = eA.trials(1);
			verifyTrue(testCase, isfield(t,'msaccR'), 'msaccR present');
			verifyEmpty(testCase, t.msaccL, 'no left eye microsaccades');
		end

		% ===============================================================
		%> @brief tests driven by the bundled real EDF fixture
		%>
		%> tests/fixtures/eyelink/monocularLeft500hz.edf is a real
		%> EyeLink II recording (500 Hz, 24 blocks, 22 Opticka trials)
		%> that only saved the LEFT eye — it exercises the edfmex load
		%> path and the "BINOCULAR requested, one eye recorded" fallback
		%> with genuine tracker data.
		% ===============================================================

		% ---------------------------------------------------------------
		%> @brief the fixture loads and is detected as left eye only
		% ---------------------------------------------------------------
		function testFixtureEDFLoads(testCase)
			[dir, file] = testCase.fixture('monocularLeft500hz.edf');
			eA = eyelinkAnalysis('file',file,'dir',dir);
			eA.load;
			verifyEqual(testCase, eA.eyeAvailable, eyelinkAnalysis.EYES.LEFT, ...
				'RECORDINGS.eye = 1 (left) for this file');
			verifyEqual(testCase, eA.eyeUsedResolved, eyelinkAnalysis.EYES.LEFT, ...
				'a BINOCULAR request resolves to the only recorded eye');
			verifyEqual(testCase, eA.sampleRate, 500, 'tracker sample rate');
			verifyEqual(testCase, numel(eA.raw.RECORDINGS), 48, '24 start/stop pairs');
			verifyEqual(testCase, numel(eA.raw.FSAMPLE.time), 26395, 'samples in file');
			verifyTrue(testCase, all(eA.raw.FSAMPLE.gx(2,:) == eA.MISSING_DATA_VALUE), ...
				'right eye is MISSING_DATA throughout');
			verifyEqual(testCase, unique(double([eA.raw.FEVENT.eye])), 0, ...
				'every event belongs to the left eye');
		end

		% ---------------------------------------------------------------
		%> @brief parsing the fixture yields left-eye trials only
		% ---------------------------------------------------------------
		function testFixtureEDFParse(testCase)
			[dir, file] = testCase.fixture('monocularLeft500hz.edf');
			eA = eyelinkAnalysis('file',file,'dir',dir);
			eA.load; eA.parseSimple;
			verifyGreaterThan(testCase, numel(eA.trials), 10, ...
				'Opticka TRIALID trials found');
			t = eA.trials(1);
			verifyGreaterThan(testCase, numel(t.gx), 100, 'trial has samples');
			verifyTrue(testCase, all(t.gxR < -30000), 'right eye missing in the trial');
			verifyEmpty(testCase, t.fixationsR, 'no right-eye fixations');
			verifyGreaterThan(testCase, numel(t.fixations), 0, ...
				'left-eye fixations parsed');
		end

		% ---------------------------------------------------------------
		%> @brief asking for the right eye warns and uses the left one
		% ---------------------------------------------------------------
		function testFixtureEDFRightRequestFallsBack(testCase)
			[dir, file] = testCase.fixture('monocularLeft500hz.edf');
			eA = eyelinkAnalysis('file',file,'dir',dir, ...
				'eyeUsed',eyelinkAnalysis.EYES.RIGHT);
			verifyWarning(testCase, @() eA.load, 'eyelinkAnalysis:eyeUnavailable');
			verifyEqual(testCase, eA.eyeUsedResolved, eyelinkAnalysis.EYES.LEFT, ...
				'fell back to the recorded left eye');
		end

		% ---------------------------------------------------------------
		%> @brief a long file name is loaded through a short temp copy
		%>
		%> edfmex aborts MATLAB ("stack smashing detected") when the
		%> name it is handed is long, so load() copies such files to a
		%> short temporary name first. This test never passes the long
		%> path to the mex, it only exercises that fallback.
		% ---------------------------------------------------------------
		function testLongFilenameGuard(testCase)
			[srcDir, srcFile] = testCase.fixture('monocularLeft500hz.edf');
			tmpDir = tempname;
			mkdir(tmpDir);
			testCase.addTeardown(@() rmdir(tmpDir,'s'));
			longName = [repmat('longpathname_',1,8) 'fixture.edf'];
			verifyGreaterThan(testCase, numel(longName), 90, 'name is long');
			verifyTrue(testCase, copyfile(fullfile(srcDir,srcFile), ...
				fullfile(tmpDir,longName)), 'copied fixture');
			eA = eyelinkAnalysis('file',longName,'dir',tmpDir);
			eA.load;
			verifyEqual(testCase, numel(eA.raw.FSAMPLE.time), 26395, ...
				'all samples loaded through the temp copy');
			verifyEqual(testCase, eA.raw.FILENAME, longName, ...
				'the real file name is kept in the structure');
			verifyEqual(testCase, eA.eyeAvailable, eyelinkAnalysis.EYES.LEFT);
		end

		% ===============================================================
		%> @brief binocular fixture: tests/fixtures/eyelink/binocular500hz.edf
		%>
		%> A real 500 Hz recording where the tracker saved both eyes
		%> (RECORDINGS.eye = 3, 11 blocks, 4 trials) and, unlike the
		%> monocular fixture, contains one ENDFIX/ENDSACC per eye. About
		%> half its samples have no gaze at all — the API returns ~1e8
		%> for those rather than MISSING_DATA, which is why load()
		%> normalises them.
		% ===============================================================

		% ---------------------------------------------------------------
		%> @brief both eyes are detected and carry samples
		% ---------------------------------------------------------------
		function testBinocularFixtureLoads(testCase)
			[dir, file] = testCase.fixture('binocular500hz.edf');
			eA = eyelinkAnalysis('file',file,'dir',dir);
			eA.load;
			verifyEqual(testCase, eA.eyeAvailable, eyelinkAnalysis.EYES.BINOCULAR, ...
				'RECORDINGS.eye = 3 (BOTH) for this file');
			verifyEqual(testCase, eA.eyeUsedResolved, eyelinkAnalysis.EYES.BINOCULAR);
			verifyEqual(testCase, eA.sampleRate, 500, 'tracker sample rate');
			verifyEqual(testCase, numel(eA.raw.FSAMPLE.time), 7237, 'samples in file');
			verifyEqual(testCase, numel(eA.raw.RECORDINGS), 22, '11 start/stop pairs');
			%> each eye has real samples, and each also drops out
			for e = [1 2]
				valid = eA.raw.FSAMPLE.gx(e,:) ~= eA.MISSING_DATA_VALUE;
				verifyGreaterThan(testCase, mean(valid), 0.4, ...
					sprintf('eye %d has samples', e));
				verifyLessThan(testCase, mean(valid), 0.95, ...
					sprintf('eye %d also has dropouts', e));
			end
			%> the recording mode was written into the EDF
			msgs = {eA.raw.FEVENT([eA.raw.FEVENT.type] == 24).message};
			verifyTrue(testCase, any(contains(msgs,'EYE_USED 2 BINOCULAR')), ...
				'EYE_USED message records the eye mode');
			%> events belong to both eyes
			eyes = double([eA.raw.FEVENT.eye]);
			verifyTrue(testCase, any(eyes == 0) && any(eyes == 1), ...
				'fixation/saccade events for left and right');
		end

		% ---------------------------------------------------------------
		%> @brief parsing keeps the eyes separate and in range
		% ---------------------------------------------------------------
		function testBinocularFixtureParse(testCase)
			[dir, file] = testCase.fixture('binocular500hz.edf');
			eA = eyelinkAnalysis('file',file,'dir',dir);
			eA.load; eA.parseSimple;
			verifyGreaterThan(testCase, numel(eA.trials), 2, 'trials parsed');
			hasL = false; hasR = false; hasBoth = false;
			for i = 1:numel(eA.trials)
				t = eA.trials(i);
				%> the 1e8 no-data sentinel must not reach trial data
				verifyLessThan(testCase, max(abs(t.gxL)), 1e6, 'left gaze in range');
				verifyLessThan(testCase, max(abs(t.gxR)), 1e6, 'right gaze in range');
				hasL = hasL || ~isempty(t.fixationsL);
				hasR = hasR || ~isempty(t.fixationsR);
				hasBoth = hasBoth || (~isempty(t.fixationsL) && ~isempty(t.fixationsR));
			end
			verifyTrue(testCase, hasL, 'left-eye fixations parsed');
			verifyTrue(testCase, hasR, 'right-eye fixations parsed');
			verifyTrue(testCase, hasBoth, 'the same trial has both eyes');
			%> the summary fields follow the primary (left) eye
			t = eA.trials(2);
			verifyEqual(testCase, t.gx, t.gxL, 'summary gx is the left eye');
			verifyEqual(testCase, t.pa, t.paL, 'summary pa is the left eye');
		end

		% ---------------------------------------------------------------
		%> @brief asking for the right eye of a binocular file works
		% ---------------------------------------------------------------
		function testBinocularFixtureRightEye(testCase)
			[dir, file] = testCase.fixture('binocular500hz.edf');
			eA = eyelinkAnalysis('file',file,'dir',dir, ...
				'eyeUsed',eyelinkAnalysis.EYES.RIGHT);
			eA.load; eA.parseSimple;
			verifyEqual(testCase, eA.eyeUsedResolved, eyelinkAnalysis.EYES.RIGHT);
			t = eA.trials(2);
			verifyEqual(testCase, t.gx, t.gxR, 'summary gx is the right eye');
			verifyEqual(testCase, t.pa, t.paR, 'summary pa is the right eye');
			%> both eyes stay parsed: only the summary follows eyeUsed
			verifyEqual(testCase, t.fixations, t.fixationsR, ...
				'summary fixations follow the right eye');
			verifyNotEmpty(testCase, t.fixationsR, 'right events are used');
			verifyNotEmpty(testCase, t.fixationsL, 'left events are still stored');
		end

		% ---------------------------------------------------------------
		%> @brief the API's 1e8 no-data sentinel becomes MISSING_DATA
		% ---------------------------------------------------------------
		function testNoDataSentinelNormalised(testCase)
			[dir, file] = testCase.fixture('binocular500hz.edf');
			eA = eyelinkAnalysis('file',file,'dir',dir);
			eA.load;
			g = double(eA.raw.FSAMPLE.gx);
			verifyFalse(testCase, any(abs(g(:)) > 1e6), ...
				'no 1e8 sentinel survives load');
			verifyGreaterThan(testCase, sum(g(1,:) == eA.MISSING_DATA_VALUE), 100, ...
				'missing gaze becomes MISSING_DATA');
			pupil = double(eA.raw.FSAMPLE.pa);
			verifyTrue(testCase, all(pupil(:) >= 0), 'no negative pupil');
		end

		% ---------------------------------------------------------------
		%> @brief optionally parse a real EDF from OPTICKA_EYELINK_EDF
		%>
		%> The bundled fixture is monocular left; point this environment
		%> variable at a BINOCULAR EDF to check both-eye parsing on real
		%> data.
		% ---------------------------------------------------------------
		function testRealEDFIfAvailable(testCase)
			%> the bundled binocular fixture by default; OPTICKA_EYELINK_EDF
			%> can point at another real EDF (e.g. one from a new tracker)
			assumeTrue(testCase, testCase.edfmexLoadable(), ...
				'edfmex cannot load (EyeLink EDF API library missing)');
			env = getenv('OPTICKA_EYELINK_EDF');
			if ~isempty(env) && exist(env,'file') == 2
				dir = fileparts(env);
				[~, n, e] = fileparts(env);
				file = [n e];
			else
				[dir, file] = testCase.fixture('binocular500hz.edf');
			end
			eA = eyelinkAnalysis('file',file,'dir',dir);
			eA.load;
			eA.parseSimple;
			verifyGreaterThan(testCase, numel(eA.trials), 0, 'trials parsed');
			verifyGreaterThanOrEqual(testCase, eA.eyeAvailable, 0, 'eyes detected');
			if eA.eyeAvailable == eyelinkAnalysis.EYES.BINOCULAR
				verifyEqual(testCase, eA.eyeUsedResolved, eyelinkAnalysis.EYES.BINOCULAR);
			end
		end
	end

	% ===================================================================
	methods (Access = private)
		% ---------------------------------------------------------------
		%> @brief construct an analysis object primed with synthetic data
		% ---------------------------------------------------------------
		function eA = makeAnalysis(testCase, eyeMode, varargin)
			eA = eyelinkAnalysis('file','synthetic.edf','dir',tempdir,varargin{:});
			eA.setRaw(EyelinkAnalysisTest.syntheticEDF(eyeMode));
		end

		% ---------------------------------------------------------------
		%> @brief locate a bundled EDF fixture
		%>
		%> @param name file name inside tests/fixtures/eyelink
		%> @return dir folder containing the fixture, file its name
		% ---------------------------------------------------------------
		function [dir, file] = fixture(testCase, name)
			%> edfmex links against the EyeLink EDF API shared library
			%> (libedfapi), which a plain CI runner does not have: reading a
			%> real EDF there fails at mex load time. Skip rather than fail —
			%> everything else in this class runs from injected structures.
			assumeTrue(testCase, testCase.edfmexLoadable(), ...
				'edfmex cannot load (EyeLink EDF API library missing)');
			here = fileparts(mfilename('fullpath'));
			if isempty(here) || exist(fullfile(here,'EyelinkAnalysisTest.m'),'file') ~= 2
				here = fileparts(which('EyelinkAnalysisTest'));
			end
			dir = fullfile(here,'fixtures','eyelink');
			file = name;
			assumeTrue(testCase, exist(fullfile(dir,file),'file') == 2, ...
				sprintf('EDF fixture %s is missing', name));
		end

		% ---------------------------------------------------------------
		%> @brief true when the edfmex mex can actually be loaded
		%>
		%> edfmex is a mex file, so MATLAB loads the shared library before
		%> it looks at the arguments; calling it on a non-existent file is
		%> therefore a cheap way to test whether libedfapi is present. Only
		%> load-time errors mean "not available" — any other error proves
		%> the mex itself loaded. The answer is cached: a mex cannot appear
		%> mid-run.
		% ---------------------------------------------------------------
		function tf = edfmexLoadable(~)
			persistent cached
			if isempty(cached)
				cached = false;
				if exist('edfmex') == 3 %> 3 = MEX-file
					cached = true;
					try
						edfmex([tempname '.edf']);
					catch ME
						cached = ~any(strcmp(ME.identifier, { ...
							'MATLAB:mex:ErrInvalidMEXFile', ...
							'MATLAB:invalidMEXFile', ...
							'MATLAB:UndefinedFunction'}));
					end
				end
			end
			tf = cached;
		end
	end

	methods (Static)
		% ---------------------------------------------------------------
		%> @brief build an EDF-shaped structure like the one edfmex returns
		%>
		%> @param eyeMode 'left', 'right' or 'both'
		%> @return raw structure with FSAMPLE, FEVENT, RECORDINGS, HEADER
		% ---------------------------------------------------------------
		function raw = syntheticEDF(eyeMode)
			sr = 500;
			n = 5 * sr; %> 5 seconds at 500 Hz
			raw.FSAMPLE.time = int32(1000000 + (0:n-1) * (1000/sr));
			t = linspace(0,5,n);
			%> smooth drift, right eye 10 px right and 4 px below the left
			gxL = 960 + 300 * sin(2*pi*0.25*t);
			gyL = 540 + 100 * sin(2*pi*0.5*t);
			gxR = gxL + 10;
			gyR = gyL + 4;
			gx = zeros(2,n); gy = zeros(2,n); pa = zeros(2,n);
			switch eyeMode
				case 'both'
					gx(1,:) = gxL; gy(1,:) = gyL; pa(1,:) = 1000 + 20*sin(t);
					gx(2,:) = gxR; gy(2,:) = gyR; pa(2,:) = 1100 + 20*sin(t);
					recEye = 3;
				case 'right'
					gx(1,:) = -32768; gy(1,:) = -32768; pa(1,:) = -32768;
					gx(2,:) = gxR; gy(2,:) = gyR; pa(2,:) = 1100 + 20*sin(t);
					recEye = 2;
				otherwise %> 'left'
					gx(1,:) = gxL; gy(1,:) = gyL; pa(1,:) = 1000 + 20*sin(t);
					gx(2,:) = -32768; gy(2,:) = -32768; pa(2,:) = -32768;
					recEye = 1;
			end
			raw.FSAMPLE.gx = gx; raw.FSAMPLE.gy = gy; raw.FSAMPLE.pa = pa;
			raw.FSAMPLE.hx = zeros(2,n); raw.FSAMPLE.hy = zeros(2,n);
			raw.RECORDINGS(1).eye = recEye;      %> 1=LEFT 2=RIGHT 3=BOTH
			raw.RECORDINGS(1).state = 1;         %> START
			raw.RECORDINGS(1).sample_rate = sr;
			raw.HEADER = 'synthetic EDF for EyelinkAnalysisTest';
			raw.FILENAME = 'synthetic.edf';

			%> events: two trials, one fixation + saccade + fixation per eye
			ev = {};
			ev{end+1} = msg(1000000, 'DISPLAY_COORDS 0 0 1919 1079');
			ev{end+1} = msg(1000005, 'EYE_USED 2 BINOCULAR');
			for tr = 1:2
				base = 1000010 + (tr-1)*2000;
				ev{end+1} = msg(base, sprintf('TRIALID %d',100+tr));
				ev{end+1} = startEvt(15, base+5, 0);   %> STARTSAMPLES
				ev{end+1} = msg(base+20, 'END_FIX');
				if strcmp(eyeMode,'both')
					eyes = [0 1];
				elseif strcmp(eyeMode,'right')
					eyes = 1;
				else
					eyes = 0;
				end
				for e = eyes
					%> fixation then saccade then fixation
					ev{end+1} = startEvt(7, base+30, e);
					ev{end+1} = endEvt(8, base+200, base+400, ...
						900,500,920,520,910,510, e);
					ev{end+1} = startEvt(5, base+420, e);
					ev{end+1} = endEvt(6, base+600, base+900, ...
						1100,500,1200,540,1150,520, e);
					ev{end+1} = startEvt(7, base+950, e);
					ev{end+1} = endEvt(8, base+1000, base+1400, ...
						1200,540,1200,540,1200,540, e);
				end
				ev{end+1} = startEvt(16, base+1500, 0);  %> ENDSAMPLES
				ev{end+1} = msg(base+1510, 'END_RT');
				ev{end+1} = msg(base+1520, 'TRIAL_RESULT 1');
			end
			raw.FEVENT = [ev{:}];

			function m = msg(st, text)
				m = baseEvent(24, st, 0, 0,0,0,0,0,0, 0);
				m.message = text;
				m.codestring = 'MESSAGEEVENT';
			end
			function m = startEvt(type, st, eye)
				m = baseEvent(type, st, 0, 0,0,0,0,0,0, eye);
			end
			function m = endEvt(type, st, en, gstx, gsty, genx, geny, gavx, gavy, eye)
				m = baseEvent(type, st, en, gstx, gsty, genx, geny, gavx, gavy, eye);
			end
			function m = baseEvent(type, st, en, gstx, gsty, genx, geny, gavx, gavy, eye)
				m.time = int32(st);
				m.type = int16(type);
				m.read = int16(0);
				m.sttime = int32(st);
				m.entime = int32(en);
				m.gstx = gstx; m.gsty = gsty;
				m.genx = genx; m.geny = geny;
				m.gavx = gavx; m.gavy = gavy;
				m.eye = int16(eye);
				m.message = '';
				m.codestring = EyelinkAnalysisTest.eventName(type);
			end
		end

		% ---------------------------------------------------------------
		%> @brief construct an analysis object from an existing raw struct
		% ---------------------------------------------------------------
		function eA = fromRaw(raw)
			eA = eyelinkAnalysis('file','synthetic.edf','dir',tempdir);
			eA.setRaw(raw);
		end

		% ---------------------------------------------------------------
		%> @brief FEVENT codestring for an event type
		% ---------------------------------------------------------------
		function name = eventName(type)
			switch type
				case 24; name = 'MESSAGEEVENT';
				case 15; name = 'STARTSAMPLES';
				case 16; name = 'ENDSAMPLES';
				case 7;  name = 'STARTFIX';
				case 8;  name = 'ENDFIX';
				case 5;  name = 'STARTSACC';
				case 6;  name = 'ENDSACC';
				case 3;  name = 'STARTBLINK';
				case 4;  name = 'ENDBLINK';
				otherwise; name = 'OTHER';
			end
		end
	end
end

