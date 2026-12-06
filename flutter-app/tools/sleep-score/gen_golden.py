"""Generate test/fixtures/sleep_score_golden.json from Huawei's native code.

Every expected value comes from the native library (via the emulator), except
the `fma` section, which is Python's math.fma (a reference fused multiply-add).
"""
import itertools
import os
import json
import math
import random
import sqlite3
import sys

import native
import port

random.seed(424242)


def rle(epochs):
    out = []
    for s, g in itertools.groupby(epochs):
        out.append([s, len(list(g))])
    return out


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
    kind = random.randint(0, 5)
    n = random.randint(1, 100)
    if kind == 0:
        return [3] * n
    if kind == 1:
        return [random.choice((1, 2, 3, 4)) for _ in range(n)]
    if kind == 2:
        out = []
        for _ in range(random.randint(1, 12)):
            out += [3] * random.choice((1, 2, 3, 4, 5, 6)) + [random.choice((1, 2, 4))]
        return out
    if kind == 3:
        return [random.choice((0, 1, 2, 3, 3, 4, 5, 9, 255)) for _ in range(n)]
    if kind == 4:
        return [3] * 4 + [1]
    return [3] * 5 + [4] + [3] * 4


cases = []


def add_case(label, epochs, snore=0):
    stats, parts, score = native.from_epochs(epochs, snore)
    if stats['total'] <= 0:
        return
    cases.append(dict(label=label, epochs=rle(epochs), snore=snore, stats=stats,
                      parts=parts, score=score))


for i in range(260):
    add_case('markov', markov(random.randint(30, 900)), random.choice((0, 0, 0, random.randint(0, 60))))
for i in range(60):
    add_case('adversarial', adversarial(), random.choice((0, 5, 12)))

# the user's real nights and naps
OURS_TO_HW = {0: 4, 1: 2, 2: 3, 3: 1}
db = sqlite3.connect(os.environ['SLEEP_DB'])  # copy of the app's watch_health.db
for start, end, raw in db.execute('select start, end_ts, json from sleep order by start'):
    rec = json.loads(raw)
    t0, t1 = rec['enter_sleep_stamp'], rec['exit_sleep_stamp']
    st = [(s['timestamp'], s['value']) for s in rec.get('states', [])]
    if not st:
        continue
    ep = []
    for m in range((t1 - t0) // 60):
        t = t0 + m * 60
        v = st[0][1]
        for ts, val in st:
            if ts <= t:
                v = val
        ep.append(OURS_TO_HW.get(v, 4))
    add_case('real-night' if not rec.get('type') else 'real-nap', ep, 0)

# full sleep records with anonymised (shifted) timestamps, to test the
# record -> per-minute stages step in the app
records = []
SHIFT_BASE = 1_600_000_020 - (1_600_000_020 % 60)
for start, end, raw in db.execute('select start, end_ts, json from sleep order by start'):
    rec = json.loads(raw)
    st = rec.get('states', [])
    if not st:
        continue
    t0 = rec['enter_sleep_stamp']
    off = SHIFT_BASE - t0
    shifted = dict(rec)
    shifted['enter_sleep_stamp'] = t0 + off
    shifted['exit_sleep_stamp'] = rec['exit_sleep_stamp'] + off
    shifted['states'] = [dict(timestamp=x['timestamp'] + off, value=x['value']) for x in st]
    ep = []
    for m in range((rec['exit_sleep_stamp'] - t0) // 60):
        t = t0 + m * 60
        v = st[0]['value']
        for x in st:
            if x['timestamp'] <= t:
                v = x['value']
        ep.append(OURS_TO_HW.get(v, 4))
    stats, parts, score = native.from_epochs(ep, 0)
    records.append(dict(raw=shifted, epochs=rle(ep), is_nap=bool(rec.get('type')),
                        stats=stats, parts=parts, score=score))

# part-level boundary cases set directly through the statistics fields
fields = []
for total in (60, 100, 183, 240, 288, 400, 480, 504, 570, 600, 640, 1000):
    for c3p in (0, 5, 10, 15, 20, 30, 40, 48, 50, 52, 55, 60, 70, 80):
        c3 = round(total * c3p / 100)
        c2 = round(total * random.choice((0, 5, 10, 22, 25, 35, 40)) / 100)
        if c3 + c2 > total:
            c2 = total - c3
        fields.append((total, c3, c2, random.choice((0.0, 4.0, 5.0, 10.0, 17.5, 25.0, 30.0, 33.3)),
                       random.choice((0, 2, 5, 10, 25, 30, 99))))
for _ in range(120):
    total = random.randint(1, 1500)
    c3 = random.randint(0, total)
    c2 = random.randint(0, total - c3)
    fields.append((total, c3, c2, random.uniform(0, 45), random.randint(0, 80)))
field_cases = []
for total, c3, c2, seg, snore in fields:
    parts, score = native.from_fields(total, c3, c2, seg, snore)
    field_cases.append(dict(total=total, c3=c3, c2=c2, seg=seg, snore=snore,
                            parts=parts, score=score))

# fused multiply-add reference triples (random + tie-prone)
fma_cases = []
for _ in range(3000):
    a, b, c = (random.uniform(-100, 100) for _ in range(3))
    fma_cases.append([a, b, c, math.fma(a, b, c)])
for _ in range(3000):
    a = 20 + 0.25 * random.randint(0, 320)
    b = random.choice((0.3, 0.15, 0.2, 0.1))
    c = 20 + 0.25 * random.randint(0, 320) * 0.25
    fma_cases.append([a, b, c, math.fma(a, b, c)])

out = dict(
    note='Generated from Huawei Health libDetailSleepJni.so (arm64) run in an emulator; '
         'see tools/sleep-score/README.md. fma values are Python math.fma.',
    pipeline=cases, fields=field_cases, fma=fma_cases, records=records)
path = sys.argv[1]
json.dump(out, open(path, 'w'), separators=(',', ':'))
print(len(records), 'records;', len(cases), 'pipeline cases,', len(field_cases), 'field cases,', len(fma_cases), 'fma cases ->', path)

# sanity: the port agrees with every golden case
bad = 0
for c in cases:
    ep = [s for s, n in c['epochs'] for _ in range(n)]
    sc, st, pp = port.score(ep, c['snore'])
    if sc != c['score'] or st != c['stats']:
        bad += 1
for c in field_cases:
    if port.final(port.parts(c['total'], c['c3'], c['c2'], c['seg'], c['snore'])) != c['score']:
        bad += 1
print('port vs golden mismatches:', bad)
