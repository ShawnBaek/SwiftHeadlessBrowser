#include "WPEView.h"

#include <wpe/fdo.h>
#include <wpe/unstable/fdo-shm.h>
#include <wpe/webkit.h>

struct WPEView {
    WebKitWebView *web_view;
    WPEViewCallbacks callbacks;
    void *context;
};

// MARK: The WebKit thread

static GThread *webkit_thread;

char *wpe_copy_sandbox_problem(void) {
    // The namespaces that WebKit's own sandbox asks bubblewrap for.
    char *command[] = {
        "bwrap", "--ro-bind", "/", "/", "--proc", "/proc", "--dev", "/dev",
        "--unshare-pid", "--unshare-uts", "--unshare-net", "true", NULL};
    char *output = NULL;
    int status = 0;
    GError *error = NULL;
    char *problem = NULL;
    if (!g_spawn_sync(NULL, command, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_STDOUT_TO_DEV_NULL,
                      NULL, NULL, NULL, &output, &status, &error)) {
        problem = g_strdup(error->message);
    } else if (!g_spawn_check_wait_status(status, NULL)) {
        problem = g_strdup(g_strstrip(output));
    }
    g_clear_error(&error);
    g_free(output);
    return problem;
}

void wpe_disable_sandbox(void) {
    g_setenv("WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS", "1", TRUE);
}

static gpointer run_loop(gpointer data) {
    wpe_loader_init("libWPEBackend-fdo-1.0.so.1");
    if (!wpe_fdo_initialize_shm()) g_error("WPE could not start its shared memory backend.");
    g_main_loop_run(g_main_loop_new(NULL, FALSE));
    return NULL;
}

void wpe_start(void) {
    webkit_thread = g_thread_new("WebKit", run_loop, NULL);
}

bool wpe_is_webkit_thread(void) {
    return g_thread_self() == webkit_thread;
}

typedef struct {
    void (*work)(void *);
    void *context;
} Work;

static gboolean perform(gpointer data) {
    Work *work = data;
    work->work(work->context);
    return G_SOURCE_REMOVE;
}

void wpe_perform(void (*function)(void *), void *context) {
    Work *work = g_new(Work, 1);
    *work = (Work){function, context};
    g_idle_add_full(G_PRIORITY_DEFAULT, perform, work, g_free);
}

// MARK: Drawing

// Each frame is thrown away, but WebKit draws the next one only after it is released.
static void discard_frame(void *data, struct wpe_fdo_shm_exported_buffer *buffer) {
    struct wpe_view_backend_exportable_fdo *exportable = *(struct wpe_view_backend_exportable_fdo **)data;
    wpe_view_backend_exportable_fdo_dispatch_release_shm_exported_buffer(exportable, buffer);
    wpe_view_backend_exportable_fdo_dispatch_frame_complete(exportable);
}

static void destroy_backend(gpointer data) {
    struct wpe_view_backend_exportable_fdo **exportable = data;
    wpe_view_backend_exportable_fdo_destroy(*exportable);
    g_free(exportable);
}

static WebKitWebViewBackend *create_backend(void) {
    static const struct wpe_view_backend_exportable_fdo_client client = {.export_shm_buffer = discard_frame};
    struct wpe_view_backend_exportable_fdo **exportable = g_new0(struct wpe_view_backend_exportable_fdo *, 1);
    *exportable = wpe_view_backend_exportable_fdo_create(&client, exportable, 1280, 800);
    struct wpe_view_backend *backend = wpe_view_backend_exportable_fdo_get_view_backend(*exportable);
    wpe_view_backend_add_activity_state(
        backend, wpe_view_activity_state_visible | wpe_view_activity_state_in_window | wpe_view_activity_state_focused);
    return webkit_web_view_backend_new(backend, destroy_backend, exportable);
}

// MARK: Signals

static gboolean decide_policy(
    WebKitWebView *web_view, WebKitPolicyDecision *decision, WebKitPolicyDecisionType type, WPEView *view) {
    if (type != WEBKIT_POLICY_DECISION_TYPE_RESPONSE) return FALSE;
    WebKitResponsePolicyDecision *response_decision = WEBKIT_RESPONSE_POLICY_DECISION(decision);
    if (!webkit_response_policy_decision_is_main_frame_main_resource(response_decision)) return FALSE;

    WebKitURIResponse *response = webkit_response_policy_decision_get_response(response_decision);
    if (webkit_response_policy_decision_is_mime_type_supported(response_decision)) {
        view->callbacks.responded(view->context, webkit_uri_response_get_status_code(response));
        return FALSE;
    }
    const char *type_name = webkit_uri_response_get_mime_type(response);
    char *reason = g_strdup_printf("The server sent %s, which is not a page.", type_name ? type_name : "an unknown type");
    view->callbacks.failed(view->context, reason);
    g_free(reason);
    webkit_policy_decision_ignore(decision);
    return TRUE;
}

static void load_changed(WebKitWebView *web_view, WebKitLoadEvent event, WPEView *view) {
    if (event == WEBKIT_LOAD_COMMITTED) view->callbacks.committed(view->context);
}

static gboolean load_failed(
    WebKitWebView *web_view, WebKitLoadEvent event, const char *url, GError *error, WPEView *view) {
    // Cancelled means that the page went somewhere else before it finished.
    if (!g_error_matches(error, WEBKIT_NETWORK_ERROR, WEBKIT_NETWORK_ERROR_CANCELLED)) {
        view->callbacks.failed(view->context, error->message);
    }
    return TRUE;
}

static void process_terminated(WebKitWebView *web_view, WebKitWebProcessTerminationReason reason, WPEView *view) {
    view->callbacks.crashed(view->context);
}

// MARK: The view

WPEView *wpe_view_create(
    WPEViewCallbacks callbacks, void *context, const char *application_name, const char *setup_script) {
    WebKitSettings *settings = webkit_settings_new();
    if (application_name) {
        char *user_agent = g_strdup_printf("%s %s", webkit_settings_get_user_agent(settings), application_name);
        webkit_settings_set_user_agent(settings, user_agent);
        g_free(user_agent);
    }

    WebKitUserContentManager *content = webkit_user_content_manager_new();
    WebKitUserScript *script = webkit_user_script_new(
        setup_script, WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES, WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START, NULL, NULL);
    webkit_user_content_manager_add_script(content, script);
    webkit_user_script_unref(script);

    WebKitNetworkSession *session = webkit_network_session_new_ephemeral();

    WPEView *view = g_new0(WPEView, 1);
    view->callbacks = callbacks;
    view->context = context;
    // Unlike GTK's, this object isn't floating, so taking another reference would leak it.
    view->web_view = WEBKIT_WEB_VIEW(g_object_new(
        WEBKIT_TYPE_WEB_VIEW, "backend", create_backend(), "settings", settings,
        "user-content-manager", content, "network-session", session, NULL));
    g_object_unref(settings);
    g_object_unref(content);
    g_object_unref(session);

    g_signal_connect(view->web_view, "decide-policy", G_CALLBACK(decide_policy), view);
    g_signal_connect(view->web_view, "load-changed", G_CALLBACK(load_changed), view);
    g_signal_connect(view->web_view, "load-failed", G_CALLBACK(load_failed), view);
    g_signal_connect(view->web_view, "web-process-terminated", G_CALLBACK(process_terminated), view);
    return view;
}

void wpe_view_load(WPEView *view, const char *url) {
    webkit_web_view_load_uri(view->web_view, url);
}

typedef struct {
    void (*completion)(void *, const char *);
    void *context;
} Evaluation;

static void evaluated(GObject *web_view, GAsyncResult *result, gpointer data) {
    Evaluation *evaluation = data;
    JSCValue *value = webkit_web_view_evaluate_javascript_finish(WEBKIT_WEB_VIEW(web_view), result, NULL);
    char *string = value && jsc_value_is_string(value) ? jsc_value_to_string(value) : NULL;
    evaluation->completion(evaluation->context, string);
    g_free(string);
    g_clear_object(&value);
    g_free(evaluation);
}

void wpe_view_evaluate(
    WPEView *view, const char *script, void (*completion)(void *, const char *), void *context) {
    Evaluation *evaluation = g_new(Evaluation, 1);
    *evaluation = (Evaluation){completion, context};
    webkit_web_view_evaluate_javascript(view->web_view, script, -1, NULL, NULL, NULL, evaluated, evaluation);
}

const char *wpe_view_url(WPEView *view) {
    return webkit_web_view_get_uri(view->web_view);
}

void wpe_view_destroy(WPEView *view) {
    g_signal_handlers_disconnect_by_data(view->web_view, view);
    webkit_web_view_terminate_web_process(view->web_view);
    g_object_unref(view->web_view);
    g_free(view);
}
