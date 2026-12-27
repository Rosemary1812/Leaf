"""Embed a multi-resolution Windows icon without changing the existing manifest.

Regenerate from the project root with ImageMagick and librsvg:
magick -background none -density 1024 RSVG:docs/bloodslide.svg -alpha on -strip -depth 8 -define icon:auto-resize=256,128,64,48,40,32,24,20,16 windows/bloodslide.ico
"""
import ctypes as ct
import struct
from pathlib import Path


def embed(exe):
    data = Path(__file__).with_name("bloodslide.ico").read_bytes()
    count = struct.unpack_from("<HHH", data)[2]
    kernel = ct.WinDLL("kernel32", use_last_error=True)
    kernel.BeginUpdateResourceW.argtypes = (ct.c_wchar_p, ct.c_int)
    kernel.BeginUpdateResourceW.restype = ct.c_void_p
    kernel.UpdateResourceW.argtypes = (ct.c_void_p, ct.c_void_p, ct.c_void_p,
                                       ct.c_ushort, ct.c_char_p, ct.c_uint)
    kernel.EndUpdateResourceW.argtypes = (ct.c_void_p, ct.c_int)
    handle = kernel.BeginUpdateResourceW(str(exe), False)
    if not handle:
        raise ct.WinError(ct.get_last_error())

    def write(kind, ident, content):
        if not kernel.UpdateResourceW(handle, kind, ident, 0, content, len(content)):
            raise ct.WinError(ct.get_last_error())

    try:
        group = bytearray(data[:6])
        for i in range(count):
            cursor = 6 + i * 16
            length, offset = struct.unpack_from("<II", data, cursor + 8)
            write(3, i + 1, data[offset:offset+length])  # RT_ICON
            group.extend(data[cursor:cursor+12])
            group.extend(struct.pack("<H", i + 1))
        write(14, 1, bytes(group))  # RT_GROUP_ICON
    except BaseException:
        kernel.EndUpdateResourceW(handle, True)
        raise
    if not kernel.EndUpdateResourceW(handle, False):
        raise ct.WinError(ct.get_last_error())
