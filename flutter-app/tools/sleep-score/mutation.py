"""Mutation check: the differential test must fail when the port is wrong."""
import random

import native
import port

random.seed(1)


def mismatches(n=3000):
    bad = 0
    for _ in range(n):
        total = random.randint(1, 1500)
        c3 = random.randint(0, total)
        c2 = random.randint(0, total - c3)
        seg = random.uniform(0, 45)
        snore = random.randint(0, 80)
        _, nat = native.from_fields(total, c3, c2, seg, snore)
        if port.final(port.parts(total, c3, c2, seg, snore)) != nat:
            bad += 1
    return bad


print('baseline (should be 0):', mismatches())

orig_final = port.final
# 1. weights off by 0.01
def f1(p):
    d = p['light'] * 0.25
    d = port.fma(p['time'], 0.31, d)
    d = port.fma(p['seg'], 0.15, d)
    d = port.fma(p['snore'], 0.2, d)
    d = port.fma(p['rem'], 0.1, d)
    return int(d + 0.5)
port.final = f1
print('weight 0.31 instead of 0.30   ->', mismatches(), 'mismatches')

# 2. no fused multiply-add (plain arithmetic) -- tests tie behaviour
def f2(p):
    d = p['light'] * 0.25
    d = p['time'] * 0.3 + d
    d = p['seg'] * 0.15 + d
    d = p['snore'] * 0.2 + d
    d = p['rem'] * 0.1 + d
    return int(d + 0.5)
port.final = f2
print('plain math instead of fma     ->', mismatches(), 'mismatches')
port.final = orig_final

# 3. one breakpoint moved
orig = port.light_score
port.light_score = port._curve([(0, 20), (5, 20), (10, 40), (15, 60), (20, 70), (30, 80),
                                (40, 90), (47, 100), (50, 90), (52, 80), (55, 70),
                                (60, 60), (70, 40)])
print('light peak at 47 instead of 48->', mismatches(), 'mismatches')
port.light_score = orig

# 4. rounding: truncate instead of round
def f4(p):
    d = p['light'] * 0.25
    d = port.fma(p['time'], 0.3, d)
    d = port.fma(p['seg'], 0.15, d)
    d = port.fma(p['snore'], 0.2, d)
    d = port.fma(p['rem'], 0.1, d)
    return int(d)
port.final = f4
print('truncate instead of round     ->', mismatches(), 'mismatches')
port.final = orig_final
print('restored (should be 0):', mismatches())
