"""Offline namespace regression. Run directly, optionally with --ipa PATH."""
import importlib.resources
import json
from pathlib import Path, PurePosixPath
import subprocess
import sys
import tempfile
import unittest
import zipfile

HOST = Path(__file__).resolve().parents[1] / 'Packages/ReadccPythonHost/Sources/ReadccPythonHost'
DEPS = {'requests', 'urllib3', 'idna', 'charset_normalizer', 'certifi', 'typing_extensions.py'}


def extract_dependencies(ipa, site):
    prefix = 'Payload/YueduReader.app/BundledPython/lib/python3.14/site-packages/'
    with zipfile.ZipFile(ipa) as archive:
        for entry in archive.infolist():
            if not entry.filename.startswith(prefix):
                continue
            rel = PurePosixPath(entry.filename[len(prefix):])
            if not rel.parts or rel.parts[0] not in DEPS or '..' in rel.parts:
                continue
            if rel.suffix == '.py' or str(rel) == 'certifi/cacert.pem':
                path = site / rel
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(archive.read(entry))


def fixture(site, tag):
    files = {
        'requests/__init__.py': 'from . import packages, utils\nclass Session: pass\n',
        'requests/packages.py': 'import urllib3\n',
        'requests/utils.py': 'from . import certs\nDEFAULT_CA_BUNDLE_PATH = certs.where()\n',
        'requests/certs.py': 'from certifi import where\n',
        'urllib3/__init__.py': '',
        'certifi/__init__.py': 'from .core import where\n',
        'certifi/core.py': ('from importlib.resources import files\n'
                            'def where(): return str(files("certifi").joinpath("cacert.pem"))\n'),
        'certifi/cacert.pem': tag,
    }
    for name, source in files.items():
        path = site / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(source, encoding='utf-8')


def offline(event, args):
    if event.startswith('socket.'):
        raise AssertionError('Network operation in import test: ' + event)


def check(ipa):
    sys.addaudithook(offline)
    source = (HOST / 'readcc_namespace.py').read_text(encoding='utf-8')
    header = (HOST / 'namespace_source.h').read_text(encoding='utf-8')
    embedded = ''.join(json.loads(line) for line in header.splitlines()[2:-1])
    assert embedded == source, 'Regenerate namespace_source.h'
    dispatch = {'__name__': '_readcc_dispatch'}
    exec(compile(embedded, '<readcc_namespace>', 'exec'), dispatch)
    original_path = sys.path[:]
    original_files = importlib.resources.files
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        film, drama = root / 'film', root / 'drama'
        if ipa:
            extract_dependencies(ipa, film)
            drama = film
        else:
            fixture(film, 'film')
            fixture(drama, 'drama')
        (root / 'host.py').write_text('import requests\n', encoding='utf-8')
        host = dispatch['yingxia_host'](str(root), str(film))
        y = dispatch['_NAMESPACES']['_readcc_yingxia']
        d = dispatch['configure_idj']([str(drama)])
        a, b = host.requests, d.load('requests')
        assert a is not b and a.Session is not b.Session
        for ns, req, site in ((y, a, film), (d, b, drama)):
            assert req.__name__ == ns.prefix + '.requests'
            assert req.packages.urllib3 is ns.load('urllib3')
            assert ns.import_module('requests.utils') is req
            assert ns.import_module('requests', fromlist=('utils',)).utils is ns.load('requests.utils')
            assert ns.dynamic_import('.utils', req.__package__) is req.utils
            ca = site / 'certifi/cacert.pem'
            assert Path(req.utils.DEFAULT_CA_BUNDLE_PATH).samefile(ca) and ca.stat().st_size
            assert ns.load('importlib').resources.files('certifi').joinpath(ca.name).samefile(ca)
            if ipa:
                assert req.utils.default_headers()['User-Agent'].endswith(req.__version__)
                assert 'BEGIN CERTIFICATE' in ns.load('certifi').contents()
        a.Session.readcc_probe = True
        assert not hasattr(b.Session, 'readcc_probe')
        assert dispatch['idj_source_namespace']('local').import_module('requests') is b
        package = root / 'probe'
        package.mkdir()
        (package / '__init__.py').write_text('__all__ = ["child"]\n', encoding='utf-8')
        (package / 'child.py').write_text('from . import sibling\n', encoding='utf-8')
        (package / 'sibling.py').write_text('value = 56\n', encoding='utf-8')
        (package / 'broken.py').write_text('import missing_readcc56_dep\n', encoding='utf-8')
        scope = {'__builtins__': y.builtins, '__package__': y.prefix + '.probe'}
        exec('from probe import *\nfrom . import sibling\nimport requests.utils', scope)
        assert scope['child'].sibling is scope['sibling'] and scope['requests'] is a
        exec('from importlib import metadata, resources\nimport importlib.metadata', scope)
        assert scope['importlib'].metadata is scope['metadata']
        assert scope['resources'] is y.dynamic_import('importlib.resources')
        for stmt in ('from . import broken', 'from probe import broken'):
            try:
                exec(stmt, scope)
            except ModuleNotFoundError as error:
                assert error.name == 'missing_readcc56_dep'
            else:
                raise AssertionError('Missing dependency was masked')
        assert sys.path == original_path and importlib.resources.files is original_files
        assert not any(n.split('.')[0] in DEPS for n in sys.modules)
        print('Python namespace OK:', getattr(a, '__version__', 'synthetic'))


class NamespaceTest(unittest.TestCase):
    def test_offline(self):
        # Keep the import finder, audit hook and modules local to this process.
        subprocess.run([sys.executable, '-I', '-S', '-B', __file__, '--child'], check=True)


if __name__ == '__main__':
    if sys.argv[1:] == ['--child']:
        check(None)
    elif len(sys.argv) == 3 and sys.argv[1] == '--ipa':
        if not sys.flags.isolated or not sys.flags.no_site or not __debug__:
            raise SystemExit('Use python3 -I -S -B scripts/test_python56.py --ipa PATH')
        check(sys.argv[2])
    else:
        unittest.main()
