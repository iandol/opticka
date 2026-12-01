# EDF test fixtures

## monocularLeft500hz.edf

A real EyeLink II recording used by `tests/EyelinkAnalysisTest.m` to exercise the
`edfmex` load path and eye detection on genuine tracker data (the synthetic
`edfmex`-shaped structures cover the parser logic; this file covers the parts
that only a real EDF can: `RECORDINGS`, `FSAMPLE` layout, `FEVENT.eye`).

| property | value |
|---|---|
| tracker | EyeLink II, CL v4.594 firmware, `CAMERA_CONFIG: AAB15140.SCD` |
| sample rate | 500 Hz (`RECORDINGS.sample_rate`); `FRAMERATE 120` is the display refresh |
| eyes recorded | **LEFT only** — every `START` block reads `LEFT SAMPLES EVENTS` |
| blocks | 24 start/stop pairs (`RECORDINGS` has 48 entries, `state` 1/0) |
| samples | 26 395 (right-eye row is `MISSING_DATA` = −32768 throughout) |
| events | 888, all with `eye = 0` (left) |
| trials | 23 `TRIALID` messages → 22 parsed trials (recorded with Opticka) |
| duration | ~53 s of samples |

It is **not** a binocular file: the session was configured for a single eye.
It therefore documents the most common real-world case, an EDF whose header
says one eye when the analyst expected two, and it drives the
"`BINOCULAR` requested, only one eye recorded" fallback in
`eyelinkAnalysis.resolveEye`.

Provenance: recorded 2026-11-06 (subject code `guoxr`) on the CEBSIT setup. The
file carries no participant-identifying strings — `strings` finds no subject,
name or path data inside the EDF, and the fixture is renamed to drop the subject
code from the file name.

To inspect it:

```bash
edf2asc -y monocularLeft500hz.edf     # writes a .asc beside the .edf
```

## binocular500hz.edf

A real binocular recording — the counterpart to the monocular fixture, and the
only bundled file that exercises the per-eye event demultiplexing with real
tracker data.

| property | value |
|---|---|
| tracker | EyeLink II, CL v4.594, `CAMERA_CONFIG: AAA31140.SCD` |
| sample rate | 500 Hz |
| eyes recorded | **BOTH** — every `START` block reads `LEFT RIGHT SAMPLES EVENTS` |
| `RECORDINGS` | 22 entries, `eye = 3` (BOTH), 11 start/stop pairs |
| samples | 7 237, both eyes present but **~54 % have no gaze** |
| events | 530, split `eye = 0` (416) and `eye = 1` (114) — one ENDFIX/ENDSACC per eye |
| trials | 4 `TRIALID` blocks, all flagged `unknown` (no `TRIAL_RESULT`), so the microsaccade pass skips them by design |
| message | `EYE_USED 2 BINOCULAR`, written by `eyelinkManager` |

Two things it documents that nothing synthetic does:

1. **Per-eye events.** Binocular EDFs carry one fixation/saccade event per eye;
   without demultiplexing on `FEVENT.eye` the two eyes interleave and every count
   is wrong. Here L=416 and R=114 events, and `fixationsL`/`fixationsR` come out
   of the parser with matching per-trial counts.
2. **The no-data sentinel is not always `MISSING_DATA`.** For the 3 348 samples
   the tracker never acquired, `edf2asc` writes `.` but the EDF API returns
   **~1e8** for `gx`/`gy` of both eyes (pupil 0). Left unmasked those become
   ~10⁸ pixel coordinates that poison means, standard deviations and the velocity
   estimate. `eyelinkAnalysis.load` maps anything beyond `NO_DATA_LIMIT` (1e7)
   onto `MISSING_DATA`, which every downstream stage already handles.

Provenance: recorded 2026-12-01 on the CEBSIT setup (subject code `Simulcra`, a
test session). No identifying strings are embedded in the file — checked with
`strings` — and it is renamed to drop the subject code.

## Adding another fixture

Keep it small and check it the same way: `edf2asc -y file.edf` then
`grep '^START' file.asc` shows the recorded eye(s), and
`eyelinkAnalysis('file',f,'dir',d)` should report `eyeAvailable` matching it.
`testRealEDFIfAvailable` parses `OPTICKA_EYELINK_EDF` when that environment
variable is set, so a one-off file can be checked without being committed.
