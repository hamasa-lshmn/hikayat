part of 'storage.dart';

Future<({int? width, int? height})> _imageDimensionsImpl(
  Uint8List bytes,
) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final w = frame.image.width;
    final h = frame.image.height;
    frame.image.dispose();
    codec.dispose();
    return (width: w, height: h);
  } catch (_) {
    return (width: null, height: null);
  }
}

Future<Uint8List?> _readHeadBytesImpl(String path, int maxBytes) async {
  try {
    final raf = await File(path).open();
    try {
      final len = await raf.length();
      final toRead = len < maxBytes ? len : maxBytes;
      if (toRead <= 0) return null;
      return await raf.read(toRead);
    } finally {
      await raf.close();
    }
  } catch (_) {
    return null;
  }
}

/// Minimal JPEG EXIF reader preferring DateTimeOriginal (0x9003) over
/// DateTime (0x0132), properly handling 0xFF fill bytes before markers.
/// Returns null rather than guessing when the file has no usable date.
int? _parseExifDateImpl(Uint8List bytes) {
  try {
    if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
    var i = 2;
    while (i < bytes.length) {
      if (bytes[i] != 0xFF) return null;
      // Skip any number of 0xFF fill bytes before the marker byte.
      while (i < bytes.length && bytes[i] == 0xFF) {
        i++;
      }
      if (i >= bytes.length) return null;
      final marker = bytes[i++];
      // Standalone markers without length fields (RST0..RST7, SOI, EOI, TEM).
      if (marker == 0xD9 || marker == 0xDA) return null;
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
        continue;
      }
      if (i + 2 > bytes.length) return null;
      final len = (bytes[i] << 8) | bytes[i + 1];
      if (len < 2 || i + len > bytes.length) return null;
      if (marker == 0xE1) {
        final s = i + 2;
        if (s + 6 <= i + len &&
            bytes[s] == 0x45 && // E
            bytes[s + 1] == 0x78 && // x
            bytes[s + 2] == 0x69 && // i
            bytes[s + 3] == 0x66 && // f
            bytes[s + 4] == 0x00 &&
            bytes[s + 5] == 0x00) {
          final d = Storage._tiffDate(bytes, s + 6, i + len);
          if (d != null) return d;
        }
      }
      i += len;
    }
  } catch (_) {}
  return null;
}

int? _tiffDateImpl(Uint8List b, int base, int limit) {
  if (base + 8 > limit) return null;
  final bool le;
  if (b[base] == 0x49 && b[base + 1] == 0x49) {
    le = true;
  } else if (b[base] == 0x4D && b[base + 1] == 0x4D) {
    le = false;
  } else {
    return null;
  }
  int u16(int o) => le ? (b[o] | (b[o + 1] << 8)) : ((b[o] << 8) | b[o + 1]);
  int u32(int o) => le
      ? (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)) &
          0xFFFFFFFF
      : ((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]) &
          0xFFFFFFFF;

  if (u16(base + 2) != 0x002A) return null;
  final ifd0 = base + u32(base + 4);
  int? exifIfd;
  String? dateOriginal; // 0x9003 (preferred)
  String? dateModified; // 0x0132 (fallback)

  void scan(int ifdOffset) {
    if (ifdOffset < base || ifdOffset + 2 > limit) return;
    final n = u16(ifdOffset);
    for (var k = 0; k < n; k++) {
      final e = ifdOffset + 2 + k * 12;
      if (e + 12 > limit) return;
      final tag = u16(e);
      final type = u16(e + 2);
      final count = u32(e + 4);
      if (tag == 0x8769) {
        exifIfd = base + u32(e + 8);
      } else if (tag == 0x9003 || tag == 0x0132) {
        if (type == 2 && count >= 19) {
          final off = base + u32(e + 8);
          if (off >= base && off + 19 <= limit) {
            final str = String.fromCharCodes(b.sublist(off, off + 19));
            if (tag == 0x9003) {
              dateOriginal = str;
            } else {
              dateModified ??= str;
            }
          }
        }
      }
    }
  }

  scan(ifd0);
  final ex = exifIfd;
  if (ex != null) scan(ex);
  final s = dateOriginal ?? dateModified;
  if (s == null) return null;
  final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})')
      .firstMatch(s);
  if (m == null) return null;
  try {
    final dt = DateTime(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
      int.parse(m.group(6)!),
    );
    if (dt.year < 1900) return null;
    return dt.millisecondsSinceEpoch;
  } catch (_) {
    return null;
  }
}
