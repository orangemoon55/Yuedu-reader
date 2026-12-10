#!/usr/bin/env python3
"""Offline, byte-exact Node24 transport restoration; Python 3 stdlib, POSIX.

restore/check --root ROOT --receipt EXTERNAL_JSON
check never accepts compressed source. Receipt parents must already exist.
"""
import argparse
import contextlib
import errno
import gzip
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import stat
import struct
import sys
import uuid

NODE = 'Build/ReadccUnified/Film/NodeMobile.framework/NodeMobile'
FILM = 'Build/ReadccUnified/Film/'
FRAMEWORK = FILM + 'NodeMobile.framework/'
PROVENANCE = FILM + 'NODE_PROVENANCE.json'
RELEASE = 'v24.5.0-capawesome.1'
EXPECTED = {
    'transport': {'sha256': '00df9f47f03fc16870b0355eeb27c14684b07d28ba3d9209342d49a81bc2e12e',
                  'bytes': 39253672, 'mode': 493},
    'restored': {'sha256': 'fd0a3dd226c09effae9bef257167233c14f4b276f2f9763d2c3cf09b9f0477f4',
                 'bytes': 130933168, 'mode': 493},
}
# Pin whole metadata/notices, then interpret their fields. No version-string scan.
PINNED = {
    PROVENANCE: (12951, 'cec722bc5c0af2a9eb7ddae13563d1096322b68b425e09629c6a925b82b6d25b'),
    FRAMEWORK + 'Info.plist': (887, '3e3571481eb9b297d5b27b86df7c5205a9d2b826c954dcd530d19e4aeb487fcc'),
    FRAMEWORK + 'Headers/NodeMobile.h': (114, '04b1819778f67d32ad09c77e6c946968c348c7b94ef1845f977c7ead51a8d96e'),
    FRAMEWORK + 'Modules/module.modulemap': (101, '1881c364968758855f06eb15dd937d2572bc664f10b018b36955e6c3d8bdee55'),
    FILM + 'LICENSE-NODE': (142067, '1f15e76a631ad6b7d120ed4516865751b916b43061a22a34f0e17dcbdf49a705'),
    FRAMEWORK + 'LICENSE-NODE': (142067, '1f15e76a631ad6b7d120ed4516865751b916b43061a22a34f0e17dcbdf49a705'),
}
SCHEMA = 'readcc.node24.restore.v1'
BLOCK = 1024 * 1024
NOFOLLOW = os.O_NOFOLLOW
DIRFLAGS = os.O_RDONLY | os.O_DIRECTORY | NOFOLLOW


def need(ok, message):
    if not ok:
        raise ValueError(message)


def absolute(value):
    path = Path(value)
    need('..' not in path.parts, 'Parent traversal is forbidden')
    return path if path.is_absolute() else Path.cwd() / path


@contextlib.contextmanager
def directory(path, base=None):
    """Open every component with O_NOFOLLOW; retain the final directory fd."""
    path = PurePosixPath(path)
    need('..' not in path.parts, 'Unsafe directory path')
    need(path.is_absolute() == (base is None), 'Invalid directory anchor')
    fd = os.open('/', DIRFLAGS) if base is None else os.dup(base)
    try:
        for part in path.parts:
            if part in ('/', '.'):
                continue
            new = os.open(part, DIRFLAGS, dir_fd=fd)
            os.close(fd)
            fd = new
        yield fd
    finally:
        os.close(fd)


@contextlib.contextmanager
def regular(parent, name):
    fd = os.open(name, os.O_RDONLY | NOFOLLOW, dir_fd=parent)
    try:
        st = os.fstat(fd)
        need(stat.S_ISREG(st.st_mode) and st.st_nlink == 1,
             'Not an unshared regular file: ' + str(name))
        yield fd
    finally:
        os.close(fd)


def identity(st):
    return (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns, st.st_mode)


def record(fd):
    before = os.fstat(fd)
    os.lseek(fd, 0, os.SEEK_SET)
    digest = hashlib.sha256()
    size = 0
    while True:
        data = os.read(fd, BLOCK)
        if not data:
            break
        digest.update(data)
        size += len(data)
    need(identity(before) == identity(os.fstat(fd)), 'File changed during hashing')
    return {'sha256': digest.hexdigest(), 'bytes': size, 'mode': stat.S_IMODE(before.st_mode)}


def exact(fd, expected, label):
    actual = record(fd)
    need(actual == expected, label + ' SHA256/bytes/mode mismatch: ' + json.dumps(actual))
    return actual


def metadata(rootfd):
    content = {}
    for name, (size, digest) in PINNED.items():
        p = PurePosixPath(name)
        with directory(p.parent, rootfd) as parent, regular(parent, p.name) as fd:
            exact(fd, {'sha256': digest, 'bytes': size, 'mode': 420}, name)
            os.lseek(fd, 0, os.SEEK_SET)
            content[name] = os.read(fd, size + 1)
            need(len(content[name]) == size, 'Metadata changed during read')
            need(hashlib.sha256(content[name]).hexdigest() == digest, 'Metadata read drift')
    provenance = json.loads(content[PROVENANCE])
    need(provenance.get('schema') == 2 and provenance.get('release') == RELEASE,
         'Not the pinned Node24 version manifest')
    member = provenance['device_members']['NodeMobile']
    need(member['sha256'] == EXPECTED['restored']['sha256'] and
         member['bytes'] == EXPECTED['restored']['bytes'] and member['kind'] == 'file',
         'Version manifest raw identity mismatch')
    need(provenance['license_sha256'] == PINNED[FILM + 'LICENSE-NODE'][1], 'Notice manifest mismatch')
    info = plistlib.loads(content[FRAMEWORK + 'Info.plist'])
    need(info['CFBundleExecutable'] == 'NodeMobile' and info['CFBundlePackageType'] == 'FMWK'
         and info['CFBundleSupportedPlatforms'] == ['iPhoneOS']
         and info['DTPlatformName'] == 'iphoneos' and info['MinimumOSVersion'] == '14.0'
         and info['UIRequiredDeviceCapabilities'] == ['arm64'], 'Device framework metadata mismatch')
    return {'release': RELEASE, 'manifest_sha256': PINNED[PROVENANCE][1],
            'manifest_bytes': PINNED[PROVENANCE][0], 'archive_member_mode': member['mode'],
            'installed_mode': 493, 'complete_notice_sha256': provenance['license_sha256'],
            'complete_notice_bytes_each': 142067}


def macho(fd):
    """Parse the real Mach-O header and load commands, without Apple tools."""
    os.lseek(fd, 0, os.SEEK_SET)
    header = os.read(fd, 32)
    need(len(header) == 32, 'Truncated Mach-O')
    magic, cpu, sub, kind, count, size, flags, reserved = struct.unpack('<8I', header)
    need((magic, cpu, sub, kind) == (0xfeedfacf, 0x100000c, 0, 6),
         'Expected thin little-endian arm64 MH_DYLIB')
    need(0 < count <= 4096 and 8 * count <= size <= 1024 * 1024,
         'Invalid Mach-O load-command table')
    table = os.read(fd, size)
    need(len(table) == size and 32 + size <= os.fstat(fd).st_size, 'Truncated load commands')
    offset, device, install_name = 0, [], []
    for _ in range(count):
        need(offset + 8 <= size, 'Load command outside table')
        cmd, length = struct.unpack_from('<II', table, offset)
        need(length >= 8 and length % 8 == 0 and offset + length <= size, 'Invalid load command')
        body = table[offset:offset + length]
        need(cmd != 0x1d, 'Unexpected LC_CODE_SIGNATURE in pinned unsigned member')
        if cmd == 0x32:
            need(length >= 24, 'Invalid LC_BUILD_VERSION')
            platform, minimum, sdk, tools = struct.unpack_from('<4I', body, 8)
            need(length == 24 + 8 * tools, 'Invalid build tools table')
            device.append((platform, minimum, sdk))
        if cmd == 0xd:
            need(length >= 24, 'Invalid LC_ID_DYLIB')
            start = struct.unpack_from('<I', body, 8)[0]
            need(24 <= start < length and b'\0' in body[start:], 'Invalid dylib name')
            install_name.append(body[start:].split(b'\0', 1)[0].decode('ascii'))
        offset += length
    need(offset == size and device == [(2, 0x000e0000, 0x00120500)],
         'Expected iOS device platform 2, minimum iOS 14.0, SDK 18.5')
    need(install_name == ['@rpath/NodeMobile.framework/NodeMobile'], 'Wrong install name')
    return {'format': 'MH_DYLIB', 'architecture': 'arm64', 'platform': 'iOS device',
            'minimum_os': '14.0', 'sdk': '18.5', 'install_name': install_name[0],
            'load_commands': count, 'code_signature_command': False}


def sync_dir(fd):
    try:
        os.fsync(fd)
    except OSError as error:
        if error.errno not in (errno.EINVAL, errno.ENOTSUP):
            raise


def linked(parent, name, fd):
    # Compare fstat to fstat: some POSIX bridges round path-stat timestamps.
    with regular(parent, name) as current:
        need(identity(os.fstat(current)) == identity(os.fstat(fd)),
             'Path changed or became a symlink: ' + name)


def receipt_value(root, version, binary):
    return {'schema': SCHEMA, 'result': 'NODE24_RESTORED_EXACT', 'root': str(root),
            'path': NODE, 'source_state': 'gzip_transport', 'state': 'restored_macho',
            'compressed_verified': True, 'raw_verified': True,
            'transport': EXPECTED['transport'], 'restored': EXPECTED['restored'],
            'version_manifest': version, 'macho': binary, 'network_calls': 0}


def load_receipt(parent, name, expected):
    with regular(parent, name) as fd:
        need(os.fstat(fd).st_size <= 65536, 'Oversized receipt')
        os.lseek(fd, 0, os.SEEK_SET)
        value = json.loads(os.read(fd, 65537))
        linked(parent, name, fd)
    need(value == expected, 'Missing/stale/foreign receipt or receipt identity mismatch')
    return value


def receipt_target(parent, name):
    try:
        st = os.stat(name, dir_fd=parent, follow_symlinks=False)
    except FileNotFoundError:
        return
    need(stat.S_ISREG(st.st_mode) and st.st_nlink == 1, 'Receipt target is symlink/shared/nonregular')


def outside_root(rootfd, receiptfd):
    """Also reject a receipt directory alias that is inside the root by inode."""
    root = os.fstat(rootfd)
    current = os.dup(receiptfd)
    try:
        for _ in range(2048):
            here = os.fstat(current)
            need((here.st_dev, here.st_ino) != (root.st_dev, root.st_ino),
                 'Receipt must be outside the source root')
            parent = os.open('..', DIRFLAGS, dir_fd=current)
            up = os.fstat(parent)
            if (up.st_dev, up.st_ino) == (here.st_dev, here.st_ino):
                os.close(parent)
                return
            os.close(current)
            current = parent
        raise ValueError('Receipt directory ancestry too deep')
    finally:
        os.close(current)


def write_receipt(parent, name, value):
    receipt_target(parent, name)
    temp = '.' + name + '.node24-' + uuid.uuid4().hex
    fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | NOFOLLOW, 0o600, dir_fd=parent)
    try:
        with os.fdopen(fd, 'wb') as stream:
            stream.write((json.dumps(value, sort_keys=True, indent=2) + '\n').encode())
            stream.flush()
            os.fsync(stream.fileno())
        receipt_target(parent, name)
        os.replace(temp, name, src_dir_fd=parent, dst_dir_fd=parent)
        sync_dir(parent)
    finally:
        try:
            os.unlink(temp, dir_fd=parent)
        except FileNotFoundError:
            pass


def restore(parent, name, source, root, version, receiptfd, receiptname):
    exact(source, EXPECTED['transport'], 'Compressed payload')
    os.lseek(source, 0, os.SEEK_SET)
    need(os.read(source, 10) == bytes.fromhex('1f8b08000000000002ff'),
         'Expected deterministic gzip header: mtime=0, no filename, level=9')
    os.lseek(source, 0, os.SEEK_SET)
    temp = '.' + name + '.node24-' + uuid.uuid4().hex
    fd = os.open(temp, os.O_RDWR | os.O_CREAT | os.O_EXCL | NOFOLLOW, 0o600, dir_fd=parent)
    try:
        with os.fdopen(fd, 'w+b') as output:
            total = 0
            with os.fdopen(os.dup(source), 'rb') as compressed:
                with gzip.GzipFile(fileobj=compressed, mode='rb') as unpacked:
                    while True:
                        data = unpacked.read(min(BLOCK, EXPECTED['restored']['bytes'] - total + 1))
                        if not data:
                            break
                        total += len(data)
                        need(total <= EXPECTED['restored']['bytes'], 'Decompression exceeds pinned size')
                        output.write(data)
            output.flush()
            os.fchmod(output.fileno(), 0o755)
            os.fsync(output.fileno())
            exact(output.fileno(), EXPECTED['restored'], 'Restored temporary binary')
            binary = macho(output.fileno())
            value = receipt_value(root, version, binary)
            # The source must still be the same exact compressed file at commit.
            exact(source, EXPECTED['transport'], 'Compressed payload before replacement')
            linked(parent, name, source)
            os.replace(temp, name, src_dir_fd=parent, dst_dir_fd=parent)
            sync_dir(parent)
        with regular(parent, name) as installed:
            exact(installed, EXPECTED['restored'], 'Installed real Node24 binary')
            need(macho(installed) == binary, 'Installed Mach-O mismatch')
            linked(parent, name, installed)
        write_receipt(receiptfd, receiptname, value)
        load_receipt(receiptfd, receiptname, value)
        return value
    finally:
        try:
            os.unlink(temp, dir_fd=parent)
        except FileNotFoundError:
            pass


def run(command, root, receipt):
    need(root != receipt and os.path.commonpath((str(root), str(receipt))) != str(root),
         'Receipt must be outside the source root')
    need(receipt.name and receipt.name not in ('.', '..'), 'Invalid receipt name')
    with directory(root) as rootfd, directory(receipt.parent) as receiptfd:
        outside_root(rootfd, receiptfd)
        receipt_target(receiptfd, receipt.name)
        version = metadata(rootfd)
        target = PurePosixPath(NODE)
        with directory(target.parent, rootfd) as parent, regular(parent, target.name) as source:
            actual = record(source)
            if actual == EXPECTED['restored']:
                # Idempotent restore validates a prior successful receipt; never manufactures one.
                value = receipt_value(root, version, macho(source))
                load_receipt(receiptfd, receipt.name, value)
                linked(parent, target.name, source)
                return value
            need(command == 'restore', 'check requires restored Mach-O, not gzip transport')
            need(actual == EXPECTED['transport'], 'Node path is neither pinned transport nor pinned raw binary')
            return restore(parent, target.name, source, root, version, receiptfd, receipt.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=('restore', 'check'))
    parser.add_argument('--root', required=True)
    parser.add_argument('--receipt', required=True, help='External JSON file; existing parent required')
    args = parser.parse_args()
    value = run(args.command, absolute(args.root), absolute(args.receipt))
    print(json.dumps({'result': 'NODE24_' + args.command.upper() + '_PASS',
                      'path': NODE, 'state': value['state'], 'release': RELEASE,
                      'sha256': EXPECTED['restored']['sha256'],
                      'bytes': EXPECTED['restored']['bytes'], 'mode': '0755',
                      'receipt': str(absolute(args.receipt)), 'network_calls': 0}, indent=2))


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, EOFError, struct.error) as error:
        print('NODE24_PAYLOAD_REJECTED: ' + str(error), file=sys.stderr)
        sys.exit(1)
