"""Drop-in upstream verified_download API. Offline cache resolution only."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import tempfile
from urllib.parse import unquote, urlsplit


def sha256(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1048576), b''): h.update(block)
    return h.hexdigest()


def download_verified(url, checksum, target):
    target = Path(target)
    if len(checksum) != 64 or any(c not in '0123456789abcdef' for c in checksum):
        raise ValueError('Expected a pinned SHA-256')
    if target.is_symlink(): raise ValueError('Refusing cache target symlink')
    if target.is_file() and sha256(target) == checksum: return target
    root = Path(os.environ['READCC_PYTHON_INPUT_ROOT']).resolve()
    name = unquote(Path(urlsplit(url).path).name)
    # R is relocatable: use only its existing downloads/materialized/stage/build trees.
    candidates = []
    for folder in ('downloads','materialized','stage','build'):
        base = root/folder
        if base.exists(): candidates.extend(base.rglob(name))
    for candidate in candidates:
        if not candidate.is_file() or sha256(candidate) != checksum: continue
        target.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as f:
            temporary = Path(f.name)
        try:
            shutil.copyfile(candidate, temporary)
            if sha256(temporary) != checksum: raise ValueError('Offline copy changed')
            temporary.replace(target)
        finally:
            if temporary.exists(): temporary.unlink()
        return target
    raise RuntimeError('OFFLINE_CACHE_MISS: '+name+' sha256='+checksum+'; no network fallback')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--url',required=True)
    parser.add_argument('--sha256',required=True)
    parser.add_argument('--output',required=True,type=Path)
    args = parser.parse_args()
    download_verified(args.url,args.sha256,args.output)

if __name__ == '__main__': main()
