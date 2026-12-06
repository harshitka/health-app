/// A bidirectional byte pipe to the watch (RFCOMM in the app, a fake in tests).
abstract class ByteLink {
  Stream<List<int>> get incoming;
  Future<void> write(List<int> data);
}
