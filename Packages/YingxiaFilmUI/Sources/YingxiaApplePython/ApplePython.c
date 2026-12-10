// Yingxia client adapter: no dlopen, global host/base, dispatch_once or Initialize.
#include "YingxiaApplePython.h"
#include <ReadccPythonHost.h>
char *YingxiaFilmPythonRequest(const char *resources, const char *app_resources, const char *request) {
    return ReadccPythonYingxiaRequest(resources, app_resources, request);
}
