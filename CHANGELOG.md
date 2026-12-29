# Changelog

> [!NOTE]
> Changes which may affect your use of Opticka will be detailed here, starting with V2.16.x

## V3.00.01

### New Features

* **LabStreamingLayer (`LSLManager`)** — new `communication/LSLManager.m`
  wrapping the [liblsl-Matlab](https://github.com/labstreaminglayer/liblsl-Matlab)
  toolbox. It checks the dependency in its constructor (error with install
  instructions when missing), provides outlet/inlet management, stream
  discovery, timestamped sample/chunk pushing, receiver-style buffered
  recording (`peekN`/`consumeN` and time ranges with local-time correction),
  a TittaLSL-compatible 37-channel `Gaze` outlet for other eye trackers, and
  the Opticka strobe IO contract (`strobe.device = 'lsl'` in
  `runExperiment`). It detects TittaLSL on the path and shares its bundled
  liblsl through a temp bin shim so both toolboxes use one library instance
  instead of loading two copies into the MATLAB process.
  `addOptickaToPath` adds a sibling `liblsl-Matlab` folder (root and `bin/`)
  automatically; `tests/LSLManagerTest.m` covers the class, and
  `tests/LSLManagerLabRecorderTest.m` records its outlets with a live
  LabRecorderCLI (remote control over TCP, then verifies the XDF file);
  the recording test runs for ~5 s and covers Markers (explicit markers
  plus strobed words via `sendStrobe`, `prepareStrobe`/`triggerStrobe` and
  `sendTTL`), 3-channel EEG, 37-channel Gaze and a `cf_string` Text stream
  with timestamped messages; setting `LABRECORDER_RCS_PORT` switches the
  suite to attach mode and drives an already-running LabRecorder GUI/CLI
  over RCS instead of spawning a new CLI (if that port is unreachable the
  suite warns and falls back to spawning LabRecorderCLI; it self-skips when
  no CLI is available); the suite is tagged `labrecorder` (excluded from
  CI).
* **Dichoptic SSVEP task** (`CoreProtocols/Dichoptic_SSVEP.m` + `.mat`,
  `CoreProtocols/Dichoptic_SSVEP_UserFunctions.m`) — stereo-mode SSVEP protocol
  that draws a separate grating for each eye through the left/right draw
  buffers (`switchChannel(0)`/`switchChannel(1)`), with a fixation cross in
  both eyes, so the two eyes can be driven with independent direction and
  contrast. Its user functions assert `sM.stereoMode > 0` in `initialSetup`;
  the task does not use an eyetracker.
* **Binocular eye tracking and analysis** — `eyelinkManager` and
  `eyelinkAnalysis` now handle all three EyeLink eye identifiers end to end
  (`LEFT_EYE` 0, `RIGHT_EYE` 1, `BINOCULAR` 2), declared as class constants so
  no code carries bare literals. `eyelinkManager.calibration.eyeUsed` accepts
  `0`/`1`/`2` or `'left'`/`'right'`/`'both'`, is normalised on assignment, and
  configures the tracker (`active_eye` for monocular, `binocular_enabled` for
  binocular, with a fallback for older firmware) before the EDF is opened; the
  mode is annotated in the file as `EYE_USED <n> <NAME>`. `getSample` fills
  `xLeft`/`xRight`, `yLeft`/`yRight`, `pupilLeft`/`pupilRight`,
  `isBlinkLeft`/`isBlinkRight` and reports `eyeAvailable`, while `x`/`y`/`pupil`
  follow the left eye and fall back to the right eye during a monocular blink
  so fixation control does not spuriously fail. `eyelinkAnalysis` gained
  `eyeUsed` (default `BINOCULAR`) with `eyeAvailable`/`eyeUsedResolved`, reads
  the recorded eye(s) from `RECORDINGS.eye` (1/2/3 encoding) or the `EYE_USED`
  message, stores both eyes' samples (`gxL/gxR`, `gyL/gyR`, `paL/paR`, …) and
  demultiplexes the per-eye `ENDFIX`/`ENDSACC` events into
  `fixationsL`/`fixationsR` and `saccadesL`/`saccadesR`; the summary fields
  (`gx`, `gy`, `fixations`, `saccades`) follow a single primary eye so existing
  analysis code keeps working. Microsaccade detection runs all three modes,
  pooling binocular events with the previously unused `binsacc`/`saccpar`
  helpers (adding per-event delay, duration and vergence angle). New
  `eyelinkAnalysis.setRaw()` injects an `edfmex`-shaped structure for cached
  data and tests; see `tests/EyelinkAnalysisTest.m`.
* **Hierarchical state machines** — nested states, with the active configuration
  held as a stack `[root..leaf]`: WITHIN functions run for every ancestor
  root→leaf each tick, TRANSITION is evaluated leaf→root (the first non-empty
  return wins), external transitions exit/enter to the lowest common ancestor,
  and `local:<name>` keeps the firing state active. `stateMachineTree` stores the
  states as a tree of `stateNode` handles, so a parent may appear after its
  children in the StateInfo table, nesting is N-level deep, and a child with an
  empty `next` or `HED` inherits the parent's. Select it with
  `runExperiment.stateMachineClass` (`'stateMachine'` by default, or
  `'stateMachineHSM'` / `'stateMachineTree'` — the former only with `tests/` on
  the path) before `runTask`; flat StateInfo files run unchanged.
  `stateMachineHSM` (Option 1: struct array + `parent` field) now lives in
  `tests/stateMachineHSM.m` as the reference for the equivalence and benchmark
  tests. See `CoreProtocols/HSMTestStateInfo.m`.
* **Lissajous paths** (`stimuli/lissajousPath.m`) — per-frame positions along a
  Lissajous figure, where `a`:`b` sets the classic 1:1, 1:2, 2:3 … shapes,
  `delta` the phase (0 = line, π/2 = ellipse/circle) and `size` the
  peak-to-peak extent in degrees over `nPeriods`. The curve is resampled at
  constant arc length, so `speed` is the true tangential velocity in °/s
  regardless of local curvature. `setup()` accepts a `screenManager` or a plain
  struct with `fps` (and `ppd`), so paths can be generated offline for analysis
  and tests; `step(p, stim)` advances the path and moves a stimulus.
* **Animation managers on any stimulus** — `baseStimulus` gained a transient
  `animator` property plus `syncAnimator`, `applyAnimator` and `rewindAnimator`,
  so `animate()` steps an `animationManager` and copies its `x`/`y` (degrees)
  into the stimulus, rotating it to the path tangent when `orientToPath` is
  true. `animationManager` gained `type = 'lissajous'` (no physics) alongside
  the rigid-body mode, configured through `a.lissajous.*`.
* **Smooth pursuit protocol** (`CoreProtocols/SmoothPursuit.m` + `.mat`) — the
  subject fixates, then a target traverses a Lissajous path for ~10 s while the
  fixation window follows it every frame (radius ~4°); a trial is correct when
  the eye stays inside the moving window for `tS.pursuitHoldTime`. Needs the new
  `eyetrackerCore.moveFixationWindow(x,y)`, which moves only the window centre
  and preserves `fixStartTime`, `fixLength` and `fixBuffer` —
  `updateFixationValues` cannot be called per frame because it resets the hold
  timer.
* **All PTB stereo modes** — `screenManager.stereoMode` is now validated
  (integer 0–12) and passed straight to PTB, instead of warning and falling back
  to mono for anything outside the anaglyph modes 6–9. Quad-buffered (1),
  frame-doubling (2/3), split-screen (4/5), multi-window (10),
  frame-sequential (11) and custom-pipeline (12) all work, and the anaglyph
  gains are only touched for modes 6–9. The Opticka GUI now forwards its
  stereo-mode control (`OKStereoMode`) to `screenManager.stereoMode`. In
  stereo, `winRect` and `xCenter` come
  from `Screen('Rect',win)` — the per-eye viewport — which is what
  split-screen/haploscope layouts need, since PTB reports the half-width rect
  rather than the physical window.
* **`annulusStimulus`** — new stimulus class drawing a ring with PTB
  `FrameOval`: `size` is the outer diameter in degrees and `lineWidth` grows
  inwards, so the outline is smooth and the outer edge stays exact. Works as a
  normal stimulus, including dichoptic use.
* **`tools/PEPTest.m`** — dichoptic test tool with two modes. *Align*: an
  annulus in one eye and a cross in the other, moved with the arrow keys
  (discrete step, hold-to-move, shift for fine control), returning the offset in
  degrees plus a move log. *Grating*: one `gratingStimulus` per eye with the
  same or different orientation, exposing sf, tf, contrast, phase, size, type,
  mask and sigma (`gratingArgs` passes anything else through); the arrows move
  both eyes together or a single eye (`gratingMove`) and `startOffset` pre-sets
  a dichoptic offset to be nulled. `showBorder` (on by default) frames each
  eye's viewport red (draw buffer 0) and green (draw buffer 1), `borderWidth` in
  degrees, with an inset double frame in the mono debug view.
* **Counterbalancing in `taskSequence`** — `taskSequence.carryoverCounterbalance`
  and `taskSequence.assessCounterbalancing`, with the `eulerPathKandel`,
  `arborescenceKandel`, `nTuplesBrooks` and `removeSelfAdjacenciesBrooks`
  helpers, implement Brooks/Kandel serial-order counterbalancing.
  `tools/carryoverCounterbalance.m` and `tools/assessCounterbalancing.m` are now
  compatibility wrappers. For academic use cite: Brooks, J.L. (2012).
  Counterbalancing for serial order carryover effects in experimental condition
  orders. *Psychological Methods*.
* **alyxGUI uploads** — the Alyx panel now uploads a session's data to
  Alyx/MinIO and patches the session JSON from the saved data, so a session can
  be uploaded from the GUI rather than only with `tools/alyxUploader.m`.
  `alyxUploader` now handles sessions with no `labName` and sets QC to FAIL when
  only a MATLAB diary file exists.

### Improvements

* **imageStimulus** — indexed and compressed PNGs now load correctly: the
  `imread` colour map is applied with `ind2rgb` and the alpha channel is forced
  to `uint8`. `precision` added to `ignoreProperties`.
* **menuN** — rewritten as a `uifigure` + `uigridlayout` dialog, so the buttons
  reflow with the figure instead of sitting at fixed positions.
* **screenManager** — typed property validation throughout (integer
  `stereoMode` 0–12, integer `timestampingMode`, `movieSettings struct`, …),
  `drawScreenCenter(size)` now accepts a radius, and the stereo-mode
  documentation is inline rather than one long comment line.
* **arduinoManager** — when `IOPort` cannot open the port, the warning now
  points at `~/.Psychtoolbox` Display++ configuration files that can claim it.
* **addOptickaToPath** — now adds an explicit whitelist of code folders rather
  than `genpath` plus a blacklist, so `help/`, `docs/`, the Java sources under
  `stimuli/lib`, `tests/` and `ci/` never reach the search path. Add a new code
  folder to `pathFolders` in `addOptickaToPath.m` or its functions will not be
  found (`runOptickaTests` still asks you to `addpath('tests')`).
* **stateMachine function caching** — `update()` now uses cached
  `withinFcn`/`transitionFcn` cells (`stackWithinFcns`, `stackTransFcns`,
  `stackLen`) populated on state entry/stack change instead of copying the
  current state struct and reading its fields every tick; transition names
  skip `strtok` unless whitespace is present and within-state handles are
  called directly rather than through `feval`. Applies to the flat machine and
  both hierarchical variants. `eyetrackerCore`/`pupilCoreManager` also append
  the dummy/raw gaze traces incrementally instead of copying the whole history
  each sample.
* **Opticka UI startup and protocol loading** — preference I/O is batched, the
  constructor skips a redundant `addOptickaToPath`, the splash frame is hidden
  before disposal (avoiding a 6–12 s AWT stall) and `runExperiment.initialise`
  no longer calls `rendererinfo()` (cold cost ~8 s). Protocol loading removes
  the blocking `drawnow`, caches stimulus property Doxygen parsing per class,
  caches formatted variable values in `taskSequence.buildTable`, avoids
  throwaway `metaStimulus`/`taskSequence` objects and caches font discovery
  (`listfonts` ~40 ms/object) plus static path roots in `optickaCore`.
  Measured on fresh Xvfb R2026b: UI open/close 32.5/12.8/12.2 s →
  10.4/2.6/2.3 s; ColourGrating protocol load 22.5 s → 2.3 s cold
  (2.75 → 1.27 s warm), other protocols 3.1–5.8 → 0.9–1.2 s; protocol object
  reconstruction 0.60 → 0.29 s warm median.
* **animationManager many-body performance** — body sync writes the draw
  fields directly with a cached degree→pixel transform instead of calling
  `updateXY()` per body (50 balls: 12.1 → 5.2 ms/frame, 33 → 77 fps), a new
  `stimuli/lib/opticka-physics.jar` (`src/opticka/PhysicsSync.java`, built by
  `build-physics-jar.sh`) reads all tracked bodies in one JNI call, and
  `metaStimulus.drawBatch`/`imageStimulus.batchArgs` batch homogeneous sprites
  into one `Screen('DrawTextures')` call (150 balls: 21.0 → 5.3 ms/frame,
  60 Hz locked, no dropped frames). Mixed stimulus sets fall back to `draw()`.

### Bug Fixes

* **`movieStimulus` played too fast then froze in `runMOC` tasks** — `update()`
  paused the movie (`Screen('PlayMovie', movie, 0)`) and rewound it but never
  re-armed `needPlayMovie` (only `loadMovie()` did), so playback was never
  restarted. PTB ignores the movie clock while a movie is paused: each
  `Screen('GetMovieImage')` hands out one preloaded frame, so a 25 fps movie
  polled at 60 Hz drained its whole queue in ~0.4 s (2.4x too fast) and then
  sat static on its last frame; a trial for which `update()` was never
  dispatched stayed static forever. `update()` now re-arms playback, `draw()`
  starts it on the first frame of each presentation (fetching that frame with
  `waitForImage=1` so the trial lands on frame 0) and restarts a movie found
  stopped at its end. The new `blockFirstFrame` option disables the
  first-frame wait for very large movies, and the new `frameTimeIndex` /
  `framesShown` properties expose the exact presentation timestamp and the
  number of delivered frames so playback can be verified. The class help now
  documents the playback model and the engine caveats (paused polling, the
  2-frame start offset of H.264 after a seek, blocking-mode stalls).
* **`runMOC` could skip stimulus updates on a short inter-trial blank** — the
  per-blank-frame dispatch `update(stimuli, blankTick-2)` only covers
  `blankTick <= nStimuli+2`, so with a short `isTime` (or many stimuli) the
  last stimuli were never updated before being shown, which left a movie
  paused on its last frame. `updateMOCTask` now flushes any stimulus the
  staggered dispatch did not reach just before the stimulus is shown.
* **`movieStimulus` failed obscurely when the movie file was missing** — an
  explicit `filePath` that does not exist left `filePaths` empty and `setup()`
  died with `Index exceeds array bounds`; `checkfilePath` now falls back to
  the default movie, and `count` is estimated from `duration*fps` instead of
  printing an empty frame count.
* **The EDF API's no-data sentinel is not always `MISSING_DATA`** — gaze the
  tracker never acquired can come back as **~1e8** in `FSAMPLE.gx/gy` (both
  eyes, pupil 0) rather than −32768; `edf2asc` prints `.` for the same samples.
  Only −32768 was masked, so those samples entered the analysis as ~10⁸ pixel
  coordinates, wrecking means, standard deviations and the velocity estimate
  used for microsaccade detection. `eyelinkAnalysis.load` now normalises any
  coordinate beyond `NO_DATA_LIMIT` (1e7) to `MISSING_DATA` before anything else
  runs, so the existing masking, interpolation (`cleanTrace`) and eye-detection
  logic all apply.
* **`edfmex` aborted MATLAB on long EDF paths — fixed by rebuilding the mex.**
  The upstream `edfmex` copied the file name into a fixed 200-byte stack buffer
  and passed `mxGetNumberOfElements+1` as the buffer size to `mxGetString`, so a
  path of ~100 characters wrote past the buffer and glibc terminated MATLAB with
  `*** stack smashing detected ***` — routine for ALF session folders
  (`…/2026-11-06/001/eyetracking.raw.eyelink.2026-11-06-17-13-20_001_guoxr.edf`
  is 127 characters). The buffer is now sized to the input and `edfmex.mexa64`
  is rebuilt from a patched copy of the upstream source
  ([UT-VisionMotionDecision/edfmex](https://github.com/UT-VisionMotionDecision/edfmex);
  `buildEdfmex.m` reproduces the build, which also needed a Linux branch, the
  real `libedfapi.so` path with a `loadlibrary` alias — `calllib` cannot find a
  library registered under its file name — comment-stripped SDK headers,
  because the generator's regexes turn quotes in the 5.1.607 doxygen comments
  into bogus fields, and IO events no longer duplicated into `FEVENT`). The
  rebuild is
  output-identical to the previous binary on a real recording: same `FSAMPLE`
  arrays, same 888 `FEVENT` entries with identical type histogram and
  `codestring`s, same 48 `RECORDINGS`; only `FSAMPLE.hdata` (raw head-tracker
  bytes, unused by Opticka) differs. Paths of 115, 127 and 151 characters now
  load. `eyelinkAnalysis.load` additionally routes names over 90 characters
  through a short symlink, so an unpatched macOS/Windows binary — those are not
  rebuilt here — cannot take MATLAB down.
* **eyelinkAnalysis eye selection** — the recorded eye was inferred from a
  single sample column (`gx(:,100) == -32768`), so a blink at that column made
  the parser read the *wrong* eye for the whole file; it now uses
  `RECORDINGS.eye` with a whole-trace missing-data fallback, and a `BINOCULAR`
  file is no longer silently reduced to its left eye.
* **eyelinkAnalysis events** — binocular EDFs contain one fixation/saccade
  event per eye; without demultiplexing on `FEVENT.eye` the two eyes' events
  were interleaved into one list, corrupting fixation counts, first-saccade
  times and saccade amplitudes. They are now stored per eye.
* **eyelinkAnalysis pupil conversion** — `useDiameter` conversion ran
  `sqrt()` over `MISSING_DATA` (−32768) and blink samples, returning complex
  pupil values; only positive pupil samples are converted now. Missing gaze is
  also interpolated before velocity estimation in `computeMicrosaccades`, so
  blinks no longer register as saccades.
* **Eyetracker exclusion zones** — drawing multiple exclusion zones on the
  tracker's secondary display only showed the last one; all are drawn now.
* **stateMachine** — HSM log rows: a parent state now records its exit tick and
  duration when a child exits (`stackLogN` and `stackEntryTicks` per stack
  position), and the demo/plot helpers only run when a desktop is available.
* **MATLAB R2024a** — typed `dictionary` properties (`alyxManager.cache`,
  `audioManager.beepCache`) broke class loading; both are plain properties now,
  and `runExperiment` also honours `rM.silentMode` when closing the reward
  manager.
* **animationManager** — `rigidParams.screenBounds` threw
  `Undefined function 'Rectwidth'` because the `AxisAlignedBounds` size was
  built from two non-existent helpers; the bounds are now derived from the
  screen rectangle in degrees. `screenBounds` can also be set directly (e.g.
  for headless use) and is no longer cleared by `reset()`.
* **animationManager.rmBody** — removing a body only dropped it from
  `animationManager.bodies`, leaving the dyn4j body alive in the world: it kept
  simulating and colliding after "removal". Bodies are now removed from the
  world too, and the last body can be removed by index (the bounds check used
  `<` instead of `<=`).
* **animationManager.setSensorState** — clearing a sensor
  (`setSensorState(name, false)`) did not stick for bodies created as
  `'sensor'`, because `updateMassType` re-applied the flag; the requested
  state is now set last.
* **animationManager** — the "RigidBody World … created" banner is only
  printed when `verbose` is true.
* **animationManager body sizing** — `addBody` sized a physics body from
  `getP('size')`, which is degrees for `imageStimulus` but pixels for
  `gratingStimulus` once setup has run, producing absurdly large circles (a 5°
  grating became a 90° radius body); bodies now take the drawn rect size
  (`szPx`/`RectWidth(mvRect)`) converted with `ppd`, keeping the pixel-size
  and `getP('size')` fallbacks.
* **`eyelinkAnalysis.plot` crashed when a protocol had no variables** — the
  plotting code indexed `me.vars(1).name` and requested a zero-size colour map
  for an empty variable list; single/no-variable sessions now use a one-colour
  map and index 1, and the figure keeps the default renderer.
* **Protocols without variables stopped after one trial** — `taskSequence`
  returned `minTrials = 0` when `nVars == 0`, so `nRuns = minTrials * nBlocks`
  was 0; protocols such as FixationTraining (0 variables, `tS.useTask=false`)
  ended after the first correct trial. With no variables there is one
  condition per block, so `minTrials` is 1 and `nRuns` equals `nBlocks` again
  (regression test added).
* **Eyelink session files and tracker overlay** — `eyelinkManager` now uses a
  unique per-setup temporary file name (`eL<hex>`) and writes a `FILENAME`
  message into the EDF, so concurrent/rapid sessions cannot save over each
  other; it passes the PPA handle (`aM.aHandle`) to the tracker defaults,
  clears the tracker screen before disconnecting, and `trackerDrawText` now
  accepts `x`/`y` coordinates (defaulting to the operator-screen centre).
  `eyelinkCustomCallback.m` was refreshed from current upstream and
  `eyelinkAnalysis.incorrectValue` now defaults to `-5` to match opticka task
  codes.
* **Protocol state-info copy name collision** — storing a protocol copy now
  saves its state file as `<protocolName>.m` instead of
  `<protocolName>-stateInfo.m`, avoiding collisions with the protocol name
  when loading.

### Tests

* **New unit test suite** (`tests/`) — 41 class-based test files covering the
  stimulus classes (grating, gabor, log-gabor, revcor, dots, ndots, image,
  movie, checkerboard, polar board/grating, aprilTag, bar, disc, spot, dotline,
  fixation cross, colour grating, `metaStimulus`, …), the managers
  (`screenManager`, `audioManager`, `taskSequence`, `timeLogger`,
  `touchManager`, `alyxManager`, `eyetrackerCore`, `runExperiment`, `LSLManager`)
  and the state machines (flat, both HSM variants, `stateNode`). Tests carry a
  `CI` or `hardware` tag; anything that opens a PTB window is `hardware` and is
  excluded from the default run.
* **LSL suite** — `LSLManagerTest` exercises construction/dependency checks,
  outlet/inlet round trips, metadata, buffered `peekN`/`consumeN` recording,
  time-range queries, the strobe IO contract, the 37-channel gaze outlet,
  string streams and timer polling; `LSLManagerLabRecorderTest` records
  Markers/EEG/Gaze/Text streams for ~5 s with a spawned `LabRecorderCLI --rcs`
  or an attached LabRecorder (`LABRECORDER_RCS_PORT`), then verifies the XDF
  using `tests/private/readXdfMini.m`. Tagged `labrecorder` and excluded from
  CI (self-skips when no LabRecorder is available).
* **Movie playback regression tests** — the new `tests/movieTrialHarness.m`
  replays a complete MOC-style trial loop (warm up, blank with the staggered
  `update(stimuli,i)` dispatch, draw/animate/flip) on a metaStimulus and
  reports per trial the delivered frames, their rate, the first frame's
  timestamp and the static tail. `MovieStimulusTest` gained
  `testUpdateRearmsPlayback`, `testPlaybackRestartsAtFrameZero`,
  `testPlaybackPacedByMovieClock`, `testFramesShownCounter`,
  `testTrialHarnessPlaysFrames` and `testTrialHarnessShortBlank`; the four
  playback tests fail on the pre-fix class (frames arrive every 16.7 ms
  instead of 40 ms) and pass after it.
* **`tests/runOptickaTests.m`** — local runner with `includeTag`/`excludeTag`
  filtering, because the legacy `runtests` `-IncludeTag`/`-ExcludeTag` flags are
  rejected by recent MATLAB releases. `runOptickaTests('excludeTag','hardware')`
  runs the CI set; `runOptickaTests('includeTag','hardware')` the window tests.
  It is the local equivalent of the GitHub Actions step.
* **HSM equivalence and timing** — `HSMCompareTest` runs the flat machine and
  both HSM variants through the same protocol and compares behaviour;
  `HSMBenchmarkTest` compares within-state overshoot, inter-state delay and
  function-evaluation timers. `StateNodeTest` covers the tree API
  (parent/children, ancestors, LCA, leaf resolution).
* **jzmq cross-process** — `jzmqBatchServer.m` plus `JzmqCrossProcessTest`
  exercise the ZeroMQ transport between two MATLAB processes.
* **Eyelink binocular analysis** — `EyelinkAnalysisTest` drives the EDF parser
  with synthetic `edfmex`-shaped structures (`setRaw`) for monocular LEFT,
  monocular RIGHT and BINOCULAR recordings: eye identifier normalisation and
  request/availability resolution, `RECORDINGS.eye` detection (plus the
  sample-based fallback when the header is absent), per-eye event
  demultiplexing, both eyes' sample data, right-eye requests on binocular
  files, LEFT-on-RIGHT fallback (with a warning), MISSING_DATA-safe pupil
  conversion and the three microsaccade modes. Two real recordings are bundled
  in `tests/fixtures/eyelink`: `monocularLeft500hz.edf` (500 Hz EyeLink II,
  24 blocks, 22 trials, LEFT only) drives `edfmex`, `RECORDINGS` detection and
  the "BINOCULAR requested, one eye recorded" fallback, while
  `binocular500hz.edf` (11 blocks, `RECORDINGS.eye = 3`, 530 events split 416/114
  between the eyes, `EYE_USED 2 BINOCULAR` in the file) covers per-eye event
  demultiplexing, both-eye trial data, the right-eye request and the no-data
  sentinel. The suite also checks the long-name fallback in `load`.
  `testRealEDFIfAvailable` defaults to the binocular fixture and parses another
  real EDF when `OPTICKA_EYELINK_EDF` points at one.
* New CI-safe `AnimationManagerTest` cases exercise the dyn4j engine without a
  PTB window (`step(am, 1, false)`): gravity integration, constant velocity,
  collision detection, `editBody`, `rmBody`, world bounds, shape mapping and
  sensor fixtures, plus assertions that the bundled jar matches
  `animationManager.dyn4jVersion`. Previously the physics paths were only
  covered by `hardware`-tagged tests that CI skips, so a broken jar could pass
  CI unnoticed.
* CI now also runs when `stimuli/**` changes.

### Infrastructure

* **GitHub Actions** (`.github/workflows/matlab-tests.yml`) — two jobs: the
  tagged unit tests, and the `Screen` hardware tests under `Xvfb`. The workflow
  installs PTB 3.0.21 (the last version usable in CI), clones `matlab-jzmq`,
  installs the SR Research EyeLink EDF API (`libedfapi`) so the real-EDF tests
  run, clears the executable-stack flag on the PTB mex files with `patchelf`
  (current kernels otherwise refuse to load them: *"cannot enable executable
  stack"*), installs a patched `Screen.mexa64` and excludes `labrecorder`-tagged
  tests.
* **Patched PTB `Screen` for CI** (`ci/ptb/`) — stock `Screen` segfaults on Mesa
  llvmpipe (what Xvfb provides on a runner) because `glXQueryDrawable` is called
  through a NULL GLX dispatch slot in `PsychOSSetVBLSyncLevel`; the patch skips
  the swap-interval query on software rasterisers, which is what lets
  window-opening tests run in CI at all. `ci/runScreenHardwareTests.m` runs
  them; `help/PTB-Github-workflow.md` documents the setup.
* **`setupOptickaCI.m`** — CI equivalent of cloning PTB, running
  `SetupPsychtoolbox` and `addOptickaToPath(true)`, without the interactive
  installer or `savepath`.
* **README** — test badge added, install notes updated.
* **AGENTS.md** — HSM semantics and the state-file contract documented.
* **Docs** — `help/INSTALL.md` documents the optional `liblsl-Matlab` and
  `LabRecorder` setup for LSL, and `help/METHODS.md` documents the `LSLManager`
  API, buffered recording, gaze outlet and TittaLSL coexistence.

### Dependencies

* **liblsl-Matlab** — optional dependency for `LSLManager` (a sibling checkout
  added automatically by `addOptickaToPath`); `LSLManager` checks for it in its
  constructor and shares TittaLSL's bundled liblsl when both are present.
* **dyn4j 6.0.0** — `animationManager` now ships dyn4j **6.0.0** (was 5.0.2) in
  `stimuli/lib/` and verifies at construction that this is the version Java
  actually loaded. A different dyn4j jar already on the class path (a stale
  5.0.2 left by another checkout or an earlier session) used to win the class
  lookup silently; it now raises `animationManager:dyn4jVersion` with
  instructions instead of failing later inside the physics loop.
  `animationManager.dyn4jVersion` reports the required version,
  `animationManager.loadedDyn4jVersion()` the version Java loaded. The 5.0.2
  API used by Opticka is unchanged in 6.0.0 (`BinarySearchTree` became an
  interface backed by `AVLTree`, and `Link` was redesigned; neither is used
  here), and a 3-body collision scene stepped for 180 frames with both jars
  produces bit-identical trajectories.

### Summary

68 commits, 157 files changed, 31,269 insertions(+), 3,906 deletions(-) — version
3.00.01.

The cycle is about **verifiability, performance and new task support**: a full
MATLAB unit test suite running in CI (including PTB window tests, which needed
a patched `Screen`), hierarchical state machines, Lissajous-driven animation
with a smooth-pursuit protocol, all PTB stereo modes, binocular EyeLink
recording and analysis, LabStreamingLayer (`LSLManager`) outlets/inlets and a
dichoptic SSVEP protocol, plus substantial startup, protocol-loading,
state-machine and many-body animation speedups.

## V2.18.1

> [!IMPORTANT]
> **Major repository restructure** — Core classes have been moved into subdirectories for better organisation. Please run `addOptickaToPath` again to update your MATLAB path. If you use custom scripts that reference files by their old paths, you may need to update those references. `userFunctions` have be refactored, you should make a child class that inherits `userFunctions` as its superclass (see DMTS protocol for an example of this).

### New Features

* **AprilTag Stimulus** (`aprilTagStimulus`) — New stimulus class generating binary checkerboard / AprilTag-style patterns directly from MATLAB pixel arrays rather than PNG textures. Supports user-defined pattern matrices or random generation, separate colours for 0/1 values, and crisp edge filtering (`filter=0`).
* **Mentalab EEG Integration** (`mentalabManager`) — New communication class sending strobes and triggers to Mentalab EEG recording systems directly from Opticka tasks.
* **MinIO S3 Storage** (`minioManager`) — New S3-compatible file transfer interface using the MinIO `mc` CLI tool (alias-based authentication). Supports cross-platform install via `pixi global install minio-mc` or direct download. Provides `cp`, `ls`, `mv`, `sync` wrappers with `mc alias set`. The previous `awsManager` is deprecated.
* **Editable Combo Box UI** (`CompactEditableComboBox`) — New custom App Designer UI widget combining text entry with dropdown list functionality. Entries persist across sessions, supports inline editing and new entry creation. Includes HTML renderer (`compactEditableComboBox.html`), event data class, and a demo script. Used in Opticka UI for saving and editing selection commands to send to Alyx database.
* **DMTS Protocol** — Delayed Match to Sample behavioural task: subject fixates, a sample image appears, after a delay a choice array of images appears at peripheral locations. Subject must saccade to the matching image. Full state machine + functions + protocol `.mat` file.
* **VEP Test Protocol** (`VEPTest`) — Visual Evoked Potential testing state machine with protocol file.
* **Touch Saccade Tasks** — Touch-screen versions of saccade/antisaccade (`Saccade_AntiSaccade_touch`) and double-step (`Saccadic_DoubleStep_touch`) tasks added to `CoreProtocols/`.
* **alyxUploader** (`tools/alyxUploader.m`) — Retroactive bulk upload tool for older ALF-format session data. Scans folder hierarchies, creates matching Alyx sessions with correct timestamps derived from filenames, and registers files with Alyx + S3/MinIO data repository.
* **DataHash** (`data/DataHash.m`) — New utility for computing cryptographic hashes of MATLAB data structures (534 lines).
* **Image Stretching** — `imageStimulus` now supports `crop = 'stretch'` to stretch images to fill the screen dimensions.
* **Audio Ramp Duration** — `audioManager` beeps now allow configurable `rampDuration` for onset/offset smoothing.
* **userFunctions Integration** — `myUserFunctions.m` as a child class template provides user-extensible methods accessible via `uF.<method>` in state machines.

### Major Refactors

* **Repository Restructure** — Major project reorganisation: core classes moved to `core/` (`optickaCore.m`, `runExperiment.m`, `screenManager.m`, `stateMachine.m`, `taskSequence.m`, `runOpticka.m`, `DefaultStateInfo.m`, `userFunctions.m`), data utilities to `data/` (`HEDTagger.m`, `HEDTags.m`, `behaviouralRecord.m`, `timeLogger.m`, `DataHash.m`, `getDensity.m`, `HED8.4.0_Tag.tsv`), GUI classes to `ui/` (`opticka.m`, `opticka_ui.mlapp`), and Omniplex/PLX reader to `communication/omniplex/`. `addOptickaToPath` updated accordingly.
* **touchManager** — Extensive refactor: support for multiple simultaneous touch windows, improved xinput device enabling logic, `syncTime()` method to reset touch event timing, `updateWindow()` for proper logging of touch window changes, enhanced `touchData` plotting with 3D scatter layout, dynamic figure naming, and improved axis labelling. Better handling of Type 1 touch events and device name validation (1034 lines changed).
* **alyxManager** — Comprehensive refactor: secure password handling via `getSecret`/`setSecret` with `setSecrets()` and `getSecrets()` methods; response caching using MATLAB `dictionary` for `hasEntry()` performance; transition to MinIO storage; QC PASS dataset support; improved login flow with automatic secret retrieval; better error handling and token refresh on 403 responses. Methods updated with `arguments()` blocks (1792 lines changed, major rewrite).
* **timeLogger** — Refactored to use `arguments()` blocks. New explicit `HED` property in `addMessage()` for HED tag annotations. Preallocation support for timing and message arrays. More robust empty-value removal and legacy format migration. Improved `plot()` and `messageTable()` with HED columns.
* **screenManager** — Major refactor with improved property validation, movie recording settings, compatibility updates (675 lines changed, moved to `core/`).
* **stateMachine** — Performance refactor (#11). Table view (`showTable()`) now more robust with UI figure support. Better logging and compatibility. (273 lines changed, moved to `core/`).
* **optickaCore** — Version updated to `2.18.1`. New `makeReport()` method using MATLAB Report Generator toolbox for generating PDF/HTML reports of experiment parameters. `getALF()` updated with `arguments()` blocks. Improved `clone()` method for deep copies.

### Eyetracking

* **eyelinkAnalysis** — Support for better saccade analysis toolbox integration (200 lines changed).
* **tobiiAnalysis** — Improved gaze point calculations with proper centering on display area. Enhanced `plot()` and `plotMessages()` functions showing the event log overlay (213 lines changed).
* **Polar↔Cartesian** — New static method for polar to cartesian coordinate conversion.
* **Fixation Only protocol** — Updated for compatibility.

### HED Tagging

* Updated to HED schema V8.4 (new `data/HED8.4.0_Tag.tsv`, 1234 lines).
* HED tags now integrated into `timeLogger.addMessage()` for per-event HED annotations.
* `stateMachine.m` now includes a `HED` column so you can tag the states of your task.
* More comprehensive HED logging throughout `runExperiment` task flow.
* Old `tools/HEDTags.m` removed; replaced with `data/HEDTags.m`.

### Improvements

* **audioManager** — Enhanced with volume control, beep vector caching for repeated sounds, `getDeviceIndex()` and `showDevices()` methods. Better device selection, silent mode handling, and error logging (231 lines changed).
* **imageStimulus** — Improved `ignoreProperties`, `sizeOut` calculation, file path handling, and image list clearing between trials.
* **baseStimulus** — Circular mask optimisation: no longer remakes the mask texture for every stimulus update (105 lines changed).
* **menuN** — Better font sizing on high DPI screens.
* **joystickManager** — Minor updates (2 lines).
* **nirSmartManager** — Minor improvements (4 lines).
* **zmqConnection/jzmqConnection** — HTTP proxy URL fix, minor refinements.
* **makeReport** — Refactored for better performance.
* **analysisCore** — Minor fixes (14 lines).
* **PupillaryReflex** — Minor protocol updates.
* **Saccadic_DoubleStep** — Protocol updates (12 lines).

### Bug Fixes

* **touchManager** — Fixed xinput not enabling touch panel; better event handling for multiple touch windows; fixed device name validation; improved flush and event logging; fixed doNegation on last window only.
* **audioManager** — Fixed crash on initialisation; improved device assignment and silent mode logic; better sample state validation before playback.
* **alyxManager** — Fixed password property naming; hardened login error handling; improved re-sync logic; better connection failure handling.
* **imageStimulus** — Fixed `updateXY()` stimulus argument validation (V2.17.13); fixed image list clearing between trials (V2.17.7).
* **screenManager** — Fixed use of `win` not `screen` `WhiteIndex` on `open()`.
* **stateMachine** — Fixed table view robustness.
* **timeLogger** — More robust handling of edge cases.
* **Windows paths** — Fixed compatibility issues.
* **jzmqConnection** — Fixed HTTP proxy URL.
* **tobiiAnalysis** — Fixed gaze point centering calculations.

### Infrastructure

* **AGENTS.md** — New comprehensive agent instructions file consolidating project conventions, architecture, and documentation for AI coding tools.
* **Copilot Instructions** — New `.github/copilot-instructions.md` with developer guide.
* **`.gitignore`** — Updated with build directory and additional exclusions.
* **`addOptickaToPath.m`** — Updated for new directory structure (adds `core/`, `data/`, `ui/` subdirectories).
* **`functionSignatures.json`** — Removed as `properties` validation is better.
* **`README.md`** — Minor updates (5 lines).
* **Copyright** — Updated to 2026 throughout.

### Summary

198 files changed, 13,803 insertions(+), 2,736 deletions(-) — 88 commits by 2 contributors.

This major release focuses on repository restructuring, expanded behavioural task support (DMTS, VEP, touch tasks), new hardware integrations (Mentalab EEG, MinIO storage), comprehensive UI improvements (Editable Combo Box), and significant reliability enhancements across touch management, Alyx integration, and timing infrastructure.

## V2.17.1

### New Features
* **alyxManager** — Major refactor with comprehensive Doxygen-style documentation and MATLAB `arguments()` blocks for all methods. Improved error handling with specific error identifiers and better input validation. Added retry mechanism with exponential backoff for failed operations. New `downloadFiles()` method for retrieving data from S3 buckets.
* **awsManager** — Enhanced with Doxygen-style documentation and `arguments()` blocks. Added retry functionality with exponential backoff for `copyFiles()` operations. Improved reliability with better status reporting and error messages. Added `downloadFiles()` method for S3 downloads with automatic directory creation.
* **jzmqConnection** — Added comprehensive `arguments()` blocks to all methods (except constructor) for better type checking and validation. Improved documentation following Doxygen style guidelines. Enhanced error handling and message logging throughout.
* **DataHash.m** — New utility added for computing cryptographic hashes of MATLAB data structures (534 lines).

### Improvements
* **touchManager** — Significant refactor (585 lines changed) improving touch event handling and integration with physics animations. Better mouse dummy mode support.
* **optickaCore** — Enhanced with improved argument parsing and validation (206 lines changed). Better error handling and logging capabilities.
* **runExperiment** — Refined logging system and experiment flow (250 lines changed). Better integration with Alyx/HED metadata systems.
* **tobiiAnalysis** — Improved data analysis capabilities (213 lines changed) with better integration of Nyström & Holmqvist 2010 cleaning algorithms.
* **metaStimulus** — Code cleanup and improvements (54 lines changed).
* **audioManager** — Enhanced reliability and error handling (69 lines changed).
* **touchData** — Better data handling and validation (91 lines changed).
* **menuN** — UI improvements (22 lines changed).

### Bug Fixes
* **screenManager** — Minor fixes (10 lines changed).
* **imageStimulus** — Bug fixes (4 lines changed).
* **joystickManager** — Minor updates (2 lines).
* **zmqConnection** — Code refinements (55 lines changed).

### Documentation
* All communication classes now follow consistent Doxygen-style documentation
* Added comprehensive inline comments explaining complex operations
* Improved method signatures with MATLAB `arguments()` blocks for better IDE support
* Updated **HEDTagger** documentation (2 lines changed)

### Infrastructure
* Updated `.gitignore` with additional exclusions
* Updated `addOptickaToPath.m` for better path management
* **opticka_ui.mlapp** — UI updates (binary file, 7KB increase)
* Minor updates to core protocols: `PupillaryReflex.m`, `Saccadic_DoubleStep.m`

### Summary
24 files changed, 2240 insertions(+), 1091 deletions(-)  
Major focus on code quality, reliability, and documentation improvements across communication and core infrastructure.

## V2.17.0

* Add support for ØMQ for communication messages (command + serialised MATLAB data packet) across networked PTB instances using the `jzmqConnection` class. This is *much more robust* than raw TCP/UDP used by `pnet` & `dataConnection` and we are using it for communication across [CageLab devices](https://github.com/cogplatform/CageLab). This adds a dependency on <https://github.com/cogplatform/matlab-jzmq>, a MATLAB wrapper for [JeroMQ](https://github.com/zeromq/jeromq). The class explicitly supports a new neuroscience-targetted middleware called [cogmoteGO](https://github.com/Ccccraz/cogmoteGO) with an API designed to manage multiple remote PTB instances and broadcast behavioural data and results back to clients.
* Major update to the opticka UI for Alyx integration. There is an Alyx panel where you can connect to your Alyx instance to retrieve data from the server. Opticka can create a new Alyx session, and will upload the task data as a copy to the Alyx server. The data is sent to an AWS compatible data store linked to the Alyx session. The data is stored in a folder structure that matches the [International Brain Lab ONE Protocol](https://int-brain-lab.github.io/ONE/alf_intro.html) (see "A modular architecture for organizing, processing and sharing neurophysiology data," The International Brain Laboratory et al., 2023 Nat. Methods, [DOI](https://doi.org/10.1038/s41592-022-01742-6)).
* Add **awsManager** to support Alyx's AWS S3 storage. This is used to upload the task data to the AWS compatible data store linked to the Alyx session. This relies on the awscli command line tool to upload the data. You will need to install the AWS CLI and configure it with your AWS credentials. See [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) for more information. We use the cross-platform pixi package manager to install AWS CLI, using `pixi global install awscli` to install it. 
* **HED Tagging** -- we now support HED tagging of the session data. This is used to tag parameters with metadata that can be used for search / analysis. The tags are stored in a TSV file in the same folder as the raw session data. See `tools/HEDTags.m` and `tools/HEDTagger.m`. The HED tags are generated from the task sequence and the task parameters. We want to support better data sharing and Alyx / ONE protocol do not have any task metadata so we chose HED from the EEGLab / BIDS projects. See <https://www.hedtags.org> for details.
* runExperiment -- big improvements to the logging system. Previously task events were stored in several places, but for Alyx / HED we need to centralise the event data. This is used to generate the HED tags and the Alyx session data. 
* Add **joystickManager** — we have built our own HID compatible joystick hardware and this manager interfaces with this hardware.
* labJackT — we now send an 11bit strobed word rather than 8bit word. In theory this is backwards compatible, but you need to update the Lua server code running on the LabJack to use the 11bit word (`t = labJackT; t.initialiseServer`). 0-2047 controls EIO0-8 & CIO0-3.
* Tobii eyetrackers — update Titta interface to support the new adaptive monkey calibration. See Niehorster, D. C., Whitham, W., Lake, B. R., Schapiro, S. J., Andolina, I. M., & Yorzinski, J. L. (2024). Enhancing eye tracking for nonhuman primates and other subjects unable to follow instructions: Adaptive calibration and validation of Tobii eye trackers with the Titta toolbox. Behavior Research Methods, 57(1), 0. https://doi.org/10.3758/s13428-024-02540-y for details.
* **makeReport** — a new method in optickaCore thus available to all opticka objects. Uses the MATLAB report generator to make a PDF report of the data and property values contained in the core opticka classes (runExperiment, taskSequence, stateMachine, behaviouralRecord, tobii/eyelink/irec). Useful when analysing an experiment to get an overview of all experiment parameters for that session.
* **circularMask Shader** — add a simple texture shader that provides a circular mask for any texture stimulus (like an image). This is better than using a separate disc shader. Used in imageStimulus and movieStimulus so you can alpha blend a masked image/movie against a complex background.

## V2.16.1 -- 106 files changed

> [!TIP]
> Please double-check changes in `DefaultStateInfo.m` to see the changes for state machine files, this may inform changes you could add to your own state machine files...


* **BREAKING CHANGE**: we want to support the [International Brain Lab ONE Protocol](https://int-brain-lab.github.io/ONE/alf_intro.html) (see "A modular architecture for organizing, processing and sharing neurophysiology data," The International Brain Laboratory et al., 2023 Nat. Methods, [DOI](https://doi.org/10.1038/s41592-022-01742-6)), and we are now follwoing ALF filenaming for saved files. the root folder is still `OptickaFiles/savedData/` but now we use a folder hierarchy: if the `labName` field is empty we use the shorter  ` / subjectName / YYYY-MM-DD / SessionID-namedetails.mat` otherwise we use `/ labName / subjects / subjectName / YYYY-MM-DD / SessionID-namedetails.mat` -- the opticka `MAT` file will **not** change structure or content (it will remain backwards compatible), but we will add extra metadata files to help data sharing in future releases. We will add an ALYX API call to start a session in a future release.
* **BREAKING CHANGE**: LabJack T4 -- we increased the strobe word from 8 to 11 bits, now on EIO1:8 CIO1:3, this should in theory be backwards compatible as 8bits is still the same lines. Upgrade the LabJack T4 (connected over USB) like this:
```matlab
t = labJackT();
open(t);
initialiseServer(t);
close(t);
```
* Add improved Rigid Body physics engine. We now use [dyn4j](https://dyn4j.org), an open-source Java 2D physics engine. `animationManager` is upgraded (previously it used my own simple physics engine, which couldn't scale to many collisions). Opticka uses degrees, and we do a simple mapping of degrees > meters, so 1deg stimulus is a 1m object.Test it with:  \
```matlab
sM = screenManager();
b = imageStimulus('size',4,'filePath','moon.png',...
    'name','moon');
b.speed = 25; % will define velocity
b.angle = -45; % will define velocity
aM = animationManager(); % our new animation manager
sv = open(sM); % open PTB screen, sv is screen info
setup(b, sM); % initialise stimulus with PTB screen
addScreenBoundaries(aM, sv); % add floor, ceiling and
% walls to rigidbody world based on the screen dimensions sv
addBody(aM, b); % add stimulus as a rigidbody
setup(aM); % initialise the simulation.
for i = 1:60
	draw(b); % draw the stimulus
	flip(sM); % flip the screen
	step(aM); % step the simulation
end
```  
* Improve touchManager to better use the rigid body animations with touch events. You can now finger-drag and "fling" physical objects around the screen.
* add Procedurally generated polar checkerboards: `polarBoardStimulus`, and improved polar gratings to mask with arc segments: `polarGratingStimulus`.
* added new stimulus: `dotlineStimulus` - a line made of dots.
* `pupilCoreStimulus` -- a calibration stimulus for pupil core eyetrackers.
* all stimuli: `updateXY()` method quickly updates the X and Y position without a full stimulus `update()`, used by the update `animationManager`.
* all stimuli: added `szPx` `szD` `xfinalD` and `yFinalD` properties so we have both pixels and degrees values available.
* all stimuli: `szIsPx` property tells us whether the dynamically generated size at each trial is in pixels or degrees.
* add `nirSmartManager` to support nirSmart FNIRS recording system.
* improved the mouse dummy mode for the touchscreen `touchManager`.
* `arduinoManager` can now use a raspberry pi GPIO if no arduino is present.
* Update image and movie stimuli to better handle mutliple images.
* Add a `Test Hardware` menu to opticka GUI. You can use this to test that the reward system / eyetracker / recording markers are working before you do any data collection each day.
* Updates to support the latest Titta toolbox for Tobii eyetrackers.
* `optickaCore.geyKeys()` -- support shift key.
* `runExperiment` -- better handling when no eyetracker is selected for a task that may have eyetracker functions.
* `screenManager` -- update movieRecording settings. You pass `screenManager.movieSettings.record = true` to enable screen recording. Note that the movie is handled automatically, so:
```matlab
s = screenManager();
s.movieSettings.record = true;
s.open(); % this also initialises the video file
for i = 1:3
	s.drawText('Hello World);
	s.flip(); % this also adds the frame to the movie
end
s.close(); % this also closes the video file.
```
* lots of improvements for analysing Tobii and iRec data (see `tobiiAnalysis` and `iRecAnalysis`), in particular we integrate [Nyström, M. & Holmqvist, K. 2010](https://github.com/dcnieho/NystromHolmqvist2010) toolbox to improve data cleaning.
* switch to using string arrays for comment property fields.


### State Machine Changes:

* `@()needFlip(me, false, 0);` -- add a 3rd parameter to control the flip of the eyetracker window. NOTE: the number 0=no-flip, 1=dontclear+dontforce, 2=clear+dontforce, 3=clear+force, 4=clear+force first frame then switch to 1 -- dontclear=leave previous frame onscreen, useful to show eyetrack, dontforce=don't force flip, faster as flip for the tracker is throttled
* `@()trackerTrialStart(eT, getTaskIndex(me));` & `@()trackerTrialEnd(eT, tS.CORRECT)` -- this is a new function that handles the several commands that were used previously to send the trial start/end info to the eyetracker. As we increase the number of supported eyetrackers, it is better to wrap this in a single function. NOTE: we mostly use the Eyelink message structure to define trials, even for other trackers, which simplifies analysis later on.