"""Exports every recorded rig run into plain CSV datasheets for the MATLAB analysis.

    cd "Trial Analysis"
    python export_trials.py            # re-scores each run with the current pipeline, then exports
    python export_trials.py --no-rescore

Writes into data/:
  runs_summary.csv  one row per run: completeness, scores, timing, data quality, self-calibration
  objects.csv       one row per course object per run: what it was, when, found or not, timing error
  false_alarms.csv  one row per detection that matched nothing on the course
  traces.csv        10 Hz tilt / shake / heading traces of every scored run (for plots)
  best_run_imu.csv  raw IMU samples (in g and deg/s, on the run clock) of the best run
  best_run_events.csv  that run's course objects on the run clock
Run it after new trials; then re-upload data/ and re-run analyze_trials.m.
"""
from __future__ import annotations

import csv
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
RIG = HERE.parent / "Rollator Rig"
RUNS = RIG / "data" / "runs"
OUT = HERE / "data"
sys.path.insert(0, str(RIG / "pipeline"))

# Runs whose analysis was used to tune the detection rules (24 Nov). Everything else is unseen data.
TUNING_RUNS = {"cli-20261124-173505", "run-4", "run-5", "run-6", "run-7", "run-8"}
MIN_IMU_SAMPLES = 400


def label_type(o):
    return {"crack": "crack", "curb": "curb", "slope": "slope", "cross": "cross", "rough": "rough"}[o["type"]]


def main(rescore: bool = True) -> None:
    from rig.score import analyse_run                      # the same analysis the website shows
    from rig.process import load, clock
    OUT.mkdir(exist_ok=True)
    runs, objects, fas, traces = [], [], [], []
    for d in sorted(p for p in RUNS.iterdir() if p.is_dir()):
        if not (d / "imu.csv").exists() or not (d / "truth.json").exists():
            continue                                          # rig-only runs from before the sensor kit
        truth = json.loads((d / "truth.json").read_text())
        n_imu = max(0, sum(1 for _ in open(d / "imu.csv")) - 1)
        log = list(csv.DictReader(open(d / "rig_log.csv"))) if (d / "rig_log.csv").exists() else []
        route = float(truth.get("route_length_m", 0))
        played = float(log[-1]["s"]) if log else 0.0
        row = {"run": d.name, "recorded": "cli" if d.name.startswith("cli") else "website",
               "used_for_tuning": int(d.name in TUNING_RUNS), "course": truth["course"].get("name", ""),
               "time_scale": truth.get("time_scale"), "route_m": round(route, 2),
               "played_pct": round(100 * played / route, 1) if route else 0,
               "imu_samples": n_imu, "has_roll_servo": int(bool(truth.get("has_roll_servo"))),
               # objects the rig can produce (cross-slopes need the roll servo): counted as missed
               # in the "every run" statistics even when no sensor data was recorded
               "objects_on_course": sum(1 for o in truth["objects"]
                                        if o["type"] != "cross" or truth.get("has_roll_servo"))}
        res = None
        if n_imu >= MIN_IMU_SAMPLES:
            res = analyse_run(d) if rescore else json.loads((d / "results.json").read_text())
        if not res or not res.get("ok"):
            row["analysis_ok"] = 0
            row["analysis_message"] = (res or {}).get("message", f"only {n_imu} IMU samples")
            runs.append(row)
            continue
        s, imu = res["summary"], res["imu"]
        esp = [int(r["esp_ms"]) for r in csv.DictReader(open(d / "imu.csv"))]
        gaps = [b - a for a, b in zip(esp, esp[1:])]
        expected = (esp[-1] - esp[0]) / 5 + 1
        row.update({
            "analysis_ok": 1, "analysis_message": "",
            "objects_tested": s["objects"], "found": s["found"], "wrong_type": s["wrong_type"],
            "missed": s["missed"], "false_alarms": s["false_alarms"], "not_tested": s.get("not_tested", 0),
            "mean_abs_timing_ms": s["mean_timing_ms"] if s["mean_timing_ms"] is not None else "",
            "distance_m": s["distance_m"], "distance_err_pct": s["distance_error_pct"],
            "sync_offset_ms": res["alignment"]["sync_offset_ms"], "imu_rate_hz": imu["rate_hz"],
            "samples_kept_pct": round(100 * len(esp) / expected, 3), "max_gap_ms": max(gaps),
            "gyro_noise_dps": imu["noise_dps"], "yaw_axis_lean_deg": imu.get("yaw_axis_lean_deg", ""),
            "imu_mount_tilt_deg": imu["mount_tilt_deg"], "sync_flick_deg": imu["sync_deg"],
            "sync_peak_dps": imu["sync_peak_dps"]})
        runs.append(row)
        course_objs = {o.get("id"): o for o in truth["objects"]}
        for o in res["objects"]:
            src = course_objs.get(o.get("id"), {})
            course_pct = src.get("grade_pct", src.get("tilt_pct", ""))
            size_ok = ""
            if o["type"] == "crack" and o["status"] == "found":
                size_ok = int("size read as" not in (o.get("note") or ""))
            objects.append({
                "run": d.name, "type": o["type"], "label": o["label"], "status": o["status"],
                "severity_or_level": src.get("severity", src.get("level", src.get("height", ""))),
                "truth_t_s": o.get("t", o.get("t0", "")), "truth_t1_s": o.get("t1", ""),
                "detected_t_s": o.get("detected_t", o.get("detected_t0", "")),
                "timing_ms": o.get("timing_ms", ""), "course_pct": course_pct,
                "measured_pct": o.get("measured_pct", ""), "crack_size_correct": size_ok,
                "note": o.get("note", "")})
        for f in res["false_alarms"]:
            fas.append({"run": d.name, "kind": f["kind"], "t_s": f.get("t", f.get("t0")),
                        "t1_s": f.get("t1", ""), "detail": f.get("severity", f.get("level", f.get("grade_pct", "")))})
        tr = res["traces"]
        for i in range(len(tr["t"])):
            traces.append({"run": d.name, "t_s": tr["t"][i], "tilt_deg": tr["tilt_deg"][i],
                           "shake_dps": tr["shake_dps"][i], "heading_deg": tr["heading_deg"][i]})

    def write(name, rows, fields=None):
        fields = fields or list(dict.fromkeys(k for r in rows for k in r))
        with open(OUT / name, "w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=fields)
            w.writeheader()
            for r in rows:
                w.writerow({k: r.get(k, "") for k in fields})
    write("runs_summary.csv", runs)
    write("objects.csv", objects)
    write("false_alarms.csv", fas, ["run", "kind", "t_s", "t1_s", "detail"])
    write("traces.csv", traces)

    # raw IMU of the best complete run: all objects found, fewest false alarms, best timing
    ok = [r for r in runs if r.get("analysis_ok") and r["played_pct"] >= 99.9 and r["objects_tested"]]
    best = sorted(ok, key=lambda r: (-r["found"] / r["objects_tested"], r["false_alarms"],
                                     r["mean_abs_timing_ms"] if r["mean_abs_timing_ms"] != "" else 1e9))[0]
    d = RUNS / best["run"]
    data = load(d)
    shift, _ = clock(data)
    off = best["sync_offset_ms"] / 1000
    with open(OUT / "best_run_imu.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["t_s", "ax_g", "ay_g", "az_g", "gx_dps", "gy_dps", "gz_dps"])
        for e, a, g in zip(data["esp"], data["acc"], data["gyr"]):
            w.writerow([round(e / 1000 + shift - off, 4), *(round(x, 4) for x in a), *(round(x, 3) for x in g)])
    write("best_run_events.csv", [o for o in objects if o["run"] == best["run"]])
    print(f"exported {len(runs)} runs, {len(objects)} objects, {len(fas)} false alarms; best run = {best['run']}")


if __name__ == "__main__":
    main(rescore="--no-rescore" not in sys.argv)
