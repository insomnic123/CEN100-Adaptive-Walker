# Trial Analysis

Statistics and figures for the G29-Walker rig trials, in MATLAB. Runs that failed for system reasons are excluded by fixed rules, and the results are also shown with every run included.*

*This folder/README was written with the assistance of Claude.*

## What's here

| File | What it is |
|---|---|
| `analyze_trials.m` | The main script. Run it. |
| `wilson_ci.m` | Helper that works out a 95% confidence interval for a proportion (Wilson method). |
| `export_trials.py` | Rebuilds `data/` from the rig's run folders (see *After new trials*). |
| `data/runs_summary.csv` | One row per run: scores, timing, distance, clock and calibration figures. |
| `data/objects.csv` | One row per obstacle per run: found, missed, wrong type or not tested, with timing error, crack size and slope grade. |
| `data/false_alarms.csv` | One row per detection that matched no obstacle. |
| `data/traces.csv` | Tilt, shaking and heading at 10 Hz for every run. |
| `data/best_run_imu.csv` | Raw 200 Hz IMU samples from the best run (run-12), on the corrected run clock. |
| `data/best_run_events.csv` | The obstacles in that run. |

## The exclusion rules

A run is excluded only when something outside the detector went wrong. The rules are in the *Settings* section at the top of the script:

| Rule | Runs affected | Why |
|---|---|---|
| Fewer than 400 IMU samples (2 s of data), or the analysis couldn't run | run-14, run-15 | The sensor kit recorded nothing usable (cable or port problem). |
| Less than 99.9% of the course played | run-4 (29.9%), run-5 (6.2%) | The run was cut short by a watcher crash that has since been fixed. |
| `HARDWARE_FAULT_RUNS = "run-7"` | run-7 | The deck was mounted crooked. Excluded from set C only. |

Results are reported for three sets so you can see what each rule changes:

- **A: every run.** No exclusions; runs with no data count every obstacle as missed.
- **B: excluding system failures.** The main result.
- **C: B without run 7.** A check on how much one faulty run affects the result.

Set B is also split into **tuning runs** (used while adjusting the detection thresholds: the first run, `cli-20261124-173505`, and runs 4–8) and **unseen runs** (9–13, 16, 17). Similar scores on both mean the thresholds weren't just fitted to the tuning runs.

## Figures

| File | Shows |
|---|---|
| `fig1_performance_by_set.png` | Recall and precision for sets A, B and C, with 95% confidence intervals. |
| `fig2_per_run.png` | Recall per run (orange = tuning, blue = unseen) and false alarms per run. |
| `fig3_timing_by_type.png` | How early or late each found obstacle was detected, by type (log scale). |
| `fig4_slope_grade.png` | Measured vs programmed slope grade. |
| `fig5_repeatability.png` | Clock correction and yaw-axis lean for each run: the self-calibration's consistency. |
| `fig6_best_run_traces.png` | Tilt and shaking during the best run, with the course's obstacles marked. |
| `fig7_sync_jolt_raw.png` | Raw gyro signal around the 5 s sync jolt used to line up the clocks. |
| `fig8_distance_error.png` | How far the wheels turned compared with each course's length. |

## Expected output (data as of Dec 1, 2026)

| Set | Found | False alarms | Precision | F1 |
|---|---|---|---|---|
| A | 44/60 (73.3%) | 18 | 71.0% | 0.72 |
| B | 43/46 (93.5%, 95% CI 82–98%) | 8 | 84.3% (95% CI 72–92%) | 0.89 |
| C | 40/42 (95.2%) | 4 | 90.9% | 0.93 |
| B, unseen runs only | 26/28 (92.9%) | 4 | 86.7% | — |

By obstacle type (set B):

| Type | Found | Median timing error |
|---|---|---|
| Cracks | 15/16 | 20 ms |
| Curbs | 12/13 | 95 ms |
| Rough patches | 9/9 | 320 ms |
| Slopes | 7/8 | about 4.4 s late |

Other set B figures: crack size correct 15 of 15; slope direction correct 7 of 7, measured grade about 6.7% against 8%; clock correction 46.3 ± 3.9 ms; yaw-axis lean 22.9 ± 1.9°; distance 13–36% short on every run. All four cross-slopes are *not tested* because the roll servo isn't fitted. If your numbers differ, the data has changed.

## Method notes

- **Recall** = obstacles found ÷ obstacles on the course (not-tested cross-slopes left out).
- **Precision** = obstacles found ÷ (obstacles found + false alarms).
- A crack or curb counts as found if it's detected within ±0.6 s of when the rig played it. A slope or rough patch needs a detection overlapping at least 30% of the zone. Detections that match nothing are false alarms.
- **Confidence intervals** use the Wilson score method (`wilson_ci.m`). The basic ±1.96·SE formula gives ranges above 100% for small samples with rates near 100%, which is the case here.
- **Distance error** comes from the rig's wheel servos, which have no speed feedback and under-travel. The wheel counters measure the real motion, so this is a rig limitation rather than a sensing error.
