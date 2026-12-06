import 'dart:async';

import 'package:flutter_bluetooth_classic_serial/flutter_bluetooth_classic.dart';

import 'package:watch_health/backend/protocol/byte_link.dart';

/// RFCOMM (SPP, UUID 0x1101) link to a bonded watch.
class BtLink implements ByteLink {
  BtLink(this._bt, this.address);

  final FlutterBluetoothClassic _bt;
  final String address;

  @override
  Stream<List<int>> get incoming => _bt.onDataReceived
      .where((d) => d.deviceAddress.toLowerCase() == address.toLowerCase())
      .map((d) => d.data);

  @override
  Future<void> write(List<int> data) async {
    final ok = await _bt.sendData(data);
    if (!ok) throw StateError('Bluetooth write failed');
  }
}
