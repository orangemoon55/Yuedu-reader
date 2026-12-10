#!/usr/bin/env python3
"""Fetch pinned public inputs; --plan/--cache-only verify without writes/network."""
import argparse
import ast
import contextlib
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import runpy
import shutil
import stat
import sys
import tempfile
import urllib.parse
import urllib.request
import zipfile

DATA = Path(__file__).with_name('readcc-fetch-data')

def sha(p):
    h = hashlib.sha256()
    with Path(p).open('rb') as f:
        for b in iter(lambda: f.read(1048576), b''): h.update(b)
    return h.hexdigest()

def load(p): return json.loads(Path(p).read_text())

def need(ok, message):
    if not ok: raise ValueError(message)

def inside(root, name):
    rel = PurePosixPath(name)
    need(not rel.is_absolute() and '..' not in rel.parts, 'UNSAFE_PATH '+name)
    p = root.joinpath(*rel.parts)
    need(p.resolve().is_relative_to(root.resolve()), 'UNSAFE_PATH '+name)
    need(not p.is_symlink() and not any(x.is_symlink() for x in p.parents), 'SYMLINK_PATH '+name)
    return p

def records(lock):
    primary = load(DATA/'resolution/DOWNLOADS.lock.json')['artifacts']
    by_name = {}
    rows = []
    for original in primary:
        row = dict(original)
        rel = row.get('local_path', 'downloads/'+row['name'])
        # Three historical rows store only observed_sha256. Their authoritative
        # digest is already pinned independently by the Native4 cache lock.
        digest = row.get('sha256', row.get('observed_sha256'))
        need(digest == lock['cache'].get(rel), 'PRIMARY_LOCK_MISMATCH '+rel)
        row['sha256'] = digest
        by_name[row['name']] = row
        rows.append(row)
    for package in load(DATA/'resolution/PYTHON-PACKAGES.lock.json'):
        rows.extend(package.get('artifacts', []))
        if 'nativeSource' not in package: continue
        row = package['nativeSource']
        canonical = by_name.get(row['name'])
        if canonical:
            need(row.get('url') == canonical['url'], 'NATIVE_SOURCE_URL_CONFLICT '+row['name'])
            if row.get('sha256'):
                need(row['sha256'] == canonical['sha256'], 'NATIVE_SOURCE_HASH_CONFLICT '+row['name'])
            rows.append(canonical)
        else:
            need(bool(row.get('sha256')), 'NATIVE_SOURCE_NOT_PINNED '+row['name'])
            rows.append(row)
    result = {}
    for row in rows:
        rel = row.get('local_path', 'downloads/'+row['name'])
        # Original lock's `path` is a materialized vendor path, not download cache.
        item = dict(row, local_path=rel)
        need(row['url'].startswith('https://'), 'NON_PUBLIC_URL '+rel)
        need(len(row['sha256']) == 64 and all(c in '0123456789abcdef' for c in row['sha256']), 'UNPINNED_HASH '+rel)
        if rel in result:
            need(result[rel]['sha256'] == row['sha256'] and result[rel]['url'] == row['url'], 'LOCK_CONFLICT '+rel)
        result[rel] = item
    return result

def extract_source(archive, dest, source):
    with zipfile.ZipFile(archive) as z:
        for member in z.infolist():
            name = PurePosixPath(member.filename)
            need(name.parts and name.parts[0] == source['root'], 'SOURCE_ROOT_MISMATCH')
            rel = '/'.join(name.parts[1:])
            if not rel: continue
            if not (rel in source['files'] or any(rel == t or rel.startswith(t+'/') for t in source['trees'])): continue
            target = inside(dest, rel)
            mode = member.external_attr >> 16
            need(stat.S_IFMT(mode) in (0, stat.S_IFREG, stat.S_IFDIR), 'UNSUPPORTED_SOURCE_MEMBER '+rel)
            if member.is_dir(): target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with z.open(member) as f, target.open('wb') as out: shutil.copyfileobj(f, out)
                target.chmod((mode & 0o777) or 0o644)

def coverage(lock, rows, source):
    base = DATA/'resolution'
    # Parse the original recipe rather than maintaining a second 145-file list.
    tree = ast.parse((base/'scripts/materialize.py').read_text())
    main = next(n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == 'main')
    trees = ast.literal_eval(main.body[0].iter)
    trees += ['Sources/'+s for s in ast.literal_eval(main.body[1].iter)]
    files = ast.literal_eval(main.body[2].iter)
    need(trees == source['trees'] and files == source['files'], 'SOURCE_RECIPE_CHANGED')
    vendor = {lock['materialized']+'/'+r['path']: r['sha256'] for r in rows.values() if r.get('kind') == 'yingxia-input'}
    covered = {}
    for name, digest in lock['cache'].items():
        if (base/name).is_file():
            need(sha(base/name) == digest, 'BUNDLED_HASH_MISMATCH '+name)
            covered[name] = 'locked-metadata'
        elif name in rows:
            need(rows[name]['sha256'] == digest, 'DOWNLOAD_LOCK_MISMATCH '+name)
            covered[name] = 'pinned-download'
        elif name in vendor:
            need(vendor[name] == digest, 'VENDOR_LOCK_MISMATCH '+name)
            covered[name] = 'materialize-download'
        elif name.startswith(lock['materialized']+'/Vendor/AV3A/reference/') or name.endswith('/AV3A/UWA_Code_Sharing_Policy.pdf'):
            covered[name] = 'materialize-prepare_av3a'
        elif name.startswith(lock['materialized']+'/'):
            rel = name[len(lock['materialized'])+1:]
            if rel in files or any(rel.startswith(t+'/') for t in trees): covered[name] = 'immutable-source'
    need(set(covered) == set(lock['cache']), 'RECIPE_UNCOVERED '+json.dumps(sorted(set(lock['cache'])-set(covered))))
    need(len(covered) == 145, 'UNEXPECTED_NATIVE_CACHE_COUNT')
    need(sum(n.startswith('downloads/') for n in covered) == lock['artifact_count'] == 42, 'UNEXPECTED_DOWNLOAD_COUNT')
    return covered

def verify(cache, repo, lock, rows, source):
    issues = []
    def check(root, name, digest, size=None):
        p = inside(root, name)
        if not p.is_file(): issues.append({'path':name, 'reason':'MISSING', 'sha256':digest}); return
        if sha(p) != digest: issues.append({'path':name, 'reason':'SHA256_MISMATCH', 'sha256':digest})
        elif size is not None and p.stat().st_size != size: issues.append({'path':name, 'reason':'SIZE_MISMATCH', 'bytes':size})
    for name, digest in lock['cache'].items(): check(cache, name, digest)
    for group, root in [('repo',repo), ('adapter',repo/'scripts/native4-data')]:
        for name, digest in lock[group].items(): check(root, name, digest)
    for name, row in rows.items(): check(cache, name, row['sha256'], row.get('bytes'))
    check(cache, 'PYTHON-PACKAGES.lock.json', sha(DATA/'resolution/PYTHON-PACKAGES.lock.json'))
    for name, row in source['python_config'].items(): check(cache, name, row['sha256'])
    return issues

def fetch(row, target):
    if target.is_file():
        need(sha(target) == row['sha256'], 'EXISTING_HASH_MISMATCH '+str(target))
        if row.get('bytes') is not None: need(target.stat().st_size == row['bytes'], 'EXISTING_SIZE_MISMATCH '+str(target))
        return False
    target.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix='.download-', dir=target.parent)
    try:
        with os.fdopen(fd, 'wb') as out:
            request = urllib.request.Request(row['url'], headers={'User-Agent':'ReadccPinnedBootstrap/1'})
            with urllib.request.urlopen(request, timeout=90) as response:
                need(urllib.parse.urlsplit(response.url).scheme == 'https', 'INSECURE_REDIRECT')
                shutil.copyfileobj(response, out)
        need(sha(name) == row['sha256'], 'DOWNLOAD_HASH_MISMATCH '+row['url'])
        if row.get('bytes') is not None: need(Path(name).stat().st_size == row['bytes'], 'DOWNLOAD_SIZE_MISMATCH '+row['url'])
        os.replace(name, target)
    finally:
        if Path(name).exists(): Path(name).unlink()
    return True

def materialize(cache, source):
    # Preserve locked recipe bytes; only substitute its absolute source root at runtime.
    with tempfile.TemporaryDirectory(prefix='.readcc-source-', dir=cache) as tmp:
        dest = Path(tmp)/'source'
        extract_source(cache/'downloads'/source['name'], dest, source)
        with contextlib.redirect_stdout(sys.stderr):
            namespace = runpy.run_path(str(cache/'scripts/materialize.py'), run_name='readcc_materialize')
            namespace['main'].__globals__['Y'] = dest
            (cache/'logs').mkdir(exist_ok=True)
            namespace['main']()
        result = load(cache/'PREPARATION_RESULT.json')
        need(not result['missing'], 'MATERIALIZE_MISSING '+json.dumps(result['missing']))

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--cache', required=True, type=Path)
    p.add_argument('--repo', type=Path, default=Path(__file__).resolve().parents[1])
    p.add_argument('--plan', '--cache-only', dest='offline', action='store_true')
    a = p.parse_args()
    cache, repo = a.cache.resolve(), a.repo.resolve()
    lock = load(repo/'scripts/native4-data/INPUTS.lock.json')
    source = load(DATA/'SOURCE.lock.json')
    rows = records(lock)
    covered = coverage(lock, rows, source)
    downloaded = 0
    if not a.offline:
        need(cache != repo and repo not in cache.parents and cache not in repo.parents, 'CACHE_REPO_OVERLAP')
        cache.mkdir(parents=True, exist_ok=True)
        for original in sorted((DATA/'resolution').rglob('*')):
            if not original.is_file(): continue
            rel = original.relative_to(DATA/'resolution').as_posix()
            target = inside(cache, rel)
            if target.exists(): need(sha(target) == sha(original), 'EXISTING_METADATA_MISMATCH '+rel)
            else:
                target.parent.mkdir(parents=True, exist_ok=True); shutil.copy2(original, target)
        for rel, row in rows.items(): downloaded += fetch(row, inside(cache, rel))
        downloaded += fetch(source, inside(cache, 'downloads/'+source['name']))
        materialize(cache, source)
    issues = verify(cache, repo, lock, rows, source)
    report = {'status':'INPUTS_VERIFIED' if not issues else 'INPUTS_MISSING_OR_INVALID',
              'offline':a.offline, 'downloads_performed':downloaded,
              'recipe_covered':len(covered), 'native_cache_expected':len(lock['cache']),
              'native_downloads_expected':42, 'python_extra_downloads':len(rows)-42,
              'missing_or_invalid':issues, 'built':False}
    print(json.dumps(report, sort_keys=True, separators=(',',':')))
    return 0 if not issues else 1

if __name__ == '__main__':
    try: sys.exit(main())
    except (OSError, ValueError, KeyError, StopIteration, zipfile.BadZipFile) as e:
        print(json.dumps({'status':'BOOTSTRAP_ERROR','error':str(e)}, separators=(',',':')))
        sys.exit(1)
