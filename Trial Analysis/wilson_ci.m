function [lo, hi] = wilson_ci(k, n, z)
%WILSON_CI  Wilson score confidence interval for a proportion: k successes out of n.
%   [lo, hi] = wilson_ci(k, n)     95% interval (z = 1.96)
%   [lo, hi] = wilson_ci(k, n, z)  another level, e.g. z = 1.645 for 90%
%   The basic p +/- z*SE formula can give ranges above 100% when n is small and
%   the rate is near 100% (as in these trials); the Wilson interval can't.
%
%   lo, hi = ( p + z^2/(2n) -/+ z*sqrt( p(1-p)/n + z^2/(4n^2) ) ) / ( 1 + z^2/n )
if nargin < 3
    z = 1.96;
end
if n <= 0   % nothing tested: no interval
    lo = NaN; hi = NaN;
    return
end
p = k / n;                                         % observed proportion
d = 1 + z^2 / n;
c = (p + z^2 / (2 * n)) / d;                       % centre of the interval
h = z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)) / d;   % half its width
lo = max(0, c - h);
hi = min(1, c + h);
end
