# Sleep-score oracle

Scripts used to check the app's sleep score against Huawei Health's own code.
They run `libDetailSleepJni.so` (arm64) in a CPU emulator, so the original
algorithm can be called without a phone. The library is **not** in this repo.

Used to produce `watch-health-app/test/fixtures/sleep_score_golden.json`.
Background and results: [docs/huawei-sleep-score.md](../../docs/huawei-sleep-score.md).

## Setup

```sh
# 1. get the library out of Huawei Health 17.0.10.330 (addresses are for that build)
adb shell pm path com.huawei.health
adb pull <path>/base.apk
unzip -o base.apk lib/arm64-v8a/libDetailSleepJni.so
export SLEEP_LIB=$PWD/lib/arm64-v8a/libDetailSleepJni.so

# 2. emulator (Python 3.13+, for math.fma)
python3 -m venv venv && venv/bin/pip install unicorn
```

## Scripts

Run from this folder with `venv/bin/python`.

| Script | Purpose |
|---|---|
| `emu_sleep.py` | loads the library and calls its score functions |
| `native.py` | helpers: run `StatusStatistics` on a stage list, or the parts on raw numbers |
| `port.py` | pure-Python port of the algorithm (what the Dart code mirrors) |
| `difftest.py` | compares `port.py` with the native code on ~34,000 cases; must report 0 mismatches |
| `mutation.py` | breaks the port on purpose and checks the comparison notices |
| `fma_ties.py` | shows when fused and plain arithmetic give different scores (rare, but real) |
| `gen_golden.py` | writes the golden JSON used by the Dart tests |

`gen_golden.py` also needs a copy of the app's database for the recorded nights:

```sh
adb exec-out run-as com.example.watch_health cat databases/watch_health.db > wh.db
SLEEP_DB=$PWD/wh.db venv/bin/python gen_golden.py \
  ../../watch-health-app/test/fixtures/sleep_score_golden.json
```

The recorded nights are stored with shifted timestamps, but the stage patterns
are real sleep data. Review the fixture before publishing it.
