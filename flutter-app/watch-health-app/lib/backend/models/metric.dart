import 'package:watch_health/backend/protocol/tsdb.dart';

class Sample {
  Sample(this.time, this.value);
  final DateTime time;
  final int value;
}

/// One measured quantity: live pushes and/or synced history, newest last.
class Metric {
  Metric(
    this.label,
    this.unit, {
    this.table,
    this.extract = _defaultExtract,
    this.sumToday = false,
    this.bucketSeconds = 1,
    this.maxSamples = 10000,
    this.levelOf,
  });

  /// Stable id used for storage.
  String get id => table ?? label;

  /// Samples closer than this are merged (keeps 1/s live data manageable).
  final int bucketSeconds;
  final int maxSamples;
  final String label;
  final String unit;
  final String? table; // watch tsdb table, if it has synced history
  final Sample? Function(TsdbRecord r) extract;

  /// Show today's total (e.g. steps) instead of the latest sample.
  final bool sumToday;

  /// Optional text band for a value (e.g. 'Normal'), shown on the card.
  final String? Function(int value)? levelOf;
  final List<Sample> samples = [];
  String? error;

  DateTime? lastSync;

  Sample? get latest => samples.isEmpty ? null : samples.last;

  Iterable<Sample> get today {
    final n = DateTime.now();
    return samples.where(
      (s) =>
          s.time.year == n.year &&
          s.time.month == n.month &&
          s.time.day == n.day,
    );
  }

  int? get displayValue {
    if (!sumToday) return latest?.value;
    final t = today.toList();
    return t.isEmpty ? null : t.fold<int>(0, (a, s) => a + s.value);
  }

  static Sample? _defaultExtract(TsdbRecord r) {
    final v = r.intValue;
    return v == null ? null : Sample(r.time, v);
  }

  /// Adds [s], replacing any sample in the same [bucketSeconds] slot, and
  /// returns the stored sample (its time is snapped to the bucket start).
  /// Keeps samples ordered by time and at most [maxSamples] in memory.
  Sample add(Sample s) {
    final sec = s.time.millisecondsSinceEpoch ~/ 1000;
    final slot = sec - sec % bucketSeconds;
    final stored = slot == sec
        ? s
        : Sample(DateTime.fromMillisecondsSinceEpoch(slot * 1000), s.value);
    samples.removeWhere((x) => x.time.millisecondsSinceEpoch ~/ 1000 == slot);
    samples.add(stored);
    samples.sort((a, b) => a.time.compareTo(b.time));
    if (samples.length > maxSamples) {
      samples.removeRange(0, samples.length - maxSamples);
    }
    return stored;
  }

  /// Adds many samples at once (e.g. loaded from storage), sorting once.
  void addAll(Iterable<Sample> list) {
    int slotOf(Sample s) {
      final sec = s.time.millisecondsSinceEpoch ~/ 1000;
      return sec - sec % bucketSeconds;
    }

    final bySlot = {for (final s in samples) slotOf(s): s};
    for (final s in list) {
      final slot = slotOf(s);
      bySlot[slot] = Sample(
        DateTime.fromMillisecondsSinceEpoch(slot * 1000),
        s.value,
      );
    }
    final merged = bySlot.values.toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    samples
      ..clear()
      ..addAll(
        merged.length > maxSamples
            ? merged.sublist(merged.length - maxSamples)
            : merged,
      );
  }
}
