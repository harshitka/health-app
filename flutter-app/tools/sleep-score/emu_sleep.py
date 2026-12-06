"""Run Huawei Health's native sleep-score code (libDetailSleepJni.so, arm64)
in a CPU emulator, so the score functions can be tested without a phone.

The `SleepStatistics` object is laid out from the disassembly:
  0x34 int    snoreFreq
  0x38 int    total sleep epochs (statuses 1+2+3)
  0x3c int    count of status 3
  0x40 double average length of runs of status 3 (runs of >= 4 epochs)
  0x48 double (written by CalculatedSleepScore: the seg-length score)
  0x50 int    count of status 2
"""
import os
import struct

from unicorn import (UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_CODE, Uc,
                     UcError)
from unicorn.arm64_const import (UC_ARM64_REG_LR, UC_ARM64_REG_SP,
                                 UC_ARM64_REG_TPIDR_EL0, UC_ARM64_REG_W0,
                                 UC_ARM64_REG_X0, UC_ARM64_REG_X1,
                                 UC_ARM64_REG_D0)

# Path to libDetailSleepJni.so (arm64-v8a) extracted from Huawei Health 17.0.10.330.
# The addresses below are specific to that build.
LIB = os.environ.get('SLEEP_LIB', 'libDetailSleepJni.so')

# function addresses (from nm -D) and PLT stub addresses (from the callers)
FN = {
    'AllTime': 0xa5fac, 'Percent': 0xa6400, 'SegLen': 0xa657c,
    'Snore': 0xa66e0, 'Rem': 0xa6848, 'Calc': 0xa69c8,
    'Range': 0xa6120,
}
PLT = {  # stub address -> real target (None = just return)
    0xf2b00: FN['AllTime'], 0xf2b40: FN['Percent'], 0xf2b50: FN['SegLen'],
    0xf2b60: FN['Snore'], 0xf2b70: FN['Rem'], 0xf2b20: FN['Range'],
    0xf2b10: None, 0xf2b30: None,  # Threshold ctor / dtor
}
RET = 0xD65F03C0


def _b(src, dst):
    return struct.pack('<I', 0x14000000 | (((dst - src) // 4) & 0x3FFFFFF))


class SleepEmu:
    def __init__(self):
        data = open(LIB, 'rb').read()
        phoff = struct.unpack_from('<Q', data, 0x20)[0]
        es, n = struct.unpack_from('<HH', data, 0x36)
        self.uc = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
        for i in range(n):
            t, _fl, off, va, _pa, fsz, msz, _al = struct.unpack_from(
                '<IIQQQQQQ', data, phoff + i * es)
            if t != 1:
                continue
            start = va & ~0xFFF
            end = (va + msz + 0xFFF) & ~0xFFF
            self.uc.mem_map(start, end - start)
            self.uc.mem_write(va, data[off:off + fsz])
        for stub, target in PLT.items():
            code = struct.pack('<I', RET) if target is None else _b(stub, target)
            self.uc.mem_write(stub, code)
        self.stack_top = 0x7F000000
        self.uc.mem_map(self.stack_top - 0x100000, 0x100000)
        self.tls = 0x7E000000
        self.uc.mem_map(self.tls, 0x1000)
        self.uc.mem_write(self.tls + 0x28, struct.pack('<Q', 0x1122334455667788))
        self.uc.reg_write(UC_ARM64_REG_TPIDR_EL0, self.tls)
        self.obj = 0x7D000000
        self.uc.mem_map(self.obj, 0x1000)
        self.out = self.obj + 0x800
        self.stop = 0x7C000000
        self.uc.mem_map(self.stop, 0x1000)
        self.uc.mem_write(self.stop, struct.pack('<I', 0xD503201F))  # nop

    def _set(self, snore=0, total=0, c3=0, seg=0.0, c2=0):
        self.uc.mem_write(self.obj, b'\0' * 0x100)
        w = lambda off, fmt, v: self.uc.mem_write(self.obj + off, struct.pack(fmt, v))
        w(0x34, '<i', int(snore))
        w(0x38, '<i', int(total))
        w(0x3C, '<i', int(c3))
        w(0x40, '<d', float(seg))
        w(0x50, '<i', int(c2))
        self.uc.mem_write(self.out, b'\0' * 16)

    def _call(self, addr):
        self.uc.reg_write(UC_ARM64_REG_SP, self.stack_top - 0x1000)
        self.uc.reg_write(UC_ARM64_REG_X0, self.obj)
        self.uc.reg_write(UC_ARM64_REG_X1, self.out)
        self.uc.reg_write(UC_ARM64_REG_LR, self.stop)
        self.uc.emu_start(addr, self.stop)
        return self.uc.reg_read(UC_ARM64_REG_W0) & 1

    def sub(self, name, **fields):
        self._set(**fields)
        ok = self._call(FN[name])
        val = struct.unpack('<d', self.uc.mem_read(self.out, 8))[0]
        return ok, val

    def calc(self, **fields):
        self._set(**fields)
        ok = self._call(FN['Calc'])
        val = struct.unpack('<i', self.uc.mem_read(self.out, 4))[0]
        return ok, val


if __name__ == '__main__':
    e = SleepEmu()
    print('duration 8.2h  ->', e.sub('AllTime', total=int(8.2 * 60)))
    print('duration 3h    ->', e.sub('AllTime', total=180))
