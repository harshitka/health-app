# HONOR CHOICE Watch (SH9Q, BOT-WB01) Bluetooth protocol

This was reverse engineered from Honor Health (`com.hihonor.health`). This watch
does **not** use Honor's own "MBB" protocol (`0x5A` frames, HiChain auth). For
product id `SH9Q`, Honor Health loads a separate vendor SDK:
`com.mrt.common.qc` + `com.qcteam.protocol` on top of RT-Thread's
`com.realthread.persimwear`, whose protocol logic is Python
(`assets/python/`) run by `libpersimwear.so`.

The Dart implementation is in `flutter-app/watch-health-app/lib/backend/protocol/`. All multi-byte
values are big-endian unless stated otherwise.

## Layer stack

```
Bluetooth Classic RFCOMM, SPP UUID 00001101-0000-1000-8000-00805F9B34FB
  └─ MCF frame        FC | len | frameId | 0 | payload | CRC16 | CF
      └─ transport    proto byte (1 = D2D)
          └─ D2D      src | dst | pktId | info | payload
              └─ uRPC service "name\0" | version | input
                  ├─ ffi            function call with typed args (little-endian)
                  ├─ tsdb_query     UBJSON in / UBJSON out
                  ├─ msg_recv_ubjson    phone → watch app message (UBJSON)
                  └─ msg_send_ubjson    watch → phone app message (UBJSON)
```

There is no app-level authentication. Standard Bluetooth bonding (Just Works,
`UNAUTH_COMB` link key) is the only security seen.

## MCF frame (`mcf/link/char_dev.py`)

```
FC | len(2) | frameId(1) | 00 | payload | crc(2) | CF
```
- `len` is the total frame length, including FC and CF (min 8).
- `crc` = CRC16/MODBUS (init 0xFFFF, reflected poly 0xA001) over bytes
  `len` .. end of payload (i.e. `frame[1:-3]`), big-endian.
- `frameId` increments per frame, wraps at 255. The watch's own ids are independent.
- Large frames are cut into chunks of the link MTU on write, and reassembled on read.
- Check: `crc16("123456789") = 0x4B37`.

## Transport + D2D (`mcf/trans/`)

The payload starts with protocol byte `01` (D2D). Then:

```
src | dst | pktId | info | payload
info = type<<6 | needAck<<5 | needRsp<<4 | priority<<2 | reserve
type: 0 REQ, 1 RSP, 2 ACK, 3 BROADCAST, 4 PROXY
```
- The phone is device id **0** and the watch is **1** ("daemon").
- A response reuses the request's `pktId`.
- The watch's responses so far have info `0x40` (RSP, no flags). Its own
  requests use `0x10` (REQ, needRsp).

## uRPC (`urpc/src/urpc.py`)

The request payload is `serviceName \0 | version(1) | input`. Version is 1 for
everything used here. An unknown service is answered with the bytes `service not found`.

### FFI (`urpc/src/ffi.py`), service name `ffi`

The input is a list of args. The first is the function name.

```
arg = type(1) | [byteLen(2, little-endian) if ARRAY] | value (little-endian)
type bits: U8=0x01 U16=0x02 U32=0x04  ARRAY=0x80  EDITABLE=0x40
```
- Function name: `81 len 00 <ascii>`.
- EDITABLE (output) args send only `type | len`, with no value bytes.
- The reply is a list of args: the return value first, then each EDITABLE arg filled in.
  The watch returns a filled buffer still typed `c1`.

| Function | Args | Reply |
|---|---|---|
| `_link_up` | none | U32 0 |
| `_ping` | U8 0xFF | U32 0 |
| `_dev_info` | U8[] `"<key>\0"`, U8[32] EDITABLE | U32 length, U8[32] value |

`_dev_info` keys: `udbd.mtu` (20480), `udbd.ver` (2.4.5),
`udbd.zlib.decompress` (True).

**WARNING: `_dev_info` with no args rebooted the watch twice.**

### Handshake (`urpc/server/daemon.py`, `urpc.exec_link_up`)
1. `ffi _link_up` (timeout 2 s)
2. service `_link_up2`, input = JSON bytes `{"version": 66560}` (0x10400).
   The reply is `{}`.
3. (stock) `_dev_info` for mtu, ver, zlib

Golden frames (phone id 0, pkt ids 0,1,2 / frame ids 1,2,3):
```
_link_up   fc001d0100010001001066666900018108005f6c696e6b5f7570be69cf
_link_up2  fc002a020001000101105f6c696e6b5f75703200017b2276657273696f6e223a2036363536307d4256cf
_ping      fc001c0300010001021066666900018105005f70696e6701ff4534cf
_dev_info("udbd.mtu") pkt0/frame1
           fc002d0100010001001066666900018109005f6465765f696e666f810900756462642e6d747500c120004ff8cf
```

Note the JSON in `_link_up2` has a space after the colon (Python `json.dumps`).

## UBJSON (`assets/python/ubjson`, py-ubjson `dumpb` defaults)

- Ints use the smallest type: `U` uint8, `I` int16, `l` int32, `L` int64, and `i` int8 for small negatives.
- A string of 1 byte is encoded as `C`. Otherwise `S` + length.
- Lengths and object key lengths under 256 are written `U n`.
- Bytes are encoded as `[$U#<len><raw>`.
- Floats are `D` (float64). Zero is `d` (float32).
- Containers have no count (`{ … }`, `[ … ]`). Keys keep insertion order.

## App messages

### Watch → phone: service `msg_send_ubjson` (`wearable/boot/service.py`)

The input is UBJSON:
```
{from, to:"local.control", body:{tag:"message", content:{
   app, msg:<bytes>, timestamp, index, total }}}
```
- `msg` chunks are joined (keyed by `timestamp`) until `index == total`.
- The joined bytes are a **UBJSON string** whose text is JSON:
  `{"intent":N,"data":<object or JSON string or "">,"taskId":T}`
- The reply is 1 byte: `0xCD` (205) when the message is complete, otherwise
  `0xCC` (204). The stock app also answers 204 for intermediate chunks.
- `taskId == -1` means the watch sent it unprompted. Otherwise it answers a phone request with that taskId.

### Phone → watch: service `msg_recv_ubjson` (`wearable/user_app.py`, for firmware > 2.4.2)

```
{from:"phone", to:<appId>, body:{tag:"message", content:{
   app:<appId>, total:<len>, msg:<utf8 JSON bytes>, index:<len>, timestamp:<ms> }}}
```
- Key order matters for byte-exact output: `app, total, msg, index, timestamp`.
- `msg` is the raw UTF-8 JSON with no spaces (Java `JSONObject.toString`),
  e.g. `{"intent":30500,"data":{"enable":1,"speak":0},"taskId":-1}`.
- Messages are chunked at block_size − 196. With an MTU of 20480, one chunk is always enough.
- The reply seen is `ec cd`. The stock app checks that `reply[1] == 205`.
- `sendMsgWithResult` uses taskId = an incrementing counter, and waits for a watch message with
  the same taskId. `sendMsgWithoutResult` uses taskId -1.

Golden (enable live HR, timestamp 1700000000123, pkt 0 / frame 1): see
`goldEnableFrame` in `flutter-app/watch-health-app/test/backend/protocol/app_messages_test.dart`.

### Watch app ids (`MsgAppIdEnum`)
`com.realthread.Settings`, `.FindPhone`, `.Sport`, `launcher`,
`.Heartrate`, `.Weather`, `.RemoteControl`, `.Femalehealth`, `.Musicplayer`,
`.Pressure`, `.ActiveRecord`, `.Sleep`.

### Intents used or seen (`MsgIntentEnum`)

| Intent | Direction | Data | Notes |
|---|---|---|---|
| 30500 REALTIME_HEART | phone → `com.realthread.Heartrate` | `{"enable":1\|0,"speak":0}` | Verified. Enable values from Honor: 1 on, 0 off, 3/2 other states |
| 30501 REQUEST_HEART | watch → phone | `{"heart":bpm,"timestamp":unix.s}` | Verified, about 1/s. Has arrived from `launcher` and `com.realthread.Pressure` |
| 30502 REQUEST_HEART_RRI | watch → phone | ? | not seen |
| 30204 PRESSURE_REPORTING | watch → phone | `{"score","grade"}` | Honor shows grade+1. Not seen yet |
| 20300 BATTERY | phone → `launcher` (with result); reply and pushes watch → phone | request `{}`; reply `{"battery","chargeState"}` | Verified (stock `getBattery`). chargeState is inferred as 0 not charging, 1 charging, 2 full |
| 30300 ACTIVATE_DATA_REQUEST | phone → `com.realthread.ActiveRecord` (with result) | `{}` | Verified, the watch replies with the same intent |
| 21300 / 21301 / 21200 | watch → phone | `""`/`{}` | phone config / permission / music status. Sent after link-up |

The full enum is in `com.qcteam.protocol.rtt.MsgIntentEnum`. It covers sport 101xx,
GPS 102xx, find 201xx/202xx, factory reset 20400, notifications 20500,
OTA 214xx, sleep 301xx, stress 302xx, menstrual 304xx, watch face 401xx.

## Health database: service `tsdb_query` (`wearable/tsdb.py`, `persimwear.api.Tsdb`)

The input is UBJSON. Key order follows Java `Tsdb.query` + `ExecService`:
```
{path:"/data/share/system/<table>", from:<unix s>, to:<unix s>,
 index:0, count:-1, _eventId:<uuid4>, _module:"tsdb_query"}
```
The reply is UBJSON: `{result, buf_is_full, count, records:[{ts, d}, …], …}`.
- `result` 0 means OK. `-1` with no records means the table doesn't exist.
- If `buf_is_full` is true, the phone re-sends with `index += count` (paging).
- Golden spo2 query: `goldTsdbFrame` in `flutter-app/watch-health-app/test/backend/protocol/tsdb_test.dart`.

| Table | On this watch | `d` format |
|---|---|---|
| `activity_heartRate` | yes | int bpm |
| `activity_spo2` | yes | int % |
| `activity_stress` | yes | `{score, measureType}` |
| `activity_motion` | yes | `{sT, sL[8], cL[8], dL[8]}` (see below) |
| `activity_status` | yes | `{status, duration, startTime}` |
| `activity_sleep` | yes | sleep session object (see below) |
| `activity_step`, `activity_calorie`, `activity_distance`, `activity_duration` | **no** (result -1) | |
| `heartRate_highest`, `heartRate_lowest`, `activity_strength ` (sic, trailing space), `sports_*` | untested | |

`activity_motion` (from `QcFitnessComponentImpl`): each record covers 8
minutes starting at `((sT - 60) / 60) * 60`. The per-minute arrays are `sL`
steps, `cL` calories (units unknown, 4000 seen at rest) and `dL` distance.
Today's steps = sum of `sL` over today's records.

`activity_sleep` (parsed like the stock `com.hihonor.sciSleep.SleepData`): one
record per session.

```
{type, awake, light_sleep, deep_sleep, eye_move, enter_sleep_stamp,
 exit_sleep_stamp, times, states:[{timestamp, value}, …]}
```
- `type`: 0 is a night's sleep, 1 is a nap. Naps only have light sleep.
- Durations are in minutes. `times` is the total.
- Each state runs until the next state's timestamp. The first one starts at
  `enter_sleep_stamp`, and the last one ends at `exit_sleep_stamp`.
- State `value`: 0 awake, 1 REM (`eye_move`), 2 light, 3 deep. These were
  checked by summing the segments, both on the stock sample and on a real night;
  the sums match the totals exactly.
- A night that starts in the evening belongs to the next day (the stock app uses a
  20:00 cut-off). The app queries the last 36 h.

There is also a bulk path the app doesn't use: `WearSystem.syncSystemData` pulls
the raw FlashDB files (`/data/share/system/<table>`, TSL sectors of 4096 bytes,
magic `0x304C5354`) and converts them to SQLite
(`wearable/tsdb_to_sqlite3/`).

## Watch requests the phone doesn't implement

After link-up the watch asks the phone to act as its network: `udbd_gethostbyname`
`{name:"link.rt-thread.org"}`, `udbd_socket`, `udbd_setsockopt`, …
(Python `urpc/services/sal.py`, `httpclient.py`). The app answers
`service not found`.
