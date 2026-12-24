// SPDX-License-Identifier: Apache-2.0
// Platform ABI forwarding only. Discovery, device selection and inference live in MiniLang.
#include <stddef.h>
#include <stdint.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#define EXPORT __declspec(dllexport)
typedef HMODULE Library;
#define symbol(library, name) GetProcAddress(library, name)
static const wchar_t *const names[] = {L"nvcuda.dll", L"OpenCL.dll", L"vulkan-1.dll"};
#else
#include <dlfcn.h>
#include <pthread.h>
#define EXPORT __attribute__((visibility("default")))
typedef void *Library;
#define symbol(library, name) dlsym(library, name)
static const char *const names[] = {"libcuda.so.1", "libOpenCL.so.1", "libvulkan.so.1"};
#endif

#define DRIVER_VALUE(backend, type, name, parameters, arguments, unavailable) \
    static type (*p_##name) parameters; \
    EXPORT type name parameters { \
        return p_##name != NULL ? p_##name arguments : unavailable; \
    }
#define DRIVER_VOID(backend, type, name, parameters, arguments) \
    static type (*p_##name) parameters; \
    EXPORT type name parameters { \
        if (p_##name != NULL) { p_##name arguments; } \
    }
#include "driver_exports.inc"
#undef DRIVER_VALUE
#undef DRIVER_VOID

enum Backend { cuda, opencl, vulkan, backend_count };
enum Availability { missing_library, ready, missing_symbol };
static int availability[backend_count];

static void initialize(enum Backend selected)
{
#ifdef _WIN32
    Library library = LoadLibraryExW(names[selected], NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
#else
    Library library = dlopen(names[selected], RTLD_NOW | RTLD_LOCAL);
#endif
    if (library == NULL) {
        return;
    }

    int status = ready;
    // Keep successfully loaded modules mapped for the lifetime of the process.
    // Initialization runs once and finishes before any driver call on this backend.
#define DRIVER_VOID(backend, type, name, parameters, arguments) \
    if (selected == backend) { \
        p_##name = (type (*) parameters) symbol(library, #name); \
        if (p_##name == NULL) { status = missing_symbol; } \
    }
#define DRIVER_VALUE(backend, type, name, parameters, arguments, unavailable) \
    DRIVER_VOID(backend, type, name, parameters, arguments)
#include "driver_exports.inc"
#undef DRIVER_VALUE
#undef DRIVER_VOID
    availability[selected] = status;
}

#ifdef _WIN32
static INIT_ONCE driver_once[backend_count];

static BOOL CALLBACK initialize_once(PINIT_ONCE once, PVOID parameter, PVOID *context)
{
    (void)once;
    (void)context;
    initialize(*(const enum Backend *)parameter);
    return TRUE;
}
#else
static pthread_once_t driver_once[] = {PTHREAD_ONCE_INIT, PTHREAD_ONCE_INIT, PTHREAD_ONCE_INIT};
static void init_cuda(void) { initialize(cuda); }
static void init_opencl(void) { initialize(opencl); }
static void init_vulkan(void) { initialize(vulkan); }
static void (*const initializers[])(void) = {init_cuda, init_opencl, init_vulkan};
#endif

EXPORT int32_t MiniLLMDriverStatus(int32_t backend)
{
    if (backend < 0 || backend >= backend_count) {
        return missing_library;
    }
#ifdef _WIN32
    enum Backend selected = (enum Backend)backend;
    InitOnceExecuteOnce(&driver_once[backend], initialize_once, &selected, NULL);
#else
    pthread_once(&driver_once[backend], initializers[backend]);
#endif
    return availability[backend];
}
