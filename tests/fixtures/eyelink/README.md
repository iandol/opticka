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

## Binocular fixture

None is bundled: no binocular EDF was available when this suite was written, and
`asc2edf` is not distributed with the EyeLink SDK, so one cannot be synthesised
locally. `testRealEDFIfAvailable` reads a binocular EDF from the
`OPTICKA_EYELINK_EDF` environment variable when one is supplied; if you add one
here, keep it small and check it the same way.
