#pragma once

#include <stdbool.h>

// A WPE WebKit view that draws to memory nobody looks at, so it needs no display or GPU.
//
// This is in C because GObject signals and casts are macros, which Swift can't call.
// Only the functions above WPEViewCallbacks may be called from any thread. The rest must be called on the WebKit thread.

/// Why WebKit can't start the sandbox it keeps pages in, or NULL when it can.
/// WebKit itself ends the whole process in that case. The caller frees the string.
char *_Nullable wpe_copy_sandbox_problem(void);

/// Makes WebKit run pages without its sandbox. Call it before `wpe_start`.
void wpe_disable_sandbox(void);

/// Starts the thread that all of WebKit runs on. Call it once.
void wpe_start(void);

/// Runs `work` on the WebKit thread. Work runs in the order it was added.
void wpe_perform(void (*_Nonnull work)(void *_Nonnull), void *_Nonnull context);

bool wpe_is_webkit_thread(void);

typedef struct WPEView WPEView;

typedef struct {
    void (*_Nonnull responded)(void *_Nonnull context, int status);
    void (*_Nonnull committed)(void *_Nonnull context);
    void (*_Nonnull failed)(void *_Nonnull context, const char *_Nonnull reason);
    void (*_Nonnull crashed)(void *_Nonnull context);
} WPEViewCallbacks;

/// Callbacks get `context` and stop when the view is destroyed.
WPEView *_Nonnull wpe_view_create(
    WPEViewCallbacks callbacks, void *_Nonnull context,
    const char *_Nullable application_name, const char *_Nonnull setup_script);

void wpe_view_load(WPEView *_Nonnull view, const char *_Nonnull url);

/// Calls `completion` exactly once. `result` is NULL when the script failed.
void wpe_view_evaluate(
    WPEView *_Nonnull view, const char *_Nonnull script,
    void (*_Nonnull completion)(void *_Nonnull context, const char *_Nullable result),
    void *_Nonnull context);

const char *_Nullable wpe_view_url(WPEView *_Nonnull view);

/// Stops the page, whatever its scripts are doing, and frees the view.
void wpe_view_destroy(WPEView *_Nonnull view);
