function [lo, hi] = wilson_ci(k, n, z)
%WILSON_CI  Wilson score confidence interval for a proportion k/n.
%   [lo, hi] = wilson_ci(k, n) gives the 95% interval (z = 1.96).
%   [lo, hi] = wilson_ci(k, n, z) uses another z (e.g. 1.645 for 90%).
%   Unlike the textbook normal approximation, it behaves well for small n
%   and for proportions near 0 or 1, which is the situation in these trials.
if nargin < 3
    z = 1.96;
end
if n <= 0
    lo = NaN; hi = NaN;
    return
end
p = k / n;
d = 1 + z^2 / n;
c = (p + z^2 / (2 * n)) / d;
h = z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)) / d;
lo = max(0, c - h);
hi = min(1, c + h);
end
