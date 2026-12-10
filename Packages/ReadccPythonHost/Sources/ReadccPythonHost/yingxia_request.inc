// Included by the canonical translation unit; no second owner or Python API table.
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif
#include <limits.h>
static char *envelope(const char *message) {
    if (!message) message="Python request failed";
    char *output=malloc(strlen(message)*6+64), *cursor=output;
    if (!output) return NULL;
    cursor+=sprintf(cursor,"{\"errorCode\":\"embedded_request\",\"error\":\"");
    for (const unsigned char *c=(const unsigned char *)message; *c; c++) {
        if (*c=='"' || *c=='\\') { *cursor++='\\'; *cursor++=(char)*c; }
        else if (*c<0x20) cursor+=sprintf(cursor,"\\u%04x",*c);
        else *cursor++=(char)*c;
    }
    strcpy(cursor,"\"}"); return output;
}
char *ReadccPythonYingxiaRequest(const char *scripts,const char *app,const char *request) {
    char *library=fmt("%s/Frameworks/Python.framework/Python",app), *home=fmt("%s/BundledPython",app), *error=NULL;
    char executable[PATH_MAX];
#ifdef __APPLE__
    uint32_t size=sizeof executable;
    if (_NSGetExecutablePath(executable,&size)!=0) { free(library);free(home);return envelope("executable path too long"); }
#else
    ssize_t size=readlink("/proc/self/exe",executable,sizeof executable-1);
    if (size<0) strcpy(executable,"readcc"); else executable[size]=0;
#endif
    if (!library || !home) { free(library);free(home);return envelope("out of memory"); }
    int rc=ReadccPythonStart(library,home,executable,&error);
    free(library);free(home);
    if (rc) { char *out=envelope(error);free(error);return out; }
    int gil=py.f_PyGILState_Ensure();
    context *ctx=context_get();
    char *old_key=ctx&&ctx->key?strdup(ctx->key):NULL;
    uint64_t old_owner=ctx?ctx->owner:0;
    context_set_key(""); if (ctx) ctx->owner=0;
    char *folder=fmt("%s/PythonHost",scripts), *site=fmt("%s/BundledPython/lib/python3.14/site-packages",app);
    pyobj *host=folder&&site?ns_call("yingxia_host",folder,site):NULL;
    free(folder);free(site);
    pyobj *fn=host?py.f_PyObject_GetAttrString(host,"handle"):NULL;
    pyobj *args=fn?py.f_PyTuple_New(1):NULL,*res=NULL;
    if (args) {
        pyobj *text=py.f_PyUnicode_FromString(request);
        if (text) { py.f_PyTuple_SetItem(args,0,text); res=py.f_PyObject_CallObject(fn,args); }
    }
    char *out=res?copy_str(res):NULL;
    if (!out) { char *trace=NULL; take_error(&error,&trace); out=envelope(error);free(error);free(trace); }
    decref(res);decref(args);decref(fn);decref(host);
    context_set_key(old_key?old_key:""); if (ctx) ctx->owner=old_owner; free(old_key);
    py.f_PyGILState_Release(gil);return out;
}
