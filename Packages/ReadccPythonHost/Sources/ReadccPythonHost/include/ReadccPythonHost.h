#ifndef READCC_PYTHON_HOST_H
#define READCC_PYTHON_HOST_H
#include "idj_python.h"
#ifdef __cplusplus
extern "C" {
#endif
// Process-lifetime runtime. Exactly one initializer and pre-init builtin registration.
int ReadccPythonStart(const char *library, const char *home, const char *executable, char **error);
// Yingxia's exact JSON handle(text) protocol. Caller free()s result.
char *ReadccPythonYingxiaRequest(const char *scripts, const char *app, const char *request);
#ifdef __cplusplus
}
#endif
#endif
