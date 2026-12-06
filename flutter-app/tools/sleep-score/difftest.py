"""Differential test: Python port vs the real native code."""
import random
import sys

import native
import port

random.seed(20261207)
bad = 0
checked = 0


def report(kind, detail):
    global bad
    bad += 1
    if bad <= 12:
        print('MISMATCH', kind, detail)


def same(a, b):
    return a == b or (abs(a - b) <= 1e-12 * max(1.0, abs(a), abs(b)))


# ---- 1. sub-scores on dense / boundary grids ---------------------------------
def check_fields(total, c3, c2, seg, snore):
    global checked
    checked += 1
    nat_parts, nat_score = native.from_fields(total, c3, c2, seg, snore)
    p = port.parts(total, c3, c2, seg, snore)
    for k in p:
        if not same(p[k], nat_parts[k]):
            report('part-' + k, (total, c3, c2, seg, snore, p[k], nat_parts[k]))
            return
    if port.final(p) != nat_score:
        report('final', (total, c3, c2, seg, snore, port.final(p), nat_score))


# every integer minute count
for total in range(1, 1500):
    check_fields(total, total // 2, total // 5, 15.0, 0)
# every light/rem count at several totals (percentage curves)
for total in (7, 60, 100, 183, 400, 600, 997):
    for c in range(0, total + 1):
        check_fields(total, c, min(c, total - c), 12.5, 3)
# exact breakpoints and +/- epsilon for seg length
bps = [0, 3.999999, 4, 4.0000001, 5, 6, 10, 15, 20, 25, 29.999999, 30, 30.0000001, 35, 100]
for s in bps:
    check_fields(500, 240, 100, float(s), 0)
for i in range(4001):
    check_fields(500, 240, 100, i / 100.0, 0)
for s in range(0, 120):
    check_fields(500, 240, 100, 15.0, s)
print('field-level cases:', checked, 'mismatches so far:', bad)

# random field combos
for _ in range(20000):
    total = random.randint(1, 1500)
    c3 = random.randint(0, total)
    c2 = random.randint(0, total - c3)
    check_fields(total, c3, c2, random.uniform(0, 45), random.randint(0, 80))
print('after random fields:', checked, 'mismatches:', bad)

# ---- 2. whole pipeline on epoch vectors -------------------------------------


def markov(n):
    stay = [random.uniform(0.6, 0.995) for _ in range(5)]
    cur = random.choice((1, 2, 3, 4))
    out = []
    for _ in range(n):
        out.append(cur)
        if random.random() > stay[cur]:
            cur = random.choice((1, 2, 3, 3, 3, 4))
    return out


def adversarial():
    kind = random.randint(0, 6)
    n = random.randint(1, 120)
    if kind == 0:
        return [3] * n
    if kind == 1:
        return [random.choice((1, 2, 3, 4)) for _ in range(n)]
    if kind == 2:  # runs of exactly 3,4,5 light epochs separated by other stages
        out = []
        for _ in range(random.randint(1, 12)):
            out += [3] * random.choice((1, 2, 3, 4, 5, 6)) + [random.choice((1, 2, 4))]
        return out
    if kind == 3:  # unknown status codes mixed in
        return [random.choice((0, 1, 2, 3, 3, 4, 5, 9, 255)) for _ in range(n)]
    if kind == 4:
        return [4] * n
    if kind == 5:
        return [3] * 4 + [1]
    return [3] * 5 + [4] + [3] * 4


cases = 0
for i in range(6000):
    ep = markov(random.randint(1, 900)) if i % 3 else adversarial()
    snore = random.choice((0, 0, 0, random.randint(0, 60)))
    ns, np_, nscore = native.from_epochs(ep, snore)
    cases += 1
    if ns['total'] <= 0:
        continue  # native divides by zero; the app doesn't score these
    pscore, ps, pp = port.score(ep, snore)
    if ps != ns:
        report('stats', (ep[:30], ps, ns))
        continue
    for k in pp:
        if not same(pp[k], np_[k]):
            report('pipeline-part-' + k, (ep[:30], pp[k], np_[k]))
    if pscore != nscore:
        report('pipeline-score', (len(ep), pscore, nscore))
print('pipeline cases:', cases, 'total mismatches:', bad)
sys.exit(1 if bad else 0)
