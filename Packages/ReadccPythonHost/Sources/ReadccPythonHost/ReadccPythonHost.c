// One process-lifetime CPython 3.14 owner, using the byte-locked official public headers.
#include "ReadccPythonHost.h"
#include "Python.h"
#include "namespace_source.h"

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <unistd.h>
#include <wchar.h>

#include "idj_boot.h"

typedef PyObject pyobj;
typedef PyThreadState pyts;
typedef PyMethodDef pymethod;
typedef PyModuleDef_Slot pyslot;
#define METH_ARGS METH_VARARGS
#define METH_NONE METH_NOARGS
#define SLOT_EXEC Py_mod_exec
#define FILE_INPUT Py_file_input
#define PY_FUNCTIONS(X) X(Py_GetVersion) \
    X(PyImport_ImportModule) \
    X(PyImport_AddModule) \
    X(PyModuleDef_Init) \
    X(PyModule_AddObjectRef) \
    X(PyModule_GetDict) \
    X(PyDict_GetItemString) \
    X(PyDict_SetItemString) \
    X(PyEval_GetBuiltins) \
    X(Py_CompileString) \
    X(PyEval_EvalCode) \
    X(PyObject_GetAttrString) \
    X(PyObject_Str) \
    X(PyObject_CallObject) \
    X(PyTuple_New) \
    X(PyTuple_Size) \
    X(PyTuple_GetItem) \
    X(PyTuple_SetItem) \
    X(PyUnicode_FromString) \
    X(PyUnicode_DecodeUTF8) \
    X(PyUnicode_AsUTF8AndSize) \
    X(PyUnicode_AsEncodedString) \
    X(PyBytes_AsStringAndSize) \
    X(PyLong_FromUnsignedLongLong) \
    X(PyLong_AsUnsignedLongLong) \
    X(PyErr_NewException) \
    X(PyErr_GetRaisedException) \
    X(PyErr_Occurred) \
    X(PyErr_SetString) \
    X(PyErr_Clear) \
    X(Py_IncRef) \
    X(Py_DecRef) \
    X(PyGC_Collect) \
    X(PyGILState_Ensure) \
    X(PyGILState_Release) \
    X(PyEval_SaveThread) \
    X(PyEval_RestoreThread) \
    X(PyThread_get_thread_ident) \
    X(PyThreadState_SetAsyncExc) \
    X(PyInitConfig_Create) \
    X(PyInitConfig_Free) \
    X(PyInitConfig_GetError) \
    X(PyInitConfig_HasOption) \
    X(PyInitConfig_SetInt) \
    X(PyInitConfig_SetStr) \
    X(PyInitConfig_SetStrList) \
    X(PyInitConfig_AddModule) \
    X(Py_InitializeFromInitConfig) \
    X(Py_IsInitialized) \
    X(PySys_GetObject)
#define PY_POINTERS(X) X(PyExc_BaseException) X(PyExc_RuntimeError) X(PyExc_TypeError) X(PyExc_ValueError)
static struct {
#define X(name) __typeof__(&name) f_##name;
 PY_FUNCTIONS(X)
#undef X
#define X(name) pyobj *f_##name;
 PY_POINTERS(X)
#undef X
 pyobj *None;
} py;
static idjpy_host_fn g_host;
static _Atomic int g_state;          // 0 = not started, 1 = starting or failed, 2 = running
static char g_version[24];
static pyobj *g_interrupted;         // _idj_host.Interrupted
static pyobj *g_boot;                // dict of the boot module

// MARK: - Small helpers

static char *fmt(const char *f, ...) __attribute__((format(printf, 1, 2)));
static char *fmt(const char *f, ...) {
    va_list ap;
    va_start(ap, f);
    char *s = NULL;
    if (vasprintf(&s, f, ap) < 0) s = NULL;
    va_end(ap);
    return s;
}

static char *dup_n(const char *s, size_t n) {
    char *r = malloc(n + 1);
    if (!r) return NULL;
    memcpy(r, s, n);
    r[n] = 0;
    return r;
}

static void decref(pyobj *o) { if (o) py.f_Py_DecRef(o); }

/// UTF-8 view of a str (lone surrogates become '?'). *hold must be released after use; NULL with an exception set.
static const char *utf8(pyobj *s, ssize_t *n, pyobj **hold) {
    *hold = NULL;
    const char *p = py.f_PyUnicode_AsUTF8AndSize(s, n);
    if (p) return p;
    py.f_PyErr_Clear();
    pyobj *b = py.f_PyUnicode_AsEncodedString(s, "utf-8", "replace");
    if (!b) return NULL;
    char *q = NULL;
    if (py.f_PyBytes_AsStringAndSize(b, &q, n) != 0) { decref(b); return NULL; }
    *hold = b;
    return q;
}

static char *copy_str(pyobj *s) {
    ssize_t n = 0;
    pyobj *hold = NULL;
    const char *p = utf8(s, &n, &hold);
    char *r = p ? dup_n(p, (size_t)n) : NULL;
    decref(hold);
    return r;
}

// MARK: - Per native thread: spider key + owner

typedef struct { char *key; uint64_t owner; } context;
static pthread_key_t g_context_key;
static pthread_once_t g_context_once = PTHREAD_ONCE_INIT;
static void context_free(void *p) {
    context *c = p;
    if (c) { free(c->key); free(c); }
}
static void context_init(void) { pthread_key_create(&g_context_key, context_free); }
static context *context_get(void) {
    pthread_once(&g_context_once, context_init);
    context *c = pthread_getspecific(g_context_key);
    if (!c && (c = calloc(1, sizeof *c))) pthread_setspecific(g_context_key, c);
    return c;
}
static void context_set_key(const char *key) {
    context *c = context_get();
    if (!c) return;
    char *k = strdup(key);
    free(c->key);
    c->key = k;
}

/// Python threads started by scripts (threading.Thread), so an interrupt reaches them too. Guarded by the GIL.
typedef struct child { unsigned long tid; uint64_t owner; struct child *next; } child;
static child *g_children;
static void child_add(unsigned long tid, uint64_t owner) {
    child *c = malloc(sizeof *c);
    if (!c) return;
    *c = (child){ tid, owner, g_children };
    g_children = c;
}
static void child_remove(unsigned long tid) {
    for (child **p = &g_children; *p; p = &(*p)->next) {
        if ((*p)->tid == tid) { child *c = *p; *p = c->next; free(c); return; }
    }
}
static void children_interrupt(uint64_t owner) {
    for (child *c = g_children; c; c = c->next) if (c->owner == owner) py.f_PyThreadState_SetAsyncExc(c->tid, g_interrupted);
}

// MARK: - _idj_host

static pyobj *none(void) { py.f_Py_IncRef(py.None); return py.None; }

/// Argument i as a C string without embedded NULs.
static const char *arg_str(pyobj *args, ssize_t i, pyobj **hold) {
    ssize_t n = 0;
    pyobj *o = py.f_PyTuple_GetItem(args, i);
    const char *s = o ? utf8(o, &n, hold) : NULL;
    if (s && strlen(s) != (size_t)n) { py.f_PyErr_SetString(py.f_PyExc_ValueError, "embedded null character"); return NULL; }
    return s;
}

static bool want(pyobj *args, ssize_t n, const char *what) {
    if (py.f_PyTuple_Size(args) == n) return true;
    py.f_PyErr_SetString(py.f_PyExc_TypeError, what);
    return false;
}

static pyobj *host_call(pyobj *self, pyobj *args) {
    (void)self;
    if (!want(args, 2, "call(name, args_json)")) return NULL;
    pyobj *h0 = NULL, *h1 = NULL, *out = NULL;
    const char *name = arg_str(args, 0, &h0), *json = name ? arg_str(args, 1, &h1) : NULL;
    if (json) {
        context *c = context_get();
        char *key = strdup(c && c->key ? c->key : "");
        pyts *ts = py.f_PyEval_SaveThread();
        char *r = key && g_host ? g_host(key, name, json) : NULL;
        py.f_PyEval_RestoreThread(ts);
        free(key);
        if (r) out = py.f_PyUnicode_DecodeUTF8(r, (ssize_t)strlen(r), "replace");
        else py.f_PyErr_SetString(py.f_PyExc_RuntimeError, "host call failed");
        free(r);
    }
    decref(h0);
    decref(h1);
    return out;
}

static pyobj *host_get_key(pyobj *self, pyobj *args) {
    (void)self; (void)args;
    context *c = context_get();
    return py.f_PyUnicode_FromString(c && c->key ? c->key : "");
}

static pyobj *host_set_key(pyobj *self, pyobj *args) {
    (void)self;
    if (!want(args, 1, "set_key(key)")) return NULL;
    pyobj *h = NULL;
    const char *k = arg_str(args, 0, &h);
    if (k) context_set_key(k);
    decref(h);
    return k ? none() : NULL;
}

/// (key, owner) of this thread, for a thread it starts.
static pyobj *host_context(pyobj *self, pyobj *args) {
    (void)args;
    context *c = context_get();
    pyobj *t = py.f_PyTuple_New(2), *k = host_get_key(self, NULL), *o = py.f_PyLong_FromUnsignedLongLong(c ? c->owner : 0);
    if (!t || !k || !o) { decref(t); decref(k); decref(o); return NULL; }
    py.f_PyTuple_SetItem(t, 0, k);   // steals
    py.f_PyTuple_SetItem(t, 1, o);
    return t;
}

static pyobj *host_enter(pyobj *self, pyobj *args) {
    (void)self;
    if (!want(args, 2, "enter(key, owner)")) return NULL;
    pyobj *h = NULL;
    const char *k = arg_str(args, 0, &h);
    unsigned long long owner = k ? py.f_PyLong_AsUnsignedLongLong(py.f_PyTuple_GetItem(args, 1)) : 0;
    bool ok = k && !(owner == (unsigned long long)-1 && py.f_PyErr_Occurred());
    if (ok) {
        context_set_key(k);
        context *c = context_get();
        if (c) c->owner = owner;
        if (owner) child_add(py.f_PyThread_get_thread_ident(), owner);
    }
    decref(h);
    return ok ? none() : NULL;
}

static pyobj *host_leave(pyobj *self, pyobj *args) {
    (void)self; (void)args;
    child_remove(py.f_PyThread_get_thread_ident());
    return none();
}

static pymethod g_methods[] = {
    { "call", host_call, METH_ARGS, "call(name, args_json) -> str" },
    { "get_key", host_get_key, METH_NONE, "spider key of this thread" },
    { "set_key", host_set_key, METH_ARGS, "set_key(key)" },
    { "context", host_context, METH_NONE, NULL },
    { "enter", host_enter, METH_ARGS, NULL },
    { "leave", host_leave, METH_NONE, NULL },
    { NULL, NULL, 0, NULL },
};

static int host_exec(pyobj *m) {
    if (!g_interrupted) g_interrupted = py.f_PyErr_NewException("_idj_host.Interrupted", py.f_PyExc_BaseException, NULL);
    return g_interrupted ? py.f_PyModule_AddObjectRef(m, "Interrupted", g_interrupted) : -1;
}

static pyslot g_slots[] = { { SLOT_EXEC, (void *)host_exec }, { 0, NULL } };
static PyModuleDef g_module = { PyModuleDef_HEAD_INIT, .m_name = "_idj_host", .m_size = 0, .m_methods = g_methods, .m_slots = g_slots };
static pyobj *init_host_module(void) { return py.f_PyModuleDef_Init(&g_module); }

// MARK: - Errors

/// Takes the current exception: one line + full traceback, both malloc'ed.
static void take_error(char **err, char **trace) {
    pyobj *e = py.f_PyErr_GetRaisedException();
    pyobj *fn = g_boot ? py.f_PyDict_GetItemString(g_boot, "describe") : NULL;   // borrowed
    pyobj *args = e && fn ? py.f_PyTuple_New(1) : NULL, *r = NULL;
    if (args) {
        py.f_PyTuple_SetItem(args, 0, e);   // steals
        r = py.f_PyObject_CallObject(fn, args);
        py.f_Py_DecRef(args);
    } else {
        decref(e);
    }
    if (r) {
        pyobj *a = py.f_PyTuple_GetItem(r, 0), *b = py.f_PyTuple_GetItem(r, 1);
        if (a) *err = copy_str(a);
        if (b) *trace = copy_str(b);
        py.f_Py_DecRef(r);
    }
    py.f_PyErr_Clear();
    if (!*err) *err = strdup("Python error");
    if (!*trace) *trace = strdup(*err ? *err : "");
}

static void call_boot(const char *name) {
    pyobj *fn = g_boot ? py.f_PyDict_GetItemString(g_boot, name) : NULL;
    if (fn) decref(py.f_PyObject_CallObject(fn, NULL));
    py.f_PyErr_Clear();
}

// MARK: - Start

static void *g_library;
static pthread_mutex_t start_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t start_cond = PTHREAD_COND_INITIALIZER;
static int start_state;
static char *start_failure;
static char *owner_library, *owner_home;
static char *canonical_path(const char *path) {
    if (!path || !*path) return NULL;
    char *r=realpath(path,NULL); return r?r:strdup(path);
}
static pyobj *g_namespaces;
static char *resolve(void *lib) {
#define X(name) if (!(py.f_##name = (__typeof__(&name))dlsym(lib, #name))) return fmt("missing symbol %s", #name);
    PY_FUNCTIONS(X)
#undef X
#define X(name) if (!dlsym(lib,#name)) return fmt("missing symbol %s",#name);
    PY_POINTERS(X)
#undef X
    py.None = dlsym(lib,"_Py_NoneStruct");
    return py.None ? NULL : strdup("missing _Py_NoneStruct");
}
static void resolve_exceptions(void *lib) {
#define X(name) py.f_##name = *(pyobj **)dlsym(lib,#name);
    PY_POINTERS(X)
#undef X
}
static char *check_version(void) {
    const char *v = py.f_Py_GetVersion(); int a=0,b=0,c=0;
    sscanf(v,"%d.%d.%d",&a,&b,&c);
    if (a!=3 || b!=14 || strstr(v,"free-threading")) return fmt("requires CPython 3.14 GIL; got %s",v);
    snprintf(g_version,sizeof g_version,"%d.%d.%d",a,b,c); return NULL;
}
// Registration callback is part of the canonical C target, always available even when Y starts first.
static int register_clients(PyInitConfig *config) {
    return py.f_PyInitConfig_AddModule(config,"_idj_host",init_host_module);
}
static char *initialise(const char *home, const char *executable) {
    PyInitConfig *c=py.f_PyInitConfig_Create();
    if (!c) return strdup("PyInitConfig allocation failed");
    int rc=0;
#define SETI(n,v) if (!rc && py.f_PyInitConfig_SetInt(c,n,v)<0) rc=-1
#define SETS(n,v) if (!rc && py.f_PyInitConfig_SetStr(c,n,v)<0) rc=-1
    SETS("home",home); SETS("executable",executable); SETS("program_name",executable);
    SETI("isolated",1); SETI("use_environment",0); SETI("site_import",0);
    SETI("write_bytecode",0); SETI("install_signal_handlers",0); SETI("utf8_mode",1);
    if (py.f_PyInitConfig_HasOption(c,"use_system_logger")) { SETI("use_system_logger",1); }
    // Only standard library paths are global. Protocol paths are owned by namespace loaders.
    char *std=fmt("%s/lib/python3.14",home), *zip=fmt("%s/lib/python314.zip",home), *dyn=fmt("%s/lib/python3.14/lib-dynload",home);
    char *paths[]={zip,std,dyn};
    if (!std || !zip || !dyn) rc=-1;
    if (!rc && py.f_PyInitConfig_SetStrList(c,"module_search_paths",3,paths)<0) rc=-1;
    SETI("module_search_paths_set",1);
    if (!rc && register_clients(c)<0) rc=-1;
    if (!rc) rc=py.f_Py_InitializeFromInitConfig(c);
    char *error=NULL;
    if (rc<0) { const char *s=NULL; py.f_PyInitConfig_GetError(c,&s); error=fmt("Python init: %s",s?s:"unknown"); }
    free(std); free(zip); free(dyn); py.f_PyInitConfig_Free(c); return error;
#undef SETI
#undef SETS
}
static char *run_namespace(void) {
    pyobj *mod=py.f_PyImport_AddModule("_readcc_dispatch");
    pyobj *dict=mod?py.f_PyModule_GetDict(mod):NULL;
    pyobj *code=dict?py.f_Py_CompileString(namespace_source,"<readcc_namespace>",FILE_INPUT):NULL;
    pyobj *r=code?py.f_PyEval_EvalCode(code,dict,dict):NULL;
    decref(code);
    if (!r) { char *e=NULL,*t=NULL; take_error(&e,&t); free(t); return e; }
    decref(r); py.f_Py_IncRef(dict); g_namespaces=dict; return NULL;
}
static pyobj *ns_call(const char *name, const char *a, const char *b) {
    pyobj *fn=g_namespaces?py.f_PyDict_GetItemString(g_namespaces,name):NULL;
    pyobj *args=fn?py.f_PyTuple_New(b?2:1):NULL;
    if (!args) return NULL;
    pyobj *x=py.f_PyUnicode_FromString(a);
    if (!x) { decref(args); return NULL; }
    py.f_PyTuple_SetItem(args,0,x);
    if (b) { x=py.f_PyUnicode_FromString(b); if (!x) { decref(args); return NULL; } py.f_PyTuple_SetItem(args,1,x); }
    pyobj *r=py.f_PyObject_CallObject(fn,args); decref(args); return r;
}
/// Standard streams, thread bookkeeping and error formatting (idj_boot.h), then idj_compat.install() if it exists.
static char *run_boot(void) {
    pyobj *mod = py.f_PyImport_AddModule("_idj_boot");   // borrowed
    pyobj *dict = mod ? py.f_PyModule_GetDict(mod) : NULL;
    pyobj *code = NULL, *r = NULL;
    if (dict && py.f_PyDict_SetItemString(dict, "__builtins__", py.f_PyEval_GetBuiltins()) == 0)
        code = py.f_Py_CompileString(idj_boot_source, "<idj_boot>", FILE_INPUT);
    if (code) r = py.f_PyEval_EvalCode(code, dict, dict);
    decref(code);
    if (!r) {   // the traceback helper is what failed to load
        pyobj *e = py.f_PyErr_GetRaisedException(), *text = e ? py.f_PyObject_Str(e) : NULL;
        char *detail = text ? copy_str(text) : NULL;
        py.f_PyErr_Clear();
        decref(text);
        decref(e);
        char *m = fmt("bootstrap failed: %s", detail ? detail : "?");
        free(detail);
        return m;
    }
    decref(r);
    py.f_Py_IncRef(dict);
    g_boot = dict;
    call_boot("compat");
    return NULL;
}

int ReadccPythonStart(const char *library, const char *home, const char *executable, char **err) {
    *err=NULL;
    char *lib_path=canonical_path(library), *home_path=canonical_path(home);
    if (!lib_path || !home_path || !executable) {
        free(lib_path); free(home_path); *err=strdup("invalid Python owner paths"); return -1;
    }
    pthread_mutex_lock(&start_lock);
    while (start_state==1) pthread_cond_wait(&start_cond,&start_lock);
    if (start_state==2 || start_state==3) {
        int rc=start_state==2?0:-1;
        if (!rc && (strcmp(owner_library,lib_path) || strcmp(owner_home,home_path))) {
            rc=-1; *err=strdup("Python owner conflict: library/home differ from canonical owner");
        } else if (rc) *err=strdup(start_failure?start_failure:"Python failed");
        free(lib_path); free(home_path);
        pthread_mutex_unlock(&start_lock); return rc;
    }
    owner_library=lib_path; owner_home=home_path;
    start_state=1; pthread_mutex_unlock(&start_lock);
    // No client owns dlopen/Initialize/Finalize. A foreign initialized runtime is an explicit error.
    g_library=dlopen(library,RTLD_NOW|RTLD_GLOBAL);
    if (!g_library) *err=strdup(dlerror());
    if (!*err) *err=resolve(g_library);
    if (!*err) *err=check_version();
    if (!*err && py.f_Py_IsInitialized()) *err=strdup("foreign Python already initialized");
    if (!*err) {
        struct sigaction sa;
        if (sigaction(SIGPIPE,NULL,&sa)==0 && sa.sa_handler==SIG_DFL) signal(SIGPIPE,SIG_IGN);
        for (int fd=0;fd<3;fd++) if (fcntl(fd,F_GETFD)==-1 && errno==EBADF) (void)open("/dev/null",O_RDWR);
        *err=initialise(home,executable);
        if (!*err) {
            resolve_exceptions(g_library); *err=run_namespace();
            if (!*err) *err=run_boot();
            (void)py.f_PyEval_SaveThread();
        }
    }
    pthread_mutex_lock(&start_lock);
    if (*err) { start_failure=strdup(*err); start_state=3; } else { start_state=2; atomic_store(&g_state,2); }
    pthread_cond_broadcast(&start_cond); pthread_mutex_unlock(&start_lock); return *err?-1:0;
}
static pthread_mutex_t idj_lock=PTHREAD_MUTEX_INITIALIZER;
static int idj_ready;
static char *idj_failure;
int idjpy_start(const char *library,const char *home,const char *paths,const char *executable,idjpy_host_fn host,char **err) {
    if (ReadccPythonStart(library,home,executable,err)) return -1;
    pthread_mutex_lock(&idj_lock);
    if (!idj_ready && !idj_failure) {
        g_host=host;
        int gil=py.f_PyGILState_Ensure();
        pyobj *r=ns_call("configure_idj_string",paths,NULL);
        if (!r) { char *trace=NULL; take_error(&idj_failure,&trace); free(trace); }
        else { decref(r); idj_ready=1; }
        py.f_PyGILState_Release(gil);
    }
    *err=idj_failure?strdup(idj_failure):NULL;
    if (idj_ready && g_host!=host) *err=strdup("Python owner conflict: IDJ callback already attached");
    pthread_mutex_unlock(&idj_lock); return *err?-1:0;
}
const char *idjpy_version(void) { return atomic_load(&g_state) == 2 ? g_version : NULL; }

int idjpy_add_path(const char *path) {
    if (atomic_load(&g_state) != 2) return -1;
    int gil = py.f_PyGILState_Ensure();
    pyobj *fn = py.f_PyDict_GetItemString(g_namespaces, "idj_add_path"), *args = py.f_PyTuple_New(1), *s = py.f_PyUnicode_FromString(path);
    pyobj *r = NULL;
    if (fn && args && s) {
        py.f_PyTuple_SetItem(args, 0, s);   // steals
        s = NULL;
        r = py.f_PyObject_CallObject(fn, args);
    }
    int rc = r ? 0 : -1;
    decref(r);
    decref(s);
    decref(args);
    py.f_PyErr_Clear();
    py.f_PyGILState_Release(gil);
    return rc;
}

// MARK: - Spider threads

struct idjpy_thread {
    char *key;
    uint64_t owner;
    bool attached;
    int gil;
    pyts *ts;
    // Guarded by the GIL:
    uint64_t serial;      // running call, 0 = none
    unsigned long tid;
};

idjpy_thread *idjpy_thread_new(const char *key) {
    static _Atomic uint64_t owners;
    idjpy_thread *t = calloc(1, sizeof *t);
    if (!t) abort();
    t->key = strdup(key);
    t->owner = atomic_fetch_add(&owners, 1) + 1;
    return t;
}

void idjpy_thread_free(idjpy_thread *t) {
    free(t->key);
    free(t);
}

void idjpy_thread_attach(idjpy_thread *t) {
    if (t->attached || atomic_load(&g_state) != 2) return;
    t->gil = py.f_PyGILState_Ensure();
    t->ts = py.f_PyEval_SaveThread();
    t->attached = true;
}

void idjpy_thread_detach(idjpy_thread *t) {
    if (!t->attached) return;
    t->attached = false;
    py.f_PyEval_RestoreThread(t->ts);
    children_interrupt(t->owner);
    py.f_PyGC_Collect();
    py.f_PyErr_Clear();
    py.f_PyGILState_Release(t->gil);   // last reference: deletes the thread state and releases the GIL
}

#define IDJ_MAX_ARGS 64
#define IDJ_MAX_INPUT_BYTES (4u * 1024u * 1024u)
#define IDJ_MAX_RESULT_BYTES (8u * 1024u * 1024u)
char *idjpy_call(idjpy_thread *t, uint64_t serial, const char *module, const char *func, const char *const *args, int nargs,
                 char **err, char **trace) {
    *err = *trace = NULL;
    if (atomic_load(&g_state) != 2) {
        *err = strdup("Python is not running");
        *trace = strdup("");
        return NULL;
    }
    int gil = py.f_PyGILState_Ensure();
    if (!t || !serial || nargs<0 || nargs>IDJ_MAX_ARGS || !module || !func || t->serial) {
        *err=strdup("invalid or busy IDJ call handle"); *trace=strdup("");
        py.f_PyGILState_Release(gil); return NULL;
    }
    size_t input_bytes=strlen(module)+strlen(func);
    for (int i=0;i<nargs;i++) {
        if (!args || !args[i]) { *err=strdup("null IDJ argument"); *trace=strdup(""); py.f_PyGILState_Release(gil); return NULL; }
        input_bytes += strlen(args[i]);
    }
    if (input_bytes > IDJ_MAX_INPUT_BYTES) { *err=strdup("IDJ call exceeds 4 MiB input limit"); *trace=strdup(""); py.f_PyGILState_Release(gil); return NULL; }
    context *c = context_get();
    char *old_key=c&&c->key?strdup(c->key):NULL;
    uint64_t old_owner=c?c->owner:0;
    context_set_key(t->key ? t->key : "");
    if (c) c->owner = t->owner;
    t->tid = py.f_PyThread_get_thread_ident();
    t->serial = serial;

    pyobj *mod = ns_call("idj_import",module,NULL), *fn = mod ? py.f_PyObject_GetAttrString(mod, func) : NULL;
    pyobj *tuple = fn ? py.f_PyTuple_New(nargs) : NULL, *res = NULL;
    bool ok = tuple != NULL;
    for (int i = 0; ok && i < nargs; i++) {
        pyobj *s = py.f_PyUnicode_DecodeUTF8(args[i], (ssize_t)strlen(args[i]), "replace");
        ok = s && py.f_PyTuple_SetItem(tuple, i, s) == 0;
    }
    if (ok) res = py.f_PyObject_CallObject(fn, tuple);

    // No bytecode runs between the return above and here: an interrupt that came too late is dropped, not left to hit
    // the next call on this thread.
    t->serial = 0;
    py.f_PyThreadState_SetAsyncExc(t->tid, NULL);

    char *out = NULL;
    if (res) {
        out = res == py.None ? strdup("") : copy_str(res);
        if (out && strlen(out) > IDJ_MAX_RESULT_BYTES) { free(out); out=NULL; *err=strdup("IDJ result exceeds 8 MiB limit"); *trace=strdup(""); }
    }
    if (!out && !*err) take_error(err, trace);
    decref(res);
    decref(tuple);
    decref(fn);
    decref(mod);
    call_boot("flush");
    context_set_key(old_key?old_key:""); if (c) c->owner=old_owner; free(old_key);
    py.f_PyGILState_Release(gil);
    return out;
}

int idjpy_interrupt(idjpy_thread *t, uint64_t serial) {
    if (!serial || atomic_load(&g_state) != 2) return 0;
    int gil = py.f_PyGILState_Ensure(), hit = 0;
    if (t->serial == serial) {
        hit = py.f_PyThreadState_SetAsyncExc(t->tid, g_interrupted) > 0;
        children_interrupt(t->owner);
    }
    py.f_PyGILState_Release(gil);
    return hit;
}

void idjpy_free(char *s) { free(s); }

#include "yingxia_request.inc"
