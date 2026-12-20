// SPDX-License-Identifier: GPL-3.0-or-later
// PVRebind — redirects calls that loaded images make to a C function through
// their symbol pointer tables. Written for Zalỏ Business by iOSVN.
#pragma once
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const char *name;     // C symbol name without the leading underscore, e.g. "SecItemAdd"
    void *replacement;    // function to call instead
    void **original;      // receives the real function (resolved with dlsym), may be NULL
} PVRebinding;

/// Points every already-loaded and future image's references to `name` at
/// `replacement`. Returns 0 on success, -1 if memory could not be allocated.
int PVRebindSymbols(const PVRebinding *bindings, size_t count);

#ifdef __cplusplus
}
#endif
