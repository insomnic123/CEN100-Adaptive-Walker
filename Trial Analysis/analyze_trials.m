%% ANALYZE_TRIALS  Statistics and figures for the rollator rig trials.
%
%  Reads the datasheets in data/ (made by export_trials.py from the rig's run folders),
%  applies the exclusion rules below, and reports:
%    1. detection performance (recall, precision, F1, 95% Wilson intervals) for
%       A every run, B excluding system failures, C B without hardware-fault runs
%    2. runs used to tune the detection rules vs unseen runs
%    3. performance by obstacle type (timing, crack size, slope grade)
%    4. the best runs
%    5. data integrity and repeatability of the self-calibration
%    6. distance error (a rig limitation, not a sensing one)
%  Tables go to results/, figures (PNG) to figures/, and a text report to results/report.txt.
%
%  Runs on MATLAB Online or desktop MATLAB R2020a or newer, with no toolboxes.
%  Upload this whole folder to MATLAB Drive, open this file and press Run.

clear; clc; close all;
here = fileparts(mfilename('fullpath'));
if isempty(here), here = pwd; end
dataDir = fullfile(here, 'data');
resDir  = fullfile(here, 'results');
figDir  = fullfile(here, 'figures');
if ~exist(resDir, 'dir'), mkdir(resDir); end
if ~exist(figDir, 'dir'), mkdir(figDir); end
reportFile = fullfile(resDir, 'report.txt');
if exist(reportFile, 'file'), delete(reportFile); end
diary(reportFile);

%% Settings: exclusion rules (decided by cause, not by score)
MIN_IMU_SAMPLES     = 400;      % fewer = the sensor kit recorded nothing usable
MIN_PLAYED_PCT      = 99.9;     % less = the run was interrupted (watcher crash, abort)
HARDWARE_FAULT_RUNS = "run-7";  % runs with a known mechanical fault (deck sat crooked)
Z = 1.96;                       % 95% confidence intervals

%% Load the datasheets
runs = readtable(fullfile(dataDir, 'runs_summary.csv'), 'TextType', 'string');
objs = readtable(fullfile(dataDir, 'objects.csv'), 'TextType', 'string');
fas  = readtable(fullfile(dataDir, 'false_alarms.csv'), 'TextType', 'string');
tr   = readtable(fullfile(dataDir, 'traces.csv'), 'TextType', 'string');
imu  = readtable(fullfile(dataDir, 'best_run_imu.csv'));
ev   = readtable(fullfile(dataDir, 'best_run_events.csv'), 'TextType', 'string');

% runs without sensor data have blank scores: they count as all missed, no detections
for v = ["found", "false_alarms", "wrong_type"]
    x = runs.(char(v)); x(isnan(x)) = 0; runs.(char(v)) = x;
end

%% Apply the exclusion rules
noData      = runs.imu_samples < MIN_IMU_SAMPLES | runs.analysis_ok == 0;
interrupted = ~noData & runs.played_pct < MIN_PLAYED_PCT;
hwFault     = ismember(runs.run, HARDWARE_FAULT_RUNS);
runs.exclusion = repmat("", height(runs), 1);
runs.exclusion(noData)      = "no sensor data recorded";
runs.exclusion(interrupted) = "run interrupted (software fault)";
runs.exclusion(hwFault & ~noData & ~interrupted) = "hardware fault (sensitivity set C only)";

setA = true(height(runs), 1);
setB = ~noData & ~interrupted;
setC = setB & ~hwFault;

fprintf('ROLLATOR RIG TRIAL ANALYSIS\n===========================\n');
fprintf('%d runs with sensor files; %d complete and recorded (set B)\n\n', height(runs), sum(setB));
fprintf('Excluded runs:\n');
ex = runs(runs.exclusion ~= "", {'run', 'played_pct', 'imu_samples', 'exclusion'});
disp(ex);

%% 1. Detection performance for sets A, B and C
names = ["A: every run", "B: excluding system failures", "C: B without hardware faults"];
masks = {setA, setB, setC};
S = table();
for i = 1:3
    s = detectionStats(runs, masks{i}, Z);
    s.set = names(i);
    S = [S; struct2table(s)]; %#ok<AGROW>
end
S = movevars(S, 'set', 'Before', 1);
fprintf('\n1. DETECTION PERFORMANCE\n');
for i = 1:height(S)
    fprintf(['%-30s runs %2d | found %d/%d = %5.1f%% (CI %4.1f-%4.1f%%) | false alarms %d (%.2f/run)' ...
             ' | precision %5.1f%% (CI %4.1f-%4.1f%%) | F1 %.2f | perfect runs %d\n'], ...
        S.set(i), S.runs(i), S.found(i), S.tested(i), 100*S.recall(i), 100*S.recall_lo(i), 100*S.recall_hi(i), ...
        S.false_alarms(i), S.fa_per_run(i), 100*S.precision(i), 100*S.precision_lo(i), 100*S.precision_hi(i), ...
        S.f1(i), S.perfect_runs(i));
end
writetable(S, fullfile(resDir, 'performance_by_set.csv'));

%% 2. Tuning runs vs unseen runs (set B)
T2 = table();
grp = {setB & runs.used_for_tuning == 1, setB & runs.used_for_tuning == 0};
gname = ["runs used for tuning", "unseen runs (held out)"];
for i = 1:2
    s = detectionStats(runs, grp{i}, Z);
    s.group = gname(i);
    T2 = [T2; struct2table(s)]; %#ok<AGROW>
end
T2 = movevars(T2, 'group', 'Before', 1);
fprintf('\n2. TUNING vs UNSEEN RUNS (set B)\n');
for i = 1:height(T2)
    fprintf('%-24s runs %d | recall %5.1f%% (%d/%d) | precision %5.1f%% | F1 %.2f\n', T2.group(i), T2.runs(i), ...
        100*T2.recall(i), T2.found(i), T2.tested(i), 100*T2.precision(i), T2.f1(i));
end
writetable(T2, fullfile(resDir, 'tuning_vs_unseen.csv'));

%% 3. By obstacle type (set B)
ob = objs(ismember(objs.run, runs.run(setB)), :);
types = ["crack", "curb", "rough", "slope", "cross"];
P = table();
for t = types
    o = ob(ob.type == t, :);
    tested = o.status ~= "not tested";
    found  = o.status == "found";
    tm = abs(o.timing_ms(found & ~isnan(o.timing_ms)));
    row.type = t;
    row.tested = sum(tested);
    row.found = sum(found);
    row.not_tested = sum(~tested);
    [lo, hi] = wilson_ci(sum(found), sum(tested), Z);
    row.recall = sum(found) / max(1, sum(tested));
    row.recall_lo = lo; row.recall_hi = hi;
    row.timing_median_ms = medianOrNaN(tm);
    row.timing_mean_ms = meanOrNaN(tm);
    row.timing_max_ms = maxOrNaN(tm);
    P = [P; struct2table(row)]; %#ok<AGROW>
end
fprintf('\n3. BY OBSTACLE TYPE (set B)\n');
for i = 1:height(P)
    if P.tested(i) == 0
        fprintf('%-6s not tested in %d cases (needs the roll servo)\n', P.type(i), P.not_tested(i));
    else
        fprintf('%-6s found %2d/%2d = %5.1f%% | |timing| median %6.0f ms, mean %6.0f ms, max %6.0f ms\n', ...
            P.type(i), P.found(i), P.tested(i), 100*P.recall(i), P.timing_median_ms(i), P.timing_mean_ms(i), P.timing_max_ms(i));
    end
end
writetable(P, fullfile(resDir, 'performance_by_type.csv'));

cr = ob(ob.type == "crack" & ob.status == "found", :);
fprintf('Crack size (small/large) correct: %d of %d found cracks\n', sum(cr.crack_size_correct == 1), height(cr));
sl = ob(ob.type == "slope" & ob.status == "found" & ~isnan(ob.measured_pct), :);
if ~isempty(sl)
    fprintf(['Slope grade: course %s%% -> measured mean %.1f%% (range %.1f-%.1f%%), ' ...
             'ratio %.2f; direction correct %d of %d\n'], ...
        strjoin(string(unique(sl.course_pct))', '/'), mean(sl.measured_pct), min(sl.measured_pct), max(sl.measured_pct), ...
        mean(sl.measured_pct ./ sl.course_pct), sum(sign(sl.measured_pct) == sign(sl.course_pct)), height(sl));
end
fb = fas(ismember(fas.run, runs.run(setB)), :);
if ~isempty(fb)
    [k, ~, idx] = unique(fb.kind);
    fprintf('False alarms by kind (set B): ');
    for i = 1:numel(k), fprintf('%s %d  ', k(i), sum(idx == i)); end
    fprintf('\n');
end

%% 4. Per-run results and the best runs (set B)
R = runs(setB, {'run', 'course', 'used_for_tuning', 'time_scale', 'objects_tested', 'found', ...
                'false_alarms', 'not_tested', 'mean_abs_timing_ms', 'distance_err_pct'});
R.recall = R.found ./ R.objects_tested;
key = [-R.recall, R.false_alarms, fillNaN(R.mean_abs_timing_ms, 1e9)];
[~, order] = sortrows(key);
R = R(order, :);
fprintf('\n4. RUNS, BEST FIRST (set B)\n');
disp(R(:, {'run', 'course', 'found', 'objects_tested', 'false_alarms', 'not_tested', 'mean_abs_timing_ms', 'used_for_tuning'}));
fprintf('Best five: %s\n', strjoin(R.run(1:min(5, height(R)))', ', '));
writetable(R, fullfile(resDir, 'runs_ranked.csv'));

%% 5. Data integrity and repeatability (set B)
B = runs(setB, :);
fprintf('\n5. DATA INTEGRITY AND REPEATABILITY (set B)\n');
fprintf('IMU samples recorded: %d over %d runs; received %.2f-%.2f%% of expected; largest gap %d ms (5 ms expected); rate %.1f-%.1f Hz\n', ...
    sum(B.imu_samples), height(B), min(B.samples_kept_pct), max(B.samples_kept_pct), max(B.max_gap_ms), ...
    min(B.imu_rate_hz), max(B.imu_rate_hz));
fprintf('Clock correction at the sync jolt: %.1f +/- %.1f ms (mean +/- SD)\n', mean(B.sync_offset_ms), std(B.sync_offset_ms));
fprintf('Estimated yaw-axis lean:           %.1f +/- %.1f deg\n', mean(B.yaw_axis_lean_deg), std(B.yaw_axis_lean_deg));
fprintf('Gyro noise at rest:                median %.2f deg/s (range %.2f-%.2f)\n', median(B.gyro_noise_dps), ...
    min(B.gyro_noise_dps), max(B.gyro_noise_dps));
fprintf('Sync flick size felt:              %.1f +/- %.1f deg (10 deg commanded)\n', mean(B.sync_flick_deg), std(B.sync_flick_deg));

%% 6. Distance (rig limitation: open-loop wheel servos)
q = quartiles(B.distance_err_pct);
fprintf('\n6. DISTANCE: wheels turned %.1f%% vs the course on median (quartiles %.1f%% to %.1f%%, range %.1f%% to %.1f%%)\n', ...
    q(2), q(1), q(3), min(B.distance_err_pct), max(B.distance_err_pct));
fprintf('   The notch counts track the real wheel motion; the error is the servos driving short.\n');
diary off;

%% Figures
col.A = [0.55 0.55 0.55]; col.B = [0.15 0.45 0.75]; col.C = [0.10 0.60 0.40];
col.tune = [0.85 0.55 0.15]; col.unseen = [0.15 0.45 0.75];

% F1: recall and precision with 95% intervals, sets A/B/C
f = figure('Color', 'w', 'Position', [100 100 760 420]);
vals = [S.recall S.precision] * 100;
lo = [S.recall - S.recall_lo, S.precision - S.precision_lo] * 100;
hi = [S.recall_hi - S.recall, S.precision_hi - S.precision] * 100;
b = bar(categorical(["A every run", "B no system failures", "C no hardware faults"], ...
        ["A every run", "B no system failures", "C no hardware faults"]), vals, 'grouped');
b(1).FaceColor = col.B; b(2).FaceColor = col.C;
hold on
for k = 1:2
    errorbar(b(k).XEndPoints, vals(:, k), lo(:, k), hi(:, k), 'k', 'LineStyle', 'none', 'LineWidth', 1);
    text(b(k).XEndPoints, vals(:, k) + hi(:, k) + 2, compose('%.1f%%', vals(:, k)), ...
        'HorizontalAlignment', 'center', 'FontSize', 9);
end
ylim([0 110]); ylabel('%'); legend(["Recall (obstacles found)", "Precision (detections that were real)"], 'Location', 'southoutside', 'Orientation', 'horizontal');
title('Detection performance with 95% confidence intervals'); box off
saveFig(f, figDir, 'fig1_performance_by_set');

% F2: per-run recall and false alarms, tuning vs unseen
f = figure('Color', 'w', 'Position', [100 100 900 420]);
Rr = runs(setB, :); [~, o] = sort(Rr.run); Rr = Rr(o, :);
x = categorical(Rr.run, Rr.run);
rec = 100 * Rr.found ./ Rr.objects_tested;
b = bar(x, rec, 'FaceColor', 'flat');
for i = 1:height(Rr)
    if Rr.used_for_tuning(i) == 1, b.CData(i, :) = col.tune; else, b.CData(i, :) = col.unseen; end
end
hold on
yyaxis right
plot(x, Rr.false_alarms, 'kd', 'MarkerFaceColor', 'k', 'MarkerSize', 7);
ylabel('False alarms'); ylim([0 max(5, max(Rr.false_alarms) + 1)]);
yyaxis left
ylabel('Recall (%)'); ylim([0 110]);
title('Per run: recall (bars; orange = used for tuning, blue = unseen) and false alarms (diamonds)');
box off
saveFig(f, figDir, 'fig2_per_run');

% F3: timing error by obstacle type
f = figure('Color', 'w', 'Position', [100 100 760 420]);
fo = ob(ob.status == "found" & ~isnan(ob.timing_ms), :);
typeOrder = ["crack", "curb", "rough", "slope"];
fo = fo(ismember(fo.type, typeOrder), :);
[~, xi] = ismember(fo.type, typeOrder);
boxchart(xi, abs(fo.timing_ms) + 1, 'BoxFaceColor', col.B, 'MarkerStyle', 'none');
hold on
rng(1);
jit = (rand(height(fo), 1) - 0.5) * 0.3;
scatter(xi + jit, abs(fo.timing_ms) + 1, 18, 'k', 'filled', 'MarkerFaceAlpha', 0.5);
xticks(1:numel(typeOrder)); xticklabels(typeOrder); xlim([0.5 numel(typeOrder) + 0.5]);
set(gca, 'YScale', 'log'); ylabel('|Timing error| + 1 (ms, log scale)');
title('How early or late each obstacle was felt (set B)'); box off
saveFig(f, figDir, 'fig3_timing_by_type');

% F4: slope grade measured vs commanded
if ~isempty(sl)
    f = figure('Color', 'w', 'Position', [100 100 520 460]);
    scatter(sl.course_pct, sl.measured_pct, 50, col.B, 'filled'); hold on
    m = max([sl.course_pct; sl.measured_pct]) * 1.2;
    plot([0 m], [0 m], 'k--');
    xlim([0 m]); ylim([0 m]); axis square
    xlabel('Course grade (%)'); ylabel('Measured grade (%)');
    title('Slope grade: measured vs course'); legend(["runs", "perfect agreement"], 'Location', 'northwest'); box off
    saveFig(f, figDir, 'fig4_slope_grade');
end

% F5: repeatability of the self-calibration
f = figure('Color', 'w', 'Position', [100 100 900 380]);
tiledlayout(1, 2, 'TileSpacing', 'compact');
nexttile; plotRepeat(B.run, B.sync_offset_ms, 'Clock correction at sync jolt (ms)', col.B);
nexttile; plotRepeat(B.run, B.yaw_axis_lean_deg, 'Estimated yaw-axis lean (deg)', col.C);
saveFig(f, figDir, 'fig5_repeatability');

% F6: best run, tilt and shaking felt vs the course
bestRun = R.run(1);
tb = tr(tr.run == bestRun, :);
f = figure('Color', 'w', 'Position', [100 100 1000 460]);
tiledlayout(2, 1, 'TileSpacing', 'compact');
nexttile; hold on
shadeEvents(ev, [min(tb.tilt_deg) - 1, max(tb.tilt_deg) + 1]);
plot(tb.t_s, tb.tilt_deg, 'k', 'LineWidth', 1);
ylabel('Tilt (deg)'); title(sprintf('Best run (%s): what the kit felt; shaded/marked = course objects', bestRun)); box off
nexttile; hold on
shadeEvents(ev, [0, max(tb.shake_dps) * 1.1 + eps]);
plot(tb.t_s, tb.shake_dps, 'Color', [0.6 0.4 0.1], 'LineWidth', 1);
ylabel('Shaking (deg/s)'); xlabel('Run time (s)'); box off
saveFig(f, figDir, 'fig6_best_run_traces');

% F7: the sync jolt in the raw IMU data
f = figure('Color', 'w', 'Position', [100 100 760 380]);
w = imu.t_s >= 4.5 & imu.t_s <= 5.6;
gmag = sqrt(imu.gx_dps.^2 + imu.gy_dps.^2 + imu.gz_dps.^2);
plot(imu.t_s(w), gmag(w), 'k', 'LineWidth', 1); hold on
xline(5.0, 'r--', 'commanded sync jolt (5.000 s)', 'LabelVerticalAlignment', 'middle');
xlabel('Run time (s)'); ylabel('Gyro magnitude (deg/s)');
title(sprintf('Raw IMU at the sync jolt (%s, 200 Hz)', bestRun)); box off
saveFig(f, figDir, 'fig7_sync_jolt_raw');

% F8: distance error per run (rig limitation)
f = figure('Color', 'w', 'Position', [100 100 900 380]);
bar(categorical(B.run, B.run), B.distance_err_pct, 'FaceColor', [0.6 0.6 0.6]);
ylabel('Wheels turned vs course (%)'); yline(0, 'k-');
title('Distance: the open-loop wheel servos drive short (not a sensing error)'); box off
saveFig(f, figDir, 'fig8_distance_error');

fprintf('\nDone. Report: results/report.txt; tables: results/*.csv; figures: figures/*.png\n');

%% ---------------------------------------------------------------- local functions
function s = detectionStats(runs, mask, z)
% Recall = found / objects the rig could produce; precision = found / (found + false alarms).
tested = runs.objects_on_course(mask);
found = runs.found(mask);
fa = runs.false_alarms(mask);
s.runs = sum(mask);
s.tested = sum(tested);
s.found = sum(found);
s.wrong_type = sum(runs.wrong_type(mask));
s.false_alarms = sum(fa);
s.fa_per_run = s.false_alarms / max(1, s.runs);
s.recall = s.found / max(1, s.tested);
[s.recall_lo, s.recall_hi] = wilson_ci(s.found, s.tested, z);
s.precision = s.found / max(1, s.found + s.false_alarms);
[s.precision_lo, s.precision_hi] = wilson_ci(s.found, s.found + s.false_alarms, z);
s.f1 = 2 * s.recall * s.precision / max(eps, s.recall + s.precision);
perRun = found ./ max(1, tested);
s.per_run_recall_median = median(perRun);
s.perfect_runs = sum(found == tested & fa == 0 & tested > 0);
end

function x = fillNaN(x, v)
x(isnan(x)) = v;
end

function m = medianOrNaN(x)
if isempty(x), m = NaN; else, m = median(x); end
end

function m = meanOrNaN(x)
if isempty(x), m = NaN; else, m = mean(x); end
end

function m = maxOrNaN(x)
if isempty(x), m = NaN; else, m = max(x); end
end

function q = quartiles(x)
% 25th/50th/75th percentiles by linear interpolation (no toolbox needed)
x = sort(x(~isnan(x)));
n = numel(x);
q = zeros(1, 3);
p = [0.25 0.5 0.75];
for i = 1:3
    h = (n - 1) * p(i) + 1;
    lo = floor(h); hi = ceil(h);
    q(i) = x(lo) + (h - lo) * (x(hi) - x(lo));
end
end

function plotRepeat(names, v, label, c)
x = categorical(names, names);
plot(x, v, 'o', 'MarkerFaceColor', c, 'MarkerEdgeColor', c); hold on
m = mean(v); sd = std(v);
yline(m, '-', sprintf('mean %.1f', m)); yline(m + sd, ':'); yline(m - sd, ':');
ylabel(label); title(sprintf('%s: %.1f \\pm %.1f', label, m, sd), 'FontWeight', 'normal'); box off
end

function shadeEvents(ev, yl)
colors = struct('crack', [0.95 0.55 0.2], 'curb', [0.9 0.3 0.3], 'slope', [0.4 0.75 0.85], ...
                'rough', [0.75 0.6 0.3], 'cross', [0.6 0.5 0.8]);
for i = 1:height(ev)
    c = colors.(char(ev.type(i)));
    if ~isnan(ev.truth_t1_s(i))
        patch([ev.truth_t_s(i) ev.truth_t1_s(i) ev.truth_t1_s(i) ev.truth_t_s(i)], [yl(1) yl(1) yl(2) yl(2)], ...
              c, 'FaceAlpha', 0.2, 'EdgeColor', 'none');
    else
        xline(ev.truth_t_s(i), '-', 'Color', c, 'LineWidth', 1.5);
    end
end
ylim(yl);
end

function saveFig(f, figDir, name)
exportgraphics(f, fullfile(figDir, [name '.png']), 'Resolution', 150);
end
