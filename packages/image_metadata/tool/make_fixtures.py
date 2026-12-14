#!/usr/bin/env python3
"""Writes the test fixtures of packages/image_metadata.

Run from anywhere: python3 packages/image_metadata/tool/make_fixtures.py

The base images are tiny synthetic gradients encoded by Pillow; every metadata
segment and chunk is then built here byte by byte, so each fixture holds
exactly what its tests expect, including the malformed ones no tool writes.
No personal photo is involved. See the fixtures' README.md for what each holds.
"""

import io
import os
import struct
import zlib

from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'android', 'src', 'test', 'resources', 'fixtures')

# --- EXIF (TIFF) ----------------------------------------------------------


def encode(order, typ, value):
    p = '>' if order == 'MM' else '<'
    if typ == 'ASCII':
        data = value.encode('utf-8') + b'\0'
        return 2, len(data), data
    if typ == 'BYTE':
        return 1, len(value), bytes(value)
    if typ == 'UNDEFINED':
        return 7, len(value), bytes(value)
    if typ == 'SHORT':
        return 3, len(value), b''.join(struct.pack(p + 'H', v) for v in value)
    if typ == 'LONG':
        return 4, len(value), b''.join(struct.pack(p + 'I', v) for v in value)
    if typ == 'RATIONAL':
        return 5, len(value), b''.join(struct.pack(p + 'II', n, d) for n, d in value)
    if typ == 'SRATIONAL':
        return 10, len(value), b''.join(struct.pack(p + 'ii', n, d) for n, d in value)
    # A raw type number: value is (count, data).
    count, data = value
    return typ, count, data


POINTERS = {('ifd0', 0x8769): 'exif', ('ifd0', 0x8825): 'gps', ('exif', 0xA005): 'interop', ('ifd1', 0x0201): 'thumb'}


def tiff(ifd0=(), exif=None, gps=None, interop=None, ifd1=None, thumb=None, order='MM', ifd1_next_to_ifd0=False):
    """A TIFF structure: IFD0, then the sub-IFDs it points to, then IFD1 and its thumbnail."""
    p = '>' if order == 'MM' else '<'
    ifd0 = list(ifd0)
    groups = [('ifd0', ifd0)]
    if exif is not None:
        exif = list(exif)
        ifd0.append((0x8769, 'LONG', [0]))
        if interop is not None:
            exif.append((0xA005, 'LONG', [0]))
        groups.append(('exif', exif))
    if gps is not None:
        ifd0.append((0x8825, 'LONG', [0]))
        groups.append(('gps', list(gps)))
    if interop is not None:
        groups.append(('interop', list(interop)))
    if ifd1 is not None:
        ifd1 = list(ifd1)
        if thumb is not None:
            ifd1 += [(0x0201, 'LONG', [0]), (0x0202, 'LONG', [len(thumb)])]
        groups.append(('ifd1', ifd1))

    encoded = {name: sorted((tag,) + encode(order, typ, val) for tag, typ, val in entries) for name, entries in groups}
    offsets = {}
    pos = 8
    for name, _ in groups:
        offsets[name] = pos
        entries = encoded[name]
        pos += 2 + 12 * len(entries) + 4
        for _, _, _, data in entries:
            if len(data) > 4:
                pos += len(data) + (len(data) & 1)
    offsets['thumb'] = pos

    out = bytearray(b'MM\x00\x2a' if order == 'MM' else b'II\x2a\x00') + struct.pack(p + 'I', 8)
    for name, _ in groups:
        assert len(out) == offsets[name]
        entries = encoded[name]
        data_pos = offsets[name] + 2 + 12 * len(entries) + 4
        body = bytearray(struct.pack(p + 'H', len(entries)))
        extra = bytearray()
        for tag, typ, count, data in entries:
            target = POINTERS.get((name, tag))
            if target is not None:
                data = struct.pack(p + 'I', offsets[target])
            body += struct.pack(p + 'HHI', tag, typ, count)
            if len(data) <= 4:
                body += data.ljust(4, b'\0')
            else:
                body += struct.pack(p + 'I', data_pos + len(extra))
                extra += data
                if len(data) & 1:
                    extra += b'\0'
        if name == 'ifd0':
            next_ifd = offsets.get('ifd1', 0)
        elif name == 'ifd1' and ifd1_next_to_ifd0:
            next_ifd = 8
        else:
            next_ifd = 0
        body += struct.pack(p + 'I', next_ifd)
        out += body + extra
    if thumb is not None:
        assert len(out) == offsets['thumb']
        out += thumb
    return bytes(out)


TYPE_SIZES = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8}


def redact_gps(t):
    """What Android's media location redaction leaves of TIFF [t]: the value bytes of every GPS tag zeroed where
    ExifInterface.getAttributeRange puts them (inline in the entry when 4 bytes or fewer, else at the entry's
    offset). Entries, counts, offsets and the GPS pointer stay; nothing else changes."""
    p = '>' if t[:2] == b'MM' else '<'
    out = bytearray(t)

    def entries(ifd):
        count = struct.unpack(p + 'H', t[ifd:ifd + 2])[0]
        return [ifd + 2 + 12 * i for i in range(count)]

    ifd0 = struct.unpack(p + 'I', t[4:8])[0]
    gps = next(struct.unpack(p + 'I', t[e + 8:e + 12])[0]
               for e in entries(ifd0) if struct.unpack(p + 'H', t[e:e + 2])[0] == 0x8825)
    for e in entries(gps):
        _, typ, count = struct.unpack(p + 'HHI', t[e:e + 8])
        size = TYPE_SIZES[typ] * count
        at = e + 8 if size <= 4 else struct.unpack(p + 'I', t[e + 8:e + 12])[0]
        out[at:at + size] = bytes(size)
    return bytes(out)


def dms(value):
    degrees = int(value)
    minutes = int((value - degrees) * 60)
    seconds = round(((value - degrees) * 60 - minutes) * 60 * 100)
    return [(degrees, 1), (minutes, 1), (seconds, 100)]


# --- JPEG -----------------------------------------------------------------


def gradient(size=16, mode='RGB'):
    image = Image.new('RGB', (size, size))
    image.putdata([((x * 16) % 256, (y * 16) % 256, ((x + y) * 8) % 256) for y in range(size) for x in range(size)])
    return image.convert(mode) if mode != 'RGB' else image


def jpeg_bytes(image, **options):
    buffer = io.BytesIO()
    image.save(buffer, 'JPEG', quality=90, **options)
    return buffer.getvalue()


def split_jpeg(data):
    """The segments before the first SOS as (marker, payload), and everything from that SOS on."""
    assert data[:2] == b'\xff\xd8'
    segments = []
    pos = 2
    while True:
        assert data[pos] == 0xFF
        marker = data[pos + 1]
        if marker == 0xDA:
            return segments, data[pos:]
        length = struct.unpack('>H', data[pos + 2:pos + 4])[0]
        segments.append((marker, data[pos + 4:pos + 2 + length]))
        pos += 2 + length


def segment(marker, payload):
    return bytes([0xFF, marker]) + struct.pack('>H', len(payload) + 2) + payload


def assemble(segments, rest, trailing=b''):
    return b'\xff\xd8' + b''.join(segment(m, p) for m, p in segments) + rest + trailing


def exif_segment(tiff_bytes):
    return (0xE1, b'Exif\0\0' + tiff_bytes)


def xmp_segment(xml):
    return (0xE1, b'http://ns.adobe.com/xap/1.0/\0' + xml.encode('utf-8'))


def xmp_packet(body, namespaces=''):
    return (
        '<?xpacket begin="﻿" id="W5M0MpCehiHzreSzNTczkc9d"?>'
        '<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
        f'<rdf:Description rdf:about="" {namespaces}>{body}</rdf:Description>'
        '</rdf:RDF></x:xmpmeta><?xpacket end="w"?>'
    )


RENDERING_IFD0 = [(0x011A, 'RATIONAL', [(72, 1)]), (0x011B, 'RATIONAL', [(72, 1)]), (0x0128, 'SHORT', [2])]
RENDERING_EXIF = [
    (0x9000, 'UNDEFINED', b'0232'),
    (0xA001, 'SHORT', [1]),
    (0xA002, 'LONG', [16]),
    (0xA003, 'LONG', [16]),
]


def write(name, data):
    with open(os.path.join(OUT, name), 'wb') as f:
        f.write(data)


def jpegs():
    base = jpeg_bytes(gradient())
    write('base.jpg', base)
    segments, rest = split_jpeg(base)
    assert segments[0][0] == 0xE0 and segments[0][1].startswith(b'JFIF\0')

    # Everything the review shows, orientation 6, big-endian.
    full = tiff(
        ifd0=[
            (0x0112, 'SHORT', [6]),
            (0x010F, 'ASCII', 'ExampleMake'),
            (0x0110, 'ASCII', 'Example Model 1'),
            (0x0131, 'ASCII', 'ExampleSoft 2.0'),
            (0x0132, 'ASCII', '2026:12:06 15:00:00'),
            (0x013B, 'ASCII', 'Jane Example'),
            (0x8298, 'ASCII', 'Example Copyright'),
        ] + RENDERING_IFD0,
        exif=[
            (0x9003, 'ASCII', '2026:12:06 14:30:12'),
            (0x9004, 'ASCII', '2026:12:06 14:30:13'),
            (0x9011, 'ASCII', '+01:00'),
            (0xA420, 'ASCII', 'UNIQUE-ID-0001'),
            (0xA430, 'ASCII', 'Owner Example'),
            (0xA431, 'ASCII', 'BODY-SN-123'),
            (0xA433, 'ASCII', 'LensMakeExample'),
            (0xA434, 'ASCII', 'Lens 35mm'),
            (0xA435, 'ASCII', 'LENS-SN-456'),
        ] + RENDERING_EXIF,
        gps=[
            (0x0000, 'BYTE', [2, 3, 0, 0]),
            (0x0001, 'ASCII', 'N'),
            (0x0002, 'RATIONAL', dms(52.5200)),
            (0x0003, 'ASCII', 'E'),
            (0x0004, 'RATIONAL', dms(13.4050)),
            (0x0005, 'BYTE', [0]),
            (0x0006, 'RATIONAL', [(345, 10)]),
            (0x0007, 'RATIONAL', [(13, 1), (30, 1), (12, 1)]),
            (0x001D, 'ASCII', '2026:12:06'),
        ],
    )
    write('exif_full.jpg', assemble([segments[0], exif_segment(full)] + segments[1:], rest))

    # Below sea level, southern and western, little-endian; tags that cannot be shown.
    below = tiff(
        order='II',
        ifd0=[
            (0x010F, 'SHORT', [7]),  # Make with a type that is not text: cannot be shown
            (0xC4A5, 'UNDEFINED', b'PrintIM\0' + bytes(8)),
            (0xFFF0, 99, (1, b'\x01\x02\x03\x04')),  # an unknown type
        ],
        exif=[
            (0x9286, 'UNDEFINED', b'ASCII\0\0\0a private comment'),  # UserComment
            (0x927C, 'UNDEFINED', b'vendor maker note bytes'),  # MakerNote
        ],
        gps=[
            (0x0001, 'ASCII', 'S'),
            (0x0002, 'RATIONAL', dms(33.8688)),
            (0x0003, 'ASCII', 'W'),
            (0x0004, 'RATIONAL', dms(70.6693)),
            (0x0005, 'BYTE', [1]),
            (0x0006, 'RATIONAL', [(4200, 10)]),
        ],
    )
    write('gps_below_sea.jpg', assemble([segments[0], exif_segment(below)] + segments[1:], rest))

    # Only Orientation and rendering tags: clean.
    rendering = tiff(ifd0=[(0x0112, 'SHORT', [6])] + RENDERING_IFD0, exif=RENDERING_EXIF)
    write('orientation_only.jpg', assemble([segments[0], exif_segment(rendering)] + segments[1:], rest))

    # A capture time only: DateTime must not be derived from it.
    original_only = tiff(exif=[(0x9003, 'ASCII', '2026:12:06 14:30:12')])
    write('original_time_only.jpg', assemble([segments[0], exif_segment(original_only)] + segments[1:], rest))

    # Embedded previews and presence-only metadata, in a progressive JPEG with a comment between scans.
    progressive = jpeg_bytes(gradient(), progressive=True)
    psegments, prest = split_jpeg(progressive)
    thumb = jpeg_bytes(gradient(8))
    with_thumb = tiff(
        ifd0=[(0x0112, 'SHORT', [1])],
        ifd1=[(0x0103, 'SHORT', [6]), (0x011A, 'RATIONAL', [(72, 1)]), (0x011B, 'RATIONAL', [(72, 1)]),
              (0x0128, 'SHORT', [2])],
        thumb=thumb,
    )
    jfif = bytearray(psegments[0][1][:12]) + bytes([2, 2]) + bytes(range(12))
    jfxx = (0xE0, b'JFXX\0\x10' + jpeg_bytes(gradient(8)))
    xmp = xmp_segment(xmp_packet('<dc:creator><rdf:Seq><rdf:li>Jane Example</rdf:li></rdf:Seq></dc:creator>',
                                 'xmlns:dc="http://purl.org/dc/elements/1.1/"'))
    extended = (0xE1, b'http://ns.adobe.com/xmp/extension/\0' + b'0' * 32 + struct.pack('>II', 20, 0) +
                b'<x:extended>more</x:extended>'[:20])
    iptc = (0xED, b'Photoshop 3.0\0' + b'8BIM\x04\x04\0\0' + struct.pack('>I', 12) + b'\x1c\x02\x50\x00\x07Example\0')
    second_scan = prest.index(b'\xff\xda', 2)
    scans = prest[:second_scan] + segment(0xFE, b'a comment between scans') + prest[second_scan:]
    write('previews_presence.jpg', assemble(
        [(0xE0, bytes(jfif)), exif_segment(with_thumb), jfxx, xmp, extended, iptc] + psegments[1:], scans))

    # Two EXIF blocks; Content Credentials.
    first = tiff(ifd0=[(0x0112, 'SHORT', [6])])
    second = tiff(ifd0=[(0x0112, 'SHORT', [3]), (0x010F, 'ASCII', 'SecondBlock')])
    jumbf = b'JP' + b'\x00\x01' + b'\x00\x00\x00\x01' + struct.pack('>I', 24) + b'jumb' + struct.pack('>I', 16) + b'jumdc2pa\0\0\0\0'
    write('duplicate_exif_c2pa.jpg', assemble(
        [segments[0], exif_segment(first), exif_segment(second), (0xEB, jumbf)] + segments[1:], rest))

    # Ultra HDR: MPF and the hdrgm XMP, the gain map appended after the primary image.
    hdr_xmp = xmp_segment(xmp_packet('', 'xmlns:hdrgm="http://ns.adobe.com/hdr-gain-map/" hdrgm:Version="1.0"'))
    mpf = (0xE2, b'MPF\0' + b'MM\x00\x2a\x00\x00\x00\x08' + b'\x00\x00' + bytes(4))
    gain_map = jpeg_bytes(gradient(8, 'L'))
    write('ultra_hdr.jpg', assemble([segments[0], hdr_xmp, mpf] + segments[1:], rest, trailing=gain_map))

    # Motion photo: the video appended after the image.
    motion_xmp = xmp_segment(xmp_packet('', 'xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" '
                                        'GCamera:MotionPhoto="1"'))
    video = struct.pack('>I', 16) + b'ftypmp42' + b'\0\0\0\0' + struct.pack('>I', 16) + b'mdat' + bytes(8)
    write('motion_photo.jpg', assemble([segments[0], motion_xmp] + segments[1:], rest, trailing=video))

    # CMYK with the Adobe segment, rotated, with a make.
    cmyk = jpeg_bytes(gradient(mode='CMYK'))
    csegments, crest = split_jpeg(cmyk)
    assert any(m == 0xEE and p.startswith(b'Adobe') for m, p in csegments), 'Pillow wrote no Adobe segment'
    rotated = tiff(ifd0=[(0x0112, 'SHORT', [3]), (0x010F, 'ASCII', 'CmykMake')])
    write('cmyk_adobe.jpg', assemble([exif_segment(rotated)] + csegments, crest))

    # Restart markers inside the entropy-coded data, rotated.
    restart = jpeg_bytes(gradient(32), restart_marker_rows=1)
    rsegments, rrest = split_jpeg(restart)
    assert any(m == 0xDD for m, _ in rsegments) and b'\xff\xd0' in rrest, 'Pillow wrote no restart markers'
    rst_exif = tiff(ifd0=[(0x0112, 'SHORT', [5]), (0x010F, 'ASCII', 'RestartMake')])
    write('restart_markers.jpg', assemble([rsegments[0], exif_segment(rst_exif)] + rsegments[1:], rrest))

    # Grayscale.
    gray = jpeg_bytes(gradient(16, 'L'))
    gsegments, grest = split_jpeg(gray)
    write('grayscale.jpg', assemble([gsegments[0], exif_segment(tiff(ifd0=[(0x0110, 'ASCII', 'GrayModel')]))] +
                                    gsegments[1:], grest))

    # Malformed.
    write('truncated.jpg', base[:len(base) - len(rest) // 2])
    write('bad_length.jpg', b'\xff\xd8' + bytes([0xFF, 0xE1]) + struct.pack('>H', 0xFFF0) + b'Exif\0\0' + base[2:])
    # IFD1's next-IFD offset points back at IFD0.
    loop = tiff(ifd0=[(0x010F, 'ASCII', 'LoopMake')], ifd1=[(0x0103, 'SHORT', [6])], ifd1_next_to_ifd0=True)
    write('exif_loop.jpg', assemble([segments[0], exif_segment(loop)] + segments[1:], rest))


# --- PNG ------------------------------------------------------------------


def png_bytes(image, **options):
    buffer = io.BytesIO()
    image.save(buffer, 'PNG', **options)
    return buffer.getvalue()


def split_png(data):
    assert data[:8] == b'\x89PNG\r\n\x1a\n'
    chunks = []
    pos = 8
    while pos < len(data):
        length = struct.unpack('>I', data[pos:pos + 4])[0]
        typ = data[pos + 4:pos + 8].decode('ascii')
        chunks.append((typ, data[pos + 8:pos + 8 + length]))
        pos += 12 + length
    return chunks


def chunk(typ, data):
    raw = typ.encode('ascii')
    return struct.pack('>I', len(data)) + raw + data + struct.pack('>I', zlib.crc32(raw + data) & 0xFFFFFFFF)


def assemble_png(chunks, trailing=b''):
    return b'\x89PNG\r\n\x1a\n' + b''.join(chunk(t, d) for t, d in chunks) + trailing


def insert_before(chunks, typ, new):
    index = next(i for i, (t, _) in enumerate(chunks) if t == typ)
    return chunks[:index] + new + chunks[index:]


def pngs():
    base = png_bytes(gradient())
    write('base.png', base)
    chunks = split_png(base)
    assert [t for t, _ in chunks] == ['IHDR', 'IDAT', 'IEND'], [t for t, _ in chunks]

    exif = tiff(ifd0=[(0x0112, 'SHORT', [8]), (0x010F, 'ASCII', 'PngMake')],
                exif=[(0x9003, 'ASCII', '2026:12:06 14:30:12')])
    xmp = b'XML:com.adobe.xmp\0\0\0\0\0' + xmp_packet('').encode('utf-8')
    before = [
        ('eXIf', exif),
        ('tEXt', b'parameters\0a prompt for an image generator'),
        ('iTXt', xmp),
        ('tIME', struct.pack('>HBBBBB', 2026, 12, 6, 14, 30, 12)),
    ]
    after = [('zTXt', b'Comment\0\0' + zlib.compress(b'written after the image data'))]
    text_chunks = insert_before(chunks, 'IDAT', before)
    text_chunks = insert_before(text_chunks, 'IEND', after)
    write('exif_text.png', assemble_png(text_chunks))

    palette = gradient().convert('P', palette=Image.Palette.ADAPTIVE, colors=8)
    trns = split_png(png_bytes(palette, transparency=0))
    assert 'tRNS' in [t for t, _ in trns]
    write('trns_text.png', assemble_png(insert_before(trns, 'IDAT', [('tEXt', b'Author\0Jane Example')])))

    frames = [gradient(), gradient().transpose(Image.Transpose.FLIP_LEFT_RIGHT)]
    buffer = io.BytesIO()
    frames[0].save(buffer, 'PNG', save_all=True, append_images=frames[1:], duration=100, loop=0)
    apng = split_png(buffer.getvalue())
    assert 'acTL' in [t for t, _ in apng] and 'fdAT' in [t for t, _ in apng]
    idot = ('iDOT', struct.pack('>IIIIIII', 2, 0, 8, 8, 0, 8, 0))
    rotated = ('eXIf', tiff(ifd0=[(0x0112, 'SHORT', [6])]))
    write('apng_idot.png', assemble_png(insert_before(apng, 'acTL', [rotated, idot])))

    data = bytearray(base)
    idat = data.index(b'IDAT')
    length = struct.unpack('>I', data[idat - 4:idat])[0]
    data[idat + 4 + length] ^= 0xFF  # first byte of the IDAT CRC
    write('bad_crc.png', bytes(data))

    data = bytearray(base)
    data[idat - 4:idat] = struct.pack('>I', 0x00FFFFFF)
    write('bad_length.png', bytes(data))

    write('trailing.png', base + b'appended after IEND')

    # GPS in eXIf, and that file as Android hands it to an app without ACCESS_MEDIA_LOCATION: the GPS values
    # zeroed in place and the chunk's CRC left as it was (MediaProvider's FUSE redaction fixes no checksum).
    gps = [
        (0x0000, 'BYTE', [2, 3, 0, 0]),
        (0x0001, 'ASCII', 'N'),
        (0x0002, 'RATIONAL', dms(48.137154)),
        (0x0003, 'ASCII', 'E'),
        (0x0004, 'RATIONAL', dms(11.576124)),
        (0x0005, 'BYTE', [0]),
        (0x0006, 'RATIONAL', [(5195, 10)]),
        (0x001D, 'ASCII', '2026:07:14'),
    ]
    for name, ifd0 in [
        ('exif_gps', [(0x010F, 'ASCII', 'GpsPngMake')]),
        ('exif_gps_rotated', [(0x0112, 'SHORT', [6]), (0x010F, 'ASCII', 'GpsPngMake')]),
    ]:
        exif = tiff(ifd0=ifd0, exif=[(0x9003, 'ASCII', '2026:07:14 16:32:05')], gps=gps)
        png = assemble_png(insert_before(chunks, 'IDAT', [('eXIf', exif), ('tEXt', b'Comment\0taken on a walk')]))
        if name == 'exif_gps':
            write('exif_gps.png', png)
        at = png.index(b'eXIf') + 4
        assert png[at - 8:at - 4] == struct.pack('>I', len(exif)) and png[at:at + len(exif)] == exif
        redacted = redact_gps(exif)
        assert redacted != exif and len(redacted) == len(exif)
        write(f'{name}_redacted.png', png[:at] + redacted + png[at + len(exif):])


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    jpegs()
    pngs()
