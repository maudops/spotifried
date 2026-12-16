#!/usr/bin/env python3
# Takes what a Linux build needs out of an Xcode .xip, without unpacking the rest (docs/linux-build.md):
#
#   python3 scripts/linux/extract-xcode-sdk.py Xcode_26.6.xip
#
#   iPhoneOS.sdk                       -> $THEOS/sdks/iPhoneOS<version>.sdk
#   the toolchain's lib/swift          -> $THEOS/toolchain/swift/lib/swift, the Swift resource directory for iOS: swift.org's
#                                         Linux one cannot import Apple's SDK (no SwiftShims). Its compiler plugins and
#                                         other platforms are left out, and its clang headers are swapped for those of
#                                         the clang that builds (setup-toolchain.sh), as xtool does.
#   the toolchain's libclang_rt.ios.a  -> that clang's lib/darwin (what @available calls)
#
# A .xip is a xar archive whose "Content" is a pbzx stream (xz chunks) of an odc cpio archive; it is read once,
# front to back, and only the paths above are written.
import lzma, os, re, shutil, struct, subprocess, sys, zlib
from pathlib import Path

HOME = Path.home()
THEOS = Path(os.environ.get('THEOS', HOME / 'theos'))
SWIFT_RESOURCE = THEOS / 'toolchain/swift/lib/swift'
CLANG = THEOS / 'toolchain/swift/bin/clang'
DEV = 'Xcode.app/Contents/Developer/'
SDKS = DEV + 'Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/'
TOOLCHAIN = DEV + 'Toolchains/XcodeDefault.xctoolchain/usr/lib/'
RESOURCE = TOOLCHAIN + 'swift/'
OTHER_PLATFORMS = ('host', 'appletv', 'watch', 'xr', 'macosx', 'maccatalyst', 'iphonesimulator', 'driverkit')
CLANG_RT = re.compile(re.escape(TOOLCHAIN) + r'clang/[^/]+/lib/darwin/libclang_rt\.ios\.a$')


def xar_content(f):
    magic, header_size, _version, toc_packed, _toc_size, _checksum = struct.unpack('>4sHHQQI', f.read(28))
    if magic != b'xar!':
        sys.exit('not a .xip (xar) archive')
    f.seek(header_size)
    toc = zlib.decompress(f.read(toc_packed)).decode()
    heap = header_size + toc_packed
    for entry in re.finditer(r'<file[^>]*>(.*?)</file>', toc, re.S):
        body = entry.group(1)
        if re.search(r'<name>Content</name>', body):
            offset = int(re.search(r'<offset>(\d+)</offset>', body).group(1))
            length = int(re.search(r'<length>(\d+)</length>', body).group(1))
            return heap + offset, length
    sys.exit('no Content in the .xip')


def pbzx(f, start, length):
    f.seek(start)
    if f.read(4) != b'pbzx':
        sys.exit('Content is not a pbzx stream')
    f.read(8)
    end = start + length
    while f.tell() < end:
        size, packed = struct.unpack('>QQ', f.read(16))
        data = f.read(packed)
        yield data if packed == size else lzma.decompress(data)


class Stream:
    # The decompressed chunks, read through without copying what is left of a chunk on every read.
    def __init__(self, chunks):
        self.chunks, self.buffer, self.at = chunks, b'', 0

    def read(self, n):
        parts = []
        while n:
            if self.at == len(self.buffer):
                self.buffer, self.at = next(self.chunks, b''), 0
                if not self.buffer:
                    break
            take = self.buffer[self.at:self.at + n]
            self.at += len(take)
            n -= len(take)
            parts.append(take)
        return b''.join(parts)


def exact(stream, n):
    out = stream.read(n)
    if len(out) != n:
        sys.exit('the .xip ended early')
    return out


def wanted(name):
    if name.startswith(SDKS):
        return name
    if name.startswith(RESOURCE):
        return None if name[len(RESOURCE):].startswith(OTHER_PLATFORMS) else name
    return name if CLANG_RT.match(name) else None


# A file with several hard links carries its contents under one of its names only, maybe one outside what is wanted
# (another platform's SDK); every other name holds this placeholder in their place. The cpio's inode field has 18 bits
# and wraps across the archive, so a link is told by its inode, size, link count and file name together.
CANARY = b'NULLcanary'


def entries(xip):
    # Yields (name, mode, link key, size, read) for each entry; what `read` does not take is skipped.
    with open(xip, 'rb') as f:
        start, length = xar_content(f)
        cpio = Stream(pbzx(f, start, length))
        while True:
            header = exact(cpio, 76)
            if header[:6] != b'070707':
                sys.exit('unexpected cpio header')
            fields = header[6:]
            ino, mode, nlink = int(fields[6:12], 8), int(fields[12:18], 8), int(fields[30:36], 8)
            namesize, size = int(fields[53:59], 8), int(fields[59:70], 8)
            name = exact(cpio, namesize)[:-1].decode('utf-8', 'surrogateescape')
            if name == 'TRAILER!!!':
                return
            left = [size]

            def read(n=None, left=left):
                n = left[0] if n is None else min(n, left[0])
                left[0] -= n
                return exact(cpio, n)
            yield (name[2:] if name.startswith('./') else name), mode, (ino, size, nlink, name.rsplit('/', 1)[-1]), size, read
            while left[0]:
                read(1 << 20)


def write(path, read, size, mode):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, 'wb') as out:
        while size:
            chunk = read(1 << 20)
            out.write(chunk)
            size -= len(chunk)
    os.chmod(path, mode & 0o777)


def main():
    if len(sys.argv) != 2:
        sys.exit('usage: extract-xcode-sdk.py Xcode.xip')
    stage = THEOS / 'sdks/.xip-stage'
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True)
    placeholders = {}
    for name, mode, link, size, read in entries(sys.argv[1]):
        target = wanted(name)
        if not target:
            continue
        path, kind = stage / target, mode & 0o170000
        if kind == 0o040000:
            path.mkdir(parents=True, exist_ok=True)
        elif kind == 0o120000:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.unlink(missing_ok=True)
            os.symlink(read().decode(), path)
        else:
            head = read(len(CANARY))
            if head == CANARY:
                placeholders.setdefault(link, []).append((path, mode))
                continue
            write(path, lambda n, first=[head]: first.pop() if first else read(n), size, mode)
    # Second pass: the contents of the placeholders, from whichever name of theirs carries them.
    if placeholders:
        print(f'    {sum(map(len, placeholders.values()))} hard-linked files: reading the archive again for their contents', flush=True)
        for name, mode, link, size, read in entries(sys.argv[1]):
            if link not in placeholders or mode & 0o170000 != 0o100000:
                continue
            head = read(len(CANARY))
            if head == CANARY:
                continue
            body = head + read()
            for path, link_mode in placeholders.pop(link):
                write(path, lambda n, data=[body]: data.pop() if data else b'', len(body), link_mode)
            if not placeholders:
                break
        if placeholders:
            sys.exit(f'{len(placeholders)} hard-linked files have no contents in this archive')

    sdk = stage / SDKS
    if not sdk.is_dir():
        sys.exit('no iPhoneOS.sdk in this Xcode')
    settings = (sdk / 'SDKSettings.json').read_text()
    version = re.search(r'"Version"\s*:\s*"([\d.]+)"', settings).group(1)
    dest = THEOS / f'sdks/iPhoneOS{version}.sdk'
    shutil.rmtree(dest, ignore_errors=True)
    shutil.move(str(sdk), dest)
    print(f'==> {dest}')

    clang = subprocess.run([str(CLANG), '-print-resource-dir'], capture_output=True, text=True).stdout.strip()
    if not clang:
        sys.exit(f'no {CLANG}: run scripts/linux/setup-toolchain.sh first')
    resource = stage / RESOURCE
    shutil.rmtree(SWIFT_RESOURCE, ignore_errors=True)
    shutil.copytree(resource, SWIFT_RESOURCE, symlinks=True)
    (SWIFT_RESOURCE / 'clang').unlink(missing_ok=True)
    os.symlink(clang, SWIFT_RESOURCE / 'clang')
    print(f'==> {SWIFT_RESOURCE}')
    for rt in stage.rglob('libclang_rt.ios.a'):
        to = Path(clang) / 'lib/darwin'
        to.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(rt, to / rt.name)
        print(f'==> {to / rt.name}')
    shutil.rmtree(stage, ignore_errors=True)


if __name__ == '__main__':
    main()
