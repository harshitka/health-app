"""Can fused vs plain arithmetic ever change the final integer score?"""
import itertools
import math

fma = math.fma


def fused(t, l, s, n, r):
    d = l * 0.25
    d = fma(t, 0.3, d)
    d = fma(s, 0.15, d)
    d = fma(n, 0.2, d)
    d = fma(r, 0.1, d)
    return int(d + 0.5)


def plain(t, l, s, n, r):
    d = l * 0.25
    d = t * 0.3 + d
    d = s * 0.15 + d
    d = n * 0.2 + d
    d = r * 0.1 + d
    return int(d + 0.5)


# part scores are multiples of 0.5 in the interesting (tie-prone) cases; use a
# grid of values that curves produce at nice breakpoints plus half steps.
vals = [20 + 2.5 * i for i in range(33)]  # 20, 22.5, ... 100
diff = []
total = 0
for combo in itertools.product(vals[::2], vals[::2], vals[::4], [100, 90, 80, 60, 40], vals[::2]):
    total += 1
    a = fused(*combo)
    b = plain(*combo)
    if a != b:
        diff.append((combo, a, b))
print('combos:', total, ' fused != plain:', len(diff))
for c in diff[:10]:
    print('  ', c)
