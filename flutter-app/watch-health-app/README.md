# watch-health-app

The Android app for this repository. See the [project README](../README.md) for
setup, and [docs/watch-protocol.md](../docs/watch-protocol.md) for the protocol.

```
lib/
  main.dart, app.dart     entry point and MaterialApp
  ui/                     screens and widgets
  health/                 HealthMonitor: connection, live data, periodic sync
  bluetooth/              RFCOMM link (flutter_bluetooth_classic_serial)
  protocol/               watch protocol in plain Dart (no Flutter imports)
test/                     unit tests (golden bytes from the stock app)
```

```sh
flutter analyze
flutter test
flutter build apk --debug
```
