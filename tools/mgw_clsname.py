#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Resolve ObjC class names for class-object pointers found in the binary."""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mgw_xref as X


def q(a):
    o = X.off_of(a)
    if o is None:
        return None
    return struct.unpack_from('<Q', X.data(), o)[0]


def class_name(cls_addr):
    # cls_addr points at an objc_class object in __DATA_CONST/__DATA
    bits = q(cls_addr + 0x18)
    if bits is None:
        return None
    ro = bits & 0x00007FFFFFFFFFF8
    name_ptr = q(ro + 0x18)
    if not name_ptr:
        return None
    return X.cstr(name_ptr, 128)


def deref_slot(slot_addr):
    """Read a pointer stored at slot_addr (e.g. __objc_classrefs entry)."""
    return q(slot_addr)


if __name__ == '__main__':
    for a in sys.argv[1:]:
        addr = int(a, 16)
        cls = deref_slot(addr)
        print('%s -> slot=%s name=%s' % (
            a,
            hex(cls) if cls else None,
            class_name(cls) if cls and cls > 0x100000000 else None))
