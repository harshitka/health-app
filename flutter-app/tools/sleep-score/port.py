"""Pure-Python port of Huawei's tracked-sleep score, mirroring the native
arithmetic exactly (including fused multiply-add where the CPU used it)."""
import math

fma = math.fma  # Python 3.13+


def _curve(points):
    """Piecewise-linear curve; flat outside the first/last point.
    Interpolation uses the same operation order as the native code:
        y0 + ((x - x0) * (y1 - y0)) / (x1 - x0)
    """
    def f(x):
        if x <= points[0][0]:
            return float(points[0][1])
        for (x0, y0), (x1, y1) in zip(points, points[1:]):
            if x < x1:
                return y0 + ((x - x0) * (y1 - y0)) / (x1 - x0)
        return float(points[-1][1])
    return f


# minutes asleep -> score (the native code works in hours: minutes / 60.0)
_TIME_H = [(0, 20), (4, 20), (4.8, 40), (5.6, 60), (6.4, 70), (7.2, 80), (8, 90),
           (8.4, 100), (8.6, 90), (8.8, 80), (9.5, 70), (10, 60)]
_LIGHT = [(0, 20), (5, 20), (10, 40), (15, 60), (20, 70), (30, 80), (40, 90),
          (48, 100), (50, 90), (52, 80), (55, 70), (60, 60), (70, 40)]
_REM = [(0, 40), (5, 60), (10, 70), (15, 80), (20, 90), (22.5, 100), (25, 90),
        (27.5, 80), (30, 70), (32.5, 60), (35, 40), (40, 20)]
_SEG = [(0, 20), (4, 20), (6, 40), (10, 60), (15, 70), (20, 80), (25, 90), (30, 100)]
_SNORE = [(0, 100), (5, 90), (10, 80), (20, 70), (25, 60), (30, 40)]

time_score = _curve(_TIME_H)
light_score = _curve(_LIGHT)
rem_score = _curve(_REM)
seg_score = _curve(_SEG)
snore_score = _curve(_SNORE)


def status_stats(epochs):
    """Port of SleepStatistics::StatusStatistics (statuses 1..4)."""
    c1 = c2 = c3 = c4 = 0
    run = 0           # w15: length of the current run of status 3
    segs = 0          # w13: counted runs
    avg = 0.0         # d0
    prev = 0          # w2
    for cur in epochs:
        if 1 <= cur <= 4:
            if cur == 1:
                c1 += 1
            elif cur == 2:
                c2 += 1
            elif cur == 3:
                c3 += 1
            else:
                c4 += 1
            eff = cur
        else:
            eff = prev  # unknown status behaves like the previous one
        if eff == 3:
            if prev == 3:
                run += 1
            else:
                run = 1
        elif prev == 3 and run >= 4:
            segs += 1
            avg = fma(avg, float(segs - 1), float(run)) / float(segs)
        prev = eff
    return dict(total=c1 + c2 + c3, c3=c3, c2=c2, seg=avg)


def parts(total, c3, c2, seg, snore):
    hours = float(total) / 60.0
    light = float(c3) / float(total) * 100.0
    rem = float(c2) / float(total) * 100.0
    return dict(time=time_score(hours), light=light_score(light), seg=seg_score(seg),
                snore=snore_score(float(snore)), rem=rem_score(rem))


def final(p):
    d = p['light'] * 0.25
    d = fma(p['time'], 0.3, d)
    d = fma(p['seg'], 0.15, d)
    d = fma(p['snore'], 0.2, d)
    d = fma(p['rem'], 0.1, d)
    return int(d + 0.5)


def score(epochs, snore=0):
    s = status_stats(epochs)
    if s['total'] <= 0:
        return None, s, None
    p = parts(s['total'], s['c3'], s['c2'], s['seg'], snore)
    return final(p), s, p
