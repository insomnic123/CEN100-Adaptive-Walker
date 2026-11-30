# Trial Analysis

Statistics and figures for the rollator rig trials, in MATLAB. Obvious outliers are excluded by rule.

*This folder was written with the assistance of Claude.*

## What's here

| File | What it is |
|---|---|
| `analyze_trials.m` | The main script. Run it. |
| `wilson_ci.m` | A helper that computes 95% confidence intervals for a proportion. |
| `data/runs_summary.csv` | One row per run: score, timing, distance, clock and calibration figures. |
| `data/objects.csv` | One row per course obstacle: found, missed, wrong type or not tested, with timing error, crack size and slope grade. |
| `data/false_alarms.csv` | One row per detection that matched no obstacle. |
| `data/traces.csv` | Tilt, shaking and heading at 10 Hz for every run. |
| `data/best_run_imu.csv` | Raw 200 Hz IMU samples from the best run (run-12), on the corrected run clock. |
| `data/best_run_events.csv` | The obstacles and results for that run. |
| `export_trials.py` | Rebuilds `data/` from the rig's run folders. |

The script makes `results/` (CSV tables and `report.txt`) and `figures/` (PNG charts).

## Run it on MATLAB Online (no install)

1. Go to https://matlab.mathworks.com and sign in. A free MathWorks account is enough.
2. In the **Files** panel, upload the whole `Trial Analysis` folder, keeping `data/` inside it. You can also put it in MATLAB Drive and let it sync.
3. Double-click into the folder so it becomes the current folder.
4. Open `analyze_trials.m` and press **Run**. You can also type `analyze_trials` in the Command Window.

You need no toolboxes; the script uses only base MATLAB. It needs R2020a or newer (MATLAB Online is always newer). Desktop MATLAB works the same way.

## The exclusion rules

Runs are excluded for a **cause**, not for a bad score. The rules are at the top of the script, under *Settings*:

| Rule | Runs affected | Why |
|---|---|---|
| Fewer than 400 IMU samples, or the analysis could not run | run-14, run-15 | The sensor kit recorded nothing usable. That is a cabling or port failure, not a detection result. |
| Course played less than 99.9% | run-4 (29.9%), run-5 (6.2%) | The run was cut short by the watcher crash, which has since been fixed. Unplayed obstacles were never on the rig. |
| `HARDWARE_FAULT_RUNS = "run-7"` | run-7 | The deck was sitting crooked during the run. This applies only to set C, which is a sensitivity check. |

Results are reported for three sets so a reader can see what each rule changes:

- **A: every run.** No exclusions. Runs with no data count every obstacle as missed.
- **B: excluding system failures.** This is the headline figure.
- **C: B without hardware faults.**

The script also splits set B into the runs used to tune the detection thresholds and the unseen runs. The unseen figure is the honest one.

## Expected output (current data)

| Set | Found | False alarms | Precision | F1 |
|---|---|---|---|---|
| A | 44/60 (73.3%) | 18 | 71.0% | 0.72 |
| B | 43/46 (93.5%, CI 82–98%) | 8 | 84.3% | 0.89 |
| C | 40/42 (95.2%) | 4 | 90.9% | 0.93 |
| B, unseen runs only | 26/28 (92.9%) | 4 | 86.7% | — |

By obstacle type (set B):

| Type | Found | Median timing error |
|---|---|---|
| Cracks | 15/16 | 20 ms |
| Curbs | 12/13 | 95 ms |
| Rough patches | 9/9 | 320 ms |
| Slopes | 7/8 | about 4.4 s late |

All four cross-slopes are *not tested* because the roll servo isn't fitted. If your numbers differ, the data has changed: re-export it (see below).

## After new trials

From this folder, on the laptop that ran the rig:

```
python export_trials.py
```

This rescores every run with the current detection code and rewrites `data/`. Add `--no-rescore` to use the saved results instead. If you tuned on a new run, add its name to `TUNING_RUNS` in `export_trials.py`. Then upload `data/` again and re-run the script.

## Notes on the method

- **Recall** = obstacles found ÷ obstacles the rig could physically produce.
- **Precision** = found ÷ (found + false alarms).
- A point obstacle counts as found if it is detected within ±0.6 s. A zone needs 30% overlap.
- **Confidence intervals** use the Wilson score method (`wilson_ci.m`). The usual ±1.96·SE interval breaks down at small counts and at rates near 100%, and both apply here.
- **Distance error** comes from the open-loop wheel servos driving short of the course. It is a limitation of the rig, not of the sensing, and is reported separately.
