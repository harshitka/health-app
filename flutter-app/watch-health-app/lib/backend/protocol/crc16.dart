/// CRC16/MODBUS (init 0xFFFF, reflected poly 0xA001), as used by the MCF link layer.
int crc16Modbus(List<int> data, [int start = 0, int? end]) {
  var crc = 0xFFFF;
  final stop = end ?? data.length;
  for (var i = start; i < stop; i++) {
    crc ^= data[i] & 0xFF;
    for (var b = 0; b < 8; b++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xA001 : crc >> 1;
    }
  }
  return crc & 0xFFFF;
}
