"""Thin helpers around the emulator: run Huawei's native code on epochs/fields."""
import struct

from unicorn.arm64_const import (UC_ARM64_REG_LR, UC_ARM64_REG_SP,
                                 UC_ARM64_REG_X0, UC_ARM64_REG_X1)

from emu_sleep import FN, SleepEmu

STATUS_STATS = 0xA6C68
_e = SleepEmu()
VEC = 0x7B000000
_e.uc.mem_map(VEC, 0x100000)
_PART_FN = (('time', 'AllTime'), ('light', 'Percent'), ('seg', 'SegLen'),
            ('snore', 'Snore'), ('rem', 'Rem'))


def _run(addr, x1):
    _e.uc.reg_write(UC_ARM64_REG_SP, _e.stack_top - 0x1000)
    _e.uc.reg_write(UC_ARM64_REG_X0, _e.obj)
    _e.uc.reg_write(UC_ARM64_REG_X1, x1)
    _e.uc.reg_write(UC_ARM64_REG_LR, _e.stop)
    _e.uc.emu_start(addr, _e.stop)


def _rd(off, fmt):
    return struct.unpack(fmt, _e.uc.mem_read(_e.obj + off, struct.calcsize(fmt)))[0]


def _parts_and_score():
    parts = {}
    for key, fn in _PART_FN:
        _e.uc.mem_write(_e.out, b'\0' * 16)
        _run(FN[fn], _e.out)
        parts[key] = struct.unpack('<d', _e.uc.mem_read(_e.out, 8))[0]
    _e.uc.mem_write(_e.out, b'\0' * 16)
    _run(FN['Calc'], _e.out)
    return parts, struct.unpack('<i', _e.uc.mem_read(_e.out, 4))[0]


def from_epochs(epochs, snore=0):
    """Real StatusStatistics + real score functions on a status vector."""
    _e.uc.mem_write(_e.obj, b'\0' * 0x100)
    _e.uc.mem_write(VEC, bytes(epochs))
    sv = _e.obj + 0x400
    _e.uc.mem_write(sv, struct.pack('<QQQ', VEC, VEC + len(epochs), VEC + len(epochs)))
    _run(STATUS_STATS, sv)
    _e.uc.mem_write(_e.obj + 0x34, struct.pack('<i', snore))
    stats = dict(total=_rd(0x38, '<i'), c3=_rd(0x3C, '<i'), c2=_rd(0x50, '<i'),
                 seg=_rd(0x40, '<d'))
    parts, score = _parts_and_score()
    return stats, parts, score


def from_fields(total, c3, c2, seg, snore):
    """Real score functions on directly-set statistics fields."""
    _e.uc.mem_write(_e.obj, b'\0' * 0x100)
    w = lambda off, fmt, v: _e.uc.mem_write(_e.obj + off, struct.pack(fmt, v))
    w(0x34, '<i', snore)
    w(0x38, '<i', total)
    w(0x3C, '<i', c3)
    w(0x40, '<d', seg)
    w(0x50, '<i', c2)
    return _parts_and_score()
