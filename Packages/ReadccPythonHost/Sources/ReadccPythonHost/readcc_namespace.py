"""Protocol-owned imports; never swap sys.path or unqualified sys.modules entries.
Not a security sandbox. CPython and immutable standard-library modules are shared.
"""
import builtins
import importlib
import importlib.abc
import importlib.machinery
import importlib.resources
import importlib.util
import os
import sys
import threading
import types
from collections.abc import MutableMapping

_NAMESPACES = {}
_LOCK = threading.RLock()
_REAL_IMPORT = builtins.__import__

class Modules(MutableMapping):
    def __init__(self, ns): self.ns = ns
    def key(self, key):
        if key.split('.')[0] in _NAMESPACES: return key
        return self.ns.prefix + '.' + key
    def __getitem__(self, key):
        private = self.key(key)
        if private in sys.modules: return sys.modules[private]
        return sys.modules[key]
    def __setitem__(self, key, value): sys.modules[self.key(key)] = value
    def __delitem__(self, key): del sys.modules[self.key(key)]
    def __iter__(self):
        prefix = self.ns.prefix + '.'
        return iter(set(sys.modules) | {n[len(prefix):] for n in sys.modules if n.startswith(prefix)})
    def __len__(self): return sum(1 for _ in self)

class Loader(importlib.abc.Loader):
    def __init__(self, ns, wrapped): self.ns, self.wrapped = ns, wrapped
    def create_module(self, spec): return self.wrapped.create_module(spec)
    def get_resource_reader(self, fullname):
        reader = getattr(self.wrapped, 'get_resource_reader', None)
        return reader(fullname) if reader else None
    def exec_module(self, module):
        module.__dict__['__builtins__'] = self.ns.builtins
        self.wrapped.exec_module(module)

class Finder(importlib.abc.MetaPathFinder):
    def find_spec(self, fullname, path=None, target=None):
        prefix, _, suffix = fullname.partition('.')
        ns = _NAMESPACES.get(prefix)
        if not ns or not suffix: return None
        # Only first-level lookup uses protocol roots. Children use their parent's __path__.
        roots = ns.search(suffix) if '.' not in suffix else path
        spec = importlib.machinery.PathFinder.find_spec(fullname, roots)
        if spec and spec.loader and hasattr(spec.loader, 'get_code'):
            spec.loader = Loader(ns, spec.loader)
        return spec

sys.meta_path.insert(0, Finder())

class Namespace:
    overlays = {'urllib', 'http', 'concurrent'}
    def __init__(self, name, roots, parent=None):
        self.parent = parent
        if parent is not None: self.overlays = set()
        self.prefix = '_readcc_' + name
        self.roots = list(dict.fromkeys(os.path.realpath(p) for p in roots if p))
        self.builtins = dict(vars(builtins), __import__=self.import_module)
        self.facades = {}
        pkg = types.ModuleType(self.prefix)
        pkg.__path__ = self.roots
        pkg.__package__ = self.prefix
        _NAMESPACES[self.prefix] = self
        sys.modules[self.prefix] = pkg
        self.facades['sys'] = types.ModuleType('sys')
        self.facades['sys'].__dict__.update(vars(sys))
        self.facades['sys'].modules = Modules(self)
        self.facades['sys'].path = list(self.roots)
        # A private time facade prevents Yingxia's cancellation-aware sleep replacing IDJ sleep.
        import time
        self.facades['time'] = types.ModuleType('time')
        self.facades['time'].__dict__.update(vars(parent.facades['time'] if parent else time))
        proxy = types.ModuleType('importlib')
        proxy.__dict__.update(vars(importlib))
        proxy.import_module = self.dynamic_import
        # Submodules such as metadata can be imported after this snapshot.
        proxy.__getattr__ = lambda key: getattr(importlib, key)
        self.facades['importlib'] = proxy
        # certifi calls files('certifi') while requests.utils is initializing.
        # Resolve the anchor here, before stdlib resources does a global import.
        resources = types.ModuleType('importlib.resources')
        resources.__dict__.update(vars(importlib.resources))
        resources.files = self.resource_files
        proxy.resources = self.facades['importlib.resources'] = resources
    def resource_files(self, anchor=None, **kwargs):
        if 'package' in kwargs:
            if anchor is not None: raise TypeError('multiple resource anchors')
            anchor = kwargs.pop('package')
        if anchor is None:
            anchor = sys._getframe(1).f_globals['__name__']
        if isinstance(anchor, str): anchor = self.dynamic_import(anchor)
        return importlib.resources.files(anchor, **kwargs)
    def search(self, name):
        first = name.split('.')[0]
        # Find the stock package without importing or mutating its global instance.
        if first in self.overlays:
            spec = importlib.machinery.PathFinder.find_spec(first, sys.path)
            if spec and spec.origin: return [os.path.dirname(os.path.dirname(spec.origin))]
        return self.roots
    def owns(self, name):
        first = name.split('.')[0]
        if first in self.overlays or first in self.facades: return True
        return importlib.machinery.PathFinder.find_spec(self.prefix+'.'+first, self.roots) is not None
    def load(self, name):
        if name in self.facades: return self.facades[name]
        if name.startswith('importlib.'): return importlib.import_module(name)
        return importlib.import_module(self.prefix+'.'+name)
    def dynamic_import(self, name, package=None):
        if name.startswith('.'):
            name = importlib.util.resolve_name(name, package)
        if name.startswith(self.prefix+'.'): return importlib.import_module(name)
        if self.owns(name): return self.load(name)
        if self.parent is not None: return self.parent.dynamic_import(name, package)
        return importlib.import_module(name, package)
    def import_module(self, name, globals=None, locals=None, fromlist=(), level=0):
        # The loader already assigns the qualified __spec__ and __package__.
        # Let CPython bind children, expand __all__ and report missing dependencies.
        if level or name.startswith(self.prefix+'.'):
            return _REAL_IMPORT(name, globals, locals, fromlist, level)
        if not self.owns(name):
            if self.parent is not None:
                return self.parent.import_module(name, globals, locals, fromlist, level)
            return _REAL_IMPORT(name, globals, locals, fromlist, level)
        first = name.partition('.')[0]
        if first == 'importlib':
            module = _REAL_IMPORT(name, globals, locals, fromlist, level)
            return self.facades.get(module.__name__, module)
        if fromlist and first not in self.facades:
            return _REAL_IMPORT(self.prefix+'.'+name, globals, locals, fromlist, 0)
        module = self.load(name)
        # Plain `import pkg.child` must bind pkg, never the synthetic root.
        return module if name == first else self.load(first)
    def add_path(self, path):
        if path not in self.roots: self.roots.append(path)


def configure_idj(paths):
    with _LOCK:
        ns = _NAMESPACES.get('_readcc_idj')
        if ns is None: ns = Namespace('idj', paths)
        else:
            for p in paths: ns.add_path(p)
        return ns

_IDJ_SOURCES = {}

def idj_source_namespace(key):
    """Only caller-added source roots are per-source; protocol shims/base retain IDJ semantics."""
    import hashlib
    with _LOCK:
        parent = _NAMESPACES['_readcc_idj']
        ns = _IDJ_SOURCES.get(key)
        if ns is None:
            if len(_IDJ_SOURCES) >= 32: raise RuntimeError('IDJ source limit (32) reached')
            name = 'idj_source_' + hashlib.sha256(key.encode()).hexdigest()[:24]
            ns = _IDJ_SOURCES[key] = Namespace(name, parent.roots[2:], parent=parent)
        return ns

def idj_source_drop(key):
    with _LOCK:
        ns = _IDJ_SOURCES.pop(key, None)
        if ns is None: return
        for name in tuple(sys.modules):
            if name == ns.prefix or name.startswith(ns.prefix+'.'): sys.modules.pop(name, None)
        _NAMESPACES.pop(ns.prefix, None)

def idj_import(name): return _NAMESPACES['_readcc_idj'].load(name)
def idj_add_path(path): _NAMESPACES['_readcc_idj'].add_path(path)

def yingxia_host(folder, site):
    with _LOCK:
        ns = _NAMESPACES.get('_readcc_yingxia')
        if ns is None: ns = Namespace('yingxia', [folder, site, os.path.join(folder,'site-packages')])
        elif ns.roots[:2] != [os.path.realpath(folder), os.path.realpath(site)]:
            raise RuntimeError('Yingxia resource roots changed after attachment')
        return ns.load('host')


def idj_compat_install():
    ns = _NAMESPACES.get('_readcc_idj')
    if ns is not None: ns.load('idj_compat').install()

def configure_idj_string(paths):
    ns = configure_idj(paths.split(os.pathsep))
    idj_compat_install()
    return ''
