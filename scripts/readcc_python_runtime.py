#!/usr/bin/env python3
"""CPython 3.14 iOS assembly, receipts and unsigned Xcode embedding.
Offline by default; --allow-build-network permits supplemental build inputs only.
Uses the pinned BeeWare recipe; never signs, dispatches CI or installs an app.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile

RECEIPT = '.readcc-python.json'
PACKAGES = ('bs4', 'certifi', 'cffi', 'charset_normalizer', 'cryptography', 'cssselect',
            'idna', 'lxml', 'pycparser', 'Crypto', 'pyquery', 'requests', 'soupsieve',
            'typing_extensions.py', 'urllib3')

def digest(p):
    h = hashlib.sha256()
    with Path(p).open('rb') as f:
        for b in iter(lambda: f.read(1024 * 1024), b''): h.update(b)
    return h.hexdigest()

def need(ok, message):
    if not ok: raise ValueError(message)

def inventory(root):
    result = {}
    for p in sorted(Path(root).rglob('*')):
        if p.name == RECEIPT: continue
        key = p.relative_to(root).as_posix()
        need(not p.is_symlink(), 'Runtime symlink is not portable: ' + key)
        if p.is_file(): result[key] = digest(p)
    return result

def apple_binary(path):
    data = Path(path).read_bytes()
    need(len(data) >= 32, 'Truncated Mach-O: '+str(path))
    # BeeWare b13's device archive uses a one-arm64-slice FAT wrapper.
    # Upstream lipo leaves that intact when `lipo -archs` reports just arm64.
    if data[:4] == b'\xca\xfe\xba\xbe':
        count = struct.unpack_from('>I',data,4)[0]
        need(count == 1, 'Expected a single arm64 device slice')
        cpu, subtype, start, length, align = struct.unpack_from('>5I',data,8)
        need(cpu == 0x100000c and start+length <= len(data), 'Invalid arm64 FAT slice')
        data = data[start:start+length]
    need(len(data) >= 32, 'Truncated arm64 slice')
    header = struct.unpack('<8I', data[:32])
    need(header[0] == 0xfeedfacf and header[1] == 0x100000c and header[3] == 6,
         'Expected thin arm64 MH_DYLIB: '+str(path))
    need(header[4] > 0 and 32+header[5] <= len(data), 'Missing Mach-O load commands')
    offset, device = 32, False
    for _ in range(header[4]):
        need(offset+8 <= 32+header[5], 'Invalid Mach-O load command')
        command, size = struct.unpack_from('<II',data,offset)
        need(size >= 8 and offset+size <= 32+header[5], 'Invalid Mach-O command size')
        if command == 0x32:
            need(size >= 24, 'Invalid LC_BUILD_VERSION')
            platform, minimum = struct.unpack_from('<II',data,offset+8)
            need(platform == 2 and minimum <= 0x110000, 'Expected iOS device minOS <=17')
            device = True
        offset += size
    need(device, 'Missing iOS device LC_BUILD_VERSION (simulator/placeholder rejected)')

def validate(root, macho=True):
    root = Path(root)
    binary = root / 'Frameworks/Python.framework/Python'
    need(binary.is_file(), 'No embedded Python.framework/Python')
    if macho:
        apple_binary(binary)
        data = binary.read_bytes()
        for symbol in (b'_Py_GetVersion\x00', b'_PyInitConfig_Create\x00', b'_Py_InitializeFromInitConfig\x00'):
            need(symbol in data, 'Python binary lacks required CPython 3.14 public API: '+repr(symbol))
    lib = root / 'BundledPython/lib/python3.14'
    need((lib/'encodings/__init__.py').is_file() and (lib/'lib-dynload').is_dir(),
         'Incomplete CPython 3.14 stdlib')
    site = lib/'site-packages'
    for name in PACKAGES: need((site/name).exists(), 'Missing runtime package: ' + name)
    for p in root.rglob('*.so'): raise ValueError('Unconverted Apple extension: ' + str(p))
    for p in root.rglob('*.fwork'):
        target = p.read_text().strip()
        need(target.startswith('Frameworks/') and '..' not in Path(target).parts, 'Unsafe .fwork path')
        need((root/target).is_file(), 'Dangling .fwork: ' + str(p))
    for p in (root/'Frameworks').glob('*.framework'):
        info = plistlib.loads((p/'Info.plist').read_bytes())
        need((p/info['CFBundleExecutable']).is_file(), 'Missing framework executable')
        need((p/'PrivacyInfo.xcprivacy').is_file(), 'Missing framework privacy manifest')
        if macho: apple_binary(p/info['CFBundleExecutable'])

def verify(root):
    root = Path(root)
    record = json.loads((root/RECEIPT).read_text())
    need(record.get('format') == 1 and record.get('platform') == 'iphoneos', 'Invalid runtime receipt')
    need(record.get('outputs') == inventory(root), 'Runtime receipt output hash mismatch')
    validate(root)
    return record

def recipes(source, resolution):
    paths = {'native-entry': resolution/'scripts/build_apple_native.sh',
             'package-lock': resolution/'PYTHON-PACKAGES.lock.json',
             'download-lock': resolution/'DOWNLOADS.lock.json'}
    scripts = source/'Packages/YingxiaFilmUI/UpstreamBuildScripts'
    for name in ('build-apple-python.sh','build-apple-python-wheels.sh',
                 'build-apple-python-cryptography.sh','fetch-build-python.sh',
                 'verified_download.py','build_validation.py'):
        paths[name] = scripts/name
    paths['adapter'] = Path(__file__)
    paths['offline-resolver'] = Path(__file__).with_name('readcc_offline_download.py')
    paths['requirements'] = source/'Packages/YingxiaFilmUI/Runtime/PythonHost/requirements.txt'
    host = source/'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/RuntimeResources/PythonHost'
    for file in sorted(host.rglob('*.py')):
        paths['host/'+file.relative_to(host).as_posix()] = file
    return {k:digest(v) for k,v in paths.items()}

def locked_wheelhouse(resolution, work):
    """Only package-lock-authorized artifacts are visible to upstream pip."""
    lock = json.loads((resolution/'PYTHON-PACKAGES.lock.json').read_text())
    wheelhouse = work/'locked-wheelhouse'
    if wheelhouse.exists(): shutil.rmtree(wheelhouse)
    wheelhouse.mkdir(parents=True)
    count = 0
    for row in lock:
        for artifact in row.get('artifacts', []):
            rel = Path(artifact.get('local_path', 'downloads/'+artifact['name']))
            need(not rel.is_absolute() and '..' not in rel.parts, 'Unsafe package lock path')
            src = resolution/rel
            if not src.is_file(): continue
            need(digest(src) == artifact['sha256'], 'Package lock hash mismatch: '+src.name)
            dst = wheelhouse/artifact['name']
            shutil.copy2(src,dst)
            count += 1
    need(count > 0, 'No package-lock-authorized offline artifacts')
    return wheelhouse

# Original upstream SHA-256 pins. Primary runtime/native source archives may never
# fall back to the network: those remain the canonical resolution's responsibility.
BUILD_DOWNLOADS = {
    'rustc-1.92.0-x86_64-apple-darwin.tar.xz': '0facbd5d2742c8e97c53d59c9b5b81db6088cfc285d9ecb99523a50d6765fc5c',
    'cargo-1.92.0-x86_64-apple-darwin.tar.xz': 'b033a7c33aba8af947c9d0ab2785f9696347cded228ffe731897f1c627466262',
    'rust-std-1.92.0-x86_64-apple-darwin.tar.xz': '6ce143bf9e83c71e200f4180e8774ab22c8c8c2351c88484b13ff13be82c8d57',
    'rustc-1.92.0-aarch64-apple-darwin.tar.xz': '15dee753c9217dff4cf45d734b29dc13ce6017d8a55fe34eed75022b39a63ff0',
    'cargo-1.92.0-aarch64-apple-darwin.tar.xz': 'bce6e7def37240c5a63115828017a9fc0ebcb31e64115382f5943b62b71aa34a',
    'rust-std-1.92.0-aarch64-apple-darwin.tar.xz': 'ea619984fcb8e24b05dbd568d599b8e10d904435ab458dfba6469e03e0fd69aa',
    'rust-std-1.92.0-aarch64-apple-ios.tar.xz': '81fb496f94a3f52ec2818a76a7107905b13b37d490ca849d22c0a7a7d7b0125e',
    'rust-std-1.92.0-aarch64-apple-ios-sim.tar.xz': '9362b66fbaf2503276ea34f34b41b171269db9ba4dce05dde3472ea9d1852601',
}
BUILD_DOWNLOADS = {
    ('https://static.rust-lang.org/dist/2025-12-11/' + name, checksum)
    for name, checksum in BUILD_DOWNLOADS.items()
} | {
    ('https://github.com/astral-sh/python-build-standalone/releases/download/20261026/'
     'cpython-3.14.10%2B20261026-x86_64-apple-darwin-install_only.tar.gz',
     '01cedae5d4a66ac570e13cb35fa570d0e79ba8e9affd4518a5d85b6c2b98ff10'),
    ('https://github.com/astral-sh/python-build-standalone/releases/download/20261026/'
     'cpython-3.14.10%2B20261026-aarch64-apple-darwin-install_only.tar.gz',
     '30a18bcb9ab75e485b4bf4e5d783dde165571e7e42c56dff47a2d2c5345183a4'),
}

BUILD_DOWNLOADER = """from readcc_python_runtime import download_build_input
import argparse
from pathlib import Path
p = argparse.ArgumentParser()
p.add_argument('--url', required=True)
p.add_argument('--sha256', required=True)
p.add_argument('--output', required=True, type=Path)
a = p.parse_args()
download_build_input(a.url, a.sha256, a.output)
"""

def download_build_input(url, checksum, target):
    from readcc_offline_download import download_verified as cached
    try:
        return cached(url, checksum, target)
    except RuntimeError as error:
        if not str(error).startswith('OFFLINE_CACHE_MISS:'):
            raise
        need((url, checksum) in BUILD_DOWNLOADS,
             'Network fallback forbidden for non-build-tool input: ' + url)
    from readcc_upstream_download import download_verified as pinned
    return pinned(url, checksum, target)

def assembly_environment(resolution, work, wheelhouse, allow_build_network=False):
    env = os.environ.copy()
    env.update(READCC_PYTHON_INPUT_ROOT=str(resolution),
               PIP_FIND_LINKS=str(wheelhouse), PIP_DISABLE_PIP_VERSION_CHECK='1',
               APPLE_PYTHON_WORK=str(work/'build/apple-python'))
    if allow_build_network:
        env.pop('PIP_NO_INDEX', None)
        env.pop('CARGO_NET_OFFLINE', None)
        env.pop('PIP_EXTRA_INDEX_URL', None)
        env.pop('PIP_TRUSTED_HOST', None)
        env.update(PIP_INDEX_URL='https://pypi.org/simple', PIP_CONFIG_FILE=os.devnull)
        # Exact upstream build-tool/runtime versions also constrain isolated pip
        # build environments. Unpinned transitive backend ranges stay upstream's.
        lock = json.loads((resolution/'PYTHON-PACKAGES.lock.json').read_text())
        constraints = work/'build-input-constraints.txt'
        constraints.write_text(''.join(row['package']+'=='+row['version']+'\n'
                                       for row in lock if 'package' in row))
        env['PIP_CONSTRAINT'] = str(constraints)
        env['PIP_BUILD_CONSTRAINT'] = str(constraints)
    else:
        env.update(PIP_NO_INDEX='1', CARGO_NET_OFFLINE='true')
    return env

def normalize(raw, target, source):
    shutil.copytree(raw, target, symlinks=False)
    target = Path(target)
    if (target/'python').is_dir(): (target/'python').rename(target/'BundledPython')
    oldsite = target/'PythonHost/site-packages'
    site = target/'BundledPython/lib/python3.14/site-packages'
    if oldsite.is_dir():
        site.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(oldsite, site, dirs_exist_ok=True)
        shutil.rmtree(oldsite)
    for p in (target/'Frameworks').glob('*.framework/*.origin'):
        text = p.read_text()
        text = text.replace('PythonHost/site-packages/', 'BundledPython/lib/python3.14/site-packages/')
        if text.startswith('python/'): text = 'BundledPython/' + text[len('python/'):]
        p.write_text(text)
    host = source/'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/RuntimeResources/PythonHost'
    if (target/'PythonHost').exists(): shutil.rmtree(target/'PythonHost')
    shutil.copytree(host, target/'PythonHost', ignore=shutil.ignore_patterns('__pycache__','*.pyc'))
    for p in target.rglob('__pycache__'): shutil.rmtree(p)
    if (target/RECEIPT).exists(): (target/RECEIPT).unlink()

def stage(a):
    allow_network = getattr(a, 'allow_build_network', False)
    need(not allow_network or a.mode == 'assemble',
         '--allow-build-network is only valid with --mode assemble')
    source = Path(a.source).resolve()
    resolution = Path(a.resolution).resolve()
    output_arg = Path(a.output).absolute()
    need(not output_arg.is_symlink(), 'Output may not be a symlink')
    output = output_arg.resolve()
    need(output != source and output not in source.parents and
         (source not in output.parents or output.is_relative_to(source/'build')),
         'Output must be outside source or under its generated build/ directory')
    need(output != resolution and resolution not in output.parents and output not in resolution.parents,
         'Canonical resolution inputs are read-only to the adapter')
    recipe = recipes(source, resolution)
    if a.mode == 'reuse':
        record = verify(output)
        need(record['recipe'] == recipe, 'Stale recipe: reassemble using the current source/locks')
        print('PYTHON_RUNTIME_REUSED offline=%d receipt=verified' % bool(record.get('offline')))
        return
    raw = Path(a.runtime).resolve() if a.runtime else resolution/'stage/YingxiaNative/build/ApplePython/iphoneos'
    if a.mode == 'assemble':
        need(sys.platform == 'darwin', 'REQUIRES_APPLE_TOOLCHAIN: assemble is not a Linux success fixture')
        work = Path(a.work).resolve()
        need(work != source and work not in source.parents and
             (source not in work.parents or work.is_relative_to(source/'build')) and
             work != resolution and resolution not in work.parents,
             'Work must be a separate generated tree, not source or canonical resolution')
        work.mkdir(parents=True, exist_ok=True)
        scripts = source/'Packages/YingxiaFilmUI/UpstreamBuildScripts'
        shutil.copytree(scripts, work/'Scripts', dirs_exist_ok=True)
        shutil.copytree(source/'Packages/YingxiaFilmUI/Runtime/PythonHost',
                        work/'Runtime/PythonHost', dirs_exist_ok=True)
        config = resolution/'stage/YingxiaNative/Config/Python'
        shutil.copytree(config, work/'Config/Python', dirs_exist_ok=True)
        offline_resolver = Path(__file__).with_name('readcc_offline_download.py')
        if allow_network:
            shutil.copy2(scripts/'verified_download.py', work/'Scripts/readcc_upstream_download.py')
            shutil.copy2(offline_resolver, work/'Scripts/readcc_offline_download.py')
            shutil.copy2(Path(__file__), work/'Scripts/readcc_python_runtime.py')
            (work/'Scripts/verified_download.py').write_text(BUILD_DOWNLOADER)
        else:
            shutil.copy2(offline_resolver, work/'Scripts/verified_download.py')
        wheelhouse = locked_wheelhouse(resolution,work)
        env = assembly_environment(resolution, work, wheelhouse, allow_network)
        for p in (work/'Scripts').glob('*.sh'): p.chmod(p.stat().st_mode | 0o111)
        subprocess.run(['bash', str(work/'Scripts/build-apple-python.sh'), 'ios'], env=env, check=True)
        raw = work/'build/ApplePython/iphoneos'
    need(raw.is_dir(), 'Native output must be supplied by the pinned Apple builder; no empty output fallback')
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.readcc-python-', dir=output.parent) as tmp:
        candidate = Path(tmp)/'runtime'
        normalize(raw, candidate, source)
        validate(candidate)
        record = {'format':1, 'platform':'iphoneos', 'python_minor':'3.14',
                  'recipe':recipe, 'outputs':inventory(candidate), 'offline':not allow_network,
                  'build_network_allowed':allow_network,
                  'native_entry':'resolution/scripts/build_apple_native.sh',
                  'apple_build_run_by_adapter':a.mode == 'assemble'}
        (candidate/RECEIPT).write_text(json.dumps(record,sort_keys=True,indent=2)+'\n')
        if output.exists():
            need(a.replace, 'Output exists: use --mode reuse or explicitly --replace')
            shutil.rmtree(output)
        candidate.rename(output)
    print('PYTHON_RUNTIME_STAGED offline=%d receipt=written' % (not allow_network))

def embed(a):
    runtime, app = Path(a.runtime).resolve(), Path(a.app).resolve()
    need(os.environ.get('CODE_SIGNING_ALLOWED','NO') == 'NO',
         'This adapter is unsigned-only; signing belongs to the authorized parent builder')
    record = verify(runtime)
    app.mkdir(parents=True, exist_ok=True)
    # Only replace Python-owned resources, never clear the app Frameworks directory.
    previous = app/RECEIPT
    if previous.exists():
        old = json.loads(previous.read_text())
        for name in old.get('outputs',{}):
            rel = Path(name)
            need(not rel.is_absolute() and '..' not in rel.parts, 'Unsafe prior receipt')
            if not (name.startswith('Frameworks/') or name.startswith('BundledPython/')
                    or name.startswith('PythonHost/')): continue
            p = app/rel
            need(not p.is_symlink(), 'Unsafe embedded symlink')
            if p.is_file(): p.unlink()
    for name in record['outputs']:
        p, dst = runtime/name, app/name
        need(not dst.is_symlink() and not any(x.is_symlink() for x in dst.parents), 'Unsafe app destination')
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(p,dst)
        need(digest(dst) == record['outputs'][name], 'Embed hash mismatch: '+name)
    shutil.copy2(runtime/RECEIPT, previous)
    print('PYTHON_RUNTIME_EMBEDDED unsigned=1 hashes=verified')

def main():
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest='command', required=True)
    s = sub.add_parser('stage')
    s.add_argument('--source', type=Path, default=Path(__file__).resolve().parents[1])
    s.add_argument('--resolution', required=True, type=Path)
    s.add_argument('--output', required=True, type=Path)
    s.add_argument('--runtime', type=Path, help='Existing R native entry output, imported without rebuilding')
    s.add_argument('--work', type=Path, default=Path(__file__).resolve().parents[1]/'build/ReadccPythonNative')
    s.add_argument('--mode', choices=('import-native','reuse','assemble'), required=True)
    network = s.add_mutually_exclusive_group()
    network.add_argument('--offline', action='store_true', help='Strict offline assembly (default)')
    network.add_argument('--allow-build-network', action='store_true',
                         help='Assemble only: allow upstream pinned supplemental build inputs')
    s.add_argument('--replace', action='store_true')
    e = sub.add_parser('embed')
    e.add_argument('--runtime', required=True, type=Path)
    e.add_argument('--app', required=True, type=Path)
    v = sub.add_parser('verify')
    v.add_argument('--runtime', required=True, type=Path)
    a = p.parse_args()
    try:
        if a.command == 'stage': stage(a)
        elif a.command == 'embed': embed(a)
        else: verify(a.runtime); print('PYTHON_RUNTIME_VERIFIED')
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print('PYTHON_RUNTIME_ERROR: '+str(error), file=sys.stderr)
        return 1
    return 0

if __name__ == '__main__': sys.exit(main())
