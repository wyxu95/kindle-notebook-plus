/*
 * Native continuous-scrolling standalone notebook module for Kindle Scribe 3
 * Firmware 5.20.1.0.2 (KPPMainAppV2, ARM32 Thumb-2).
 *
 * Hooks 10 pure vtable slots (zero .text code patching):
 *   0x03141ec0  krpp::feature::notetaking::EditorManager::setupStandaloneNotebookRendering
 *   0x03143ad4  kux::EditorCoordinator::registerEditorView
 *   0x03143ae0  kux::EditorCoordinator::setActiveEditorView
 *   0x03143ae4  kux::EditorCoordinator::deregisterEditorView
 *   0x0313b5c8  krpp::feature::contentRendering::events::KUIEventHandler::onPanEvent
 *   0x0314abf4  kedit::EditorView::onStrokeReceived (DryInkListener vtable +0x08)
 *   0x0314eb24  kui::Layer::onStateChanged (guards split frames from async KUX resets)
 *   0x03141e38  krpp::feature::notetaking::EditorManager complete destructor
 *   0x03141e3c  krpp::feature::notetaking::EditorManager deleting destructor
 *   0x03141e48  krpp::feature::notetaking::EditorManager slot 4 (runs at notebook close)
 */

#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef unsigned int u32;
typedef unsigned short u16;
typedef unsigned char u8;

struct fstr {
    const char *data;
    u32 len;
    char sso[16];
};

struct sp {
    void *ptr;
    void *ctrl;
};

struct rect {
    u32 vtbl;
    float x, y, w, h;
};

struct opt_u32 {
    u32 val;
    u8 has_val;
    u8 pad[3];
};

struct stroke_point {
    int16_t x;
    int16_t y;
    int16_t pressure;
    int16_t x_tilt;
    int16_t y_tilt;
    int16_t tilt;
    int16_t thickness_adjust;
    int16_t density_adjust;
};

struct kindle_stroke {
    int32_t id;                       /* +0x00 */
    int32_t type;                     /* +0x04 */
    float untransformed_thickness;    /* +0x08 */
    float original_thickness_dp;      /* +0x0c */
    int32_t color;                    /* +0x10 */
    int16_t left;                     /* +0x14 */
    int16_t top;                      /* +0x16 */
    int16_t right;                    /* +0x18 */
    int16_t bottom;                   /* +0x1a */
    int32_t num_points;               /* +0x1c */
    struct stroke_point *points;      /* +0x20 */
    u8 is_normalized;                 /* +0x24 */
    u8 pad_25;                        /* +0x25 */
    u16 stroke_context_key;           /* +0x26 */
    void *stroke_metrics;             /* +0x28 */
    u16 brush_parameters_key;         /* +0x2c */
    u16 pad_2e;                       /* +0x2e */
    u32 random_seed;                  /* +0x30 */
    u32 pad_34;                       /* +0x34 */
    double transform[9];              /* +0x38..+0x7f */
    u32 has_transform;                /* +0x80 */
    u32 pad_84;                       /* +0x84 */
    int32_t origin_stroke_id;         /* +0x88 */
    int32_t wet_ink_purpose;          /* +0x8c */
};

struct stroke_context {
    float dpi;                        /* +0x00 */
    int32_t canvas_w;                 /* +0x04 */
    int32_t canvas_h;                 /* +0x08 */
    u16 context_key;                  /* +0x0c */
};

_Static_assert(sizeof(struct stroke_point) == 16, "StrokePoint ABI mismatch");
_Static_assert(sizeof(struct kindle_stroke) == 144, "Kindle::Stroke ABI mismatch");

/* Original firmware function pointers (Thumb = odd, ARM PLT = even). */
typedef void (*kndk_log_fn)(int level, const char *tag, const char *fmt, ...);
typedef int (*setup_standalone_fn)(void *self, void *nb_sp, void *vc_sp, void **ls_uptr, const void *loc_fn);
typedef void (*reg_ev_fn)(void *self, struct sp *ev, const struct fstr *note_id, const void *p1, const void *p2);
typedef void (*dereg_ev_fn)(void *self, struct sp *ev);
typedef void (*set_act_fn)(void *self, struct sp *ev, const struct rect *canvas, const struct rect *note);
typedef u32 (*on_pan_fn)(void *self, void *pan_event);
typedef void (*on_stroke_fn)(void *dry_ink_listener, struct sp *stroke_sp, u32 stylus_mode, int is_last);
typedef void (*layer_changed_fn)(void *layer, void *old_state, void *new_state);
typedef void *(*get_layer_fn)(void *view);
typedef void (*get_frame_fn)(struct rect *out, void *view);
typedef void (*set_frame_fn)(void *view, const struct rect *r);
typedef void (*invalidate_fn)(void *view);
typedef void (*add_child_fn)(void *parent, const struct sp *child);
typedef void (*load_svg_fn)(struct sp *out, const struct fstr *path, int dark, int state, float w, float h);
typedef void (*sp_copy_ctrl_fn)(void **dst_ctrl, void *const *src_ctrl);
typedef void (*sp_release_fn)(void **ctrl);
typedef void (*make_sp_rect_fn)(struct sp *out, const struct rect *r);
typedef void (*nc_activate_fn)(void *nc, struct sp *ev_sp, struct sp *zone_sp);
typedef void (*nc_deactivate_fn)(void *nc, struct sp *ev_sp);
typedef void (*nc_set_stylus_fn)(void *nc, int enabled);
typedef int (*em_add_page_fn)(void *em, u32 idx);
typedef void (*em_page_count_fn)(struct opt_u32 *out, void *em);
typedef int (*em_cur_page_fn)(void *em);
typedef struct sp *(*weak_lock_fn)(struct sp *out, void *weak_ptr);
typedef u32 (*coord_get_pos_fn)(void *coord, u32 section_idx);
typedef int (*vc_exec_cmd_fn)(void *vc, void *cmd);
typedef void (*stroke_ctor_fn)(struct kindle_stroke *s);
typedef void (*stroke_dtor_fn)(struct kindle_stroke *s);
typedef void (*stroke_set_pts_fn)(struct kindle_stroke *s, const struct stroke_point *pts, int n);
typedef void (*stroke_get_ctx_fn)(struct sp *out, const struct kindle_stroke *s);

static const kndk_log_fn klog = (kndk_log_fn)0x0107e690;
static const setup_standalone_fn orig_setup_standalone = (setup_standalone_fn)0x016b0601;
static const reg_ev_fn orig_reg_ev = (reg_ev_fn)0x016de9d5;
static const dereg_ev_fn orig_dereg_ev = (dereg_ev_fn)0x016dbbe9;
static const set_act_fn orig_set_act = (set_act_fn)0x016df1bd;
static const on_pan_fn orig_on_pan = (on_pan_fn)0x0161b7d9;
typedef void *(*em_this_fn)(void *self);
static const em_this_fn orig_em_destroy = (em_this_fn)0x016ac651;
static const em_this_fn orig_em_delete = (em_this_fn)0x016ac729;
static const em_this_fn orig_em_close = (em_this_fn)0x016aec05;
static const on_stroke_fn orig_on_stroke = (on_stroke_fn)0x0182f391;
static const layer_changed_fn orig_layer_changed = (layer_changed_fn)0x018a95b1;
static const get_layer_fn view_get_layer = (get_layer_fn)0x018901e1;

static const get_frame_fn view_get_frame = (get_frame_fn)0x018902c3;
static const set_frame_fn view_set_frame = (set_frame_fn)0x01890e69;
static const invalidate_fn view_invalidate = (invalidate_fn)0x018901e9;
static const add_child_fn view_add_child = (add_child_fn)0x01893879;
static const load_svg_fn load_svg_view = (load_svg_fn)0x018823ad;
static const sp_copy_ctrl_fn sp_copy_ctrl = (sp_copy_ctrl_fn)0x0124c071;
static const sp_release_fn sp_release = (sp_release_fn)0x01246dc1;
static const make_sp_rect_fn make_sp_rect = (make_sp_rect_fn)0x0177ddcd;
static const em_add_page_fn em_add_page = (em_add_page_fn)0x016ae591;
static const em_page_count_fn em_page_count = (em_page_count_fn)0x016ac409;
static const em_cur_page_fn em_cur_page = (em_cur_page_fn)0x016ab2f5;
static const weak_lock_fn weak_lock_vc = (weak_lock_fn)0x016aebe1;
static const coord_get_pos_fn coord_get_pos_for_section = (coord_get_pos_fn)0x016dc565;
static const vc_exec_cmd_fn vc_exec_cmd = (vc_exec_cmd_fn)0x01b7bcdd;
static const stroke_ctor_fn stroke_ctor = (stroke_ctor_fn)0x01c6ced9;
static const stroke_dtor_fn stroke_dtor = (stroke_dtor_fn)0x01c6d8e9;
static const stroke_set_pts_fn stroke_set_pts = (stroke_set_pts_fn)0x01c6cfe7;
static const stroke_get_ctx_fn stroke_get_ctx = (stroke_get_ctx_fn)0x01c6dfd5;

#define RECT_VTBL           0x030e0bacu
#define EDITOR_VIEW_VTBL    0x0314aac8u
#define RVC_VIEW_VTBL       0x03166818u
#define GOTO_POS_CMD_VTBL   0x031334dcu
#define GOTO_SEC_CMD_VTBL   0x0313a5f0u
#define MAX_REG             24

struct goto_pos_cmd {
    u32 vtbl;
    u32 cmd_id;
    u32 pos_id;
    u16 offset;
    u8 flag;
    u8 pad;
};

struct goto_section_cmd {
    u32 vtbl;
    u32 cmd_id;
    u32 section_idx;
    u8 flag;
    u8 pad[3];
};

struct reg_entry {
    void *ev;
    void *ev_ctrl;
    char note_id[64];
};

static struct reg_entry g_reg[MAX_REG];
static void *g_editor_mgr = 0;
static void *g_coord = 0;
static void *g_active_ev = 0;
static void *g_active_ctrl = 0;
static void *g_bot_ev = 0;
static void *g_bot_ctrl = 0;
static void *g_top_root = 0;
static void *g_bot_root = 0;
static void *g_top_layer = 0;
static void *g_bot_layer = 0;
static void *g_container = 0;
static struct sp g_divider_sp = {0, 0};
static void *g_divider_parent = 0;
static float g_top_orig_x = 0.0f;
static float g_bot_orig_x = 1986.0f;
static float g_canvas_w = 1986.0f;
static float g_canvas_h = 2648.0f;
static int g_quarter = 0;           /* 0..3 */
static int g_pending_quarter = -1;  /* -1 = none, 1 = after addPage, 3 = after prevPage */
static int g_adding_page = 0;
static int g_in_goto_page = 0;
static int g_pending_page = -1;
static int g_in_our_layout = 0;
static _Thread_local int g_in_stroke_dispatch = 0;
static int g_internal_act = 0;
/* Set from the thread that closes or destroys the EditorManager; the UI
 * thread hooks drop the notebook state before they touch it again. */
static void *volatile g_closed_em = 0;
static int32_t g_synth_stroke_id = 0x40000000;

volatile u32 cn_swipes = 0;
volatile u32 cn_strokes_split = 0;
volatile u32 cn_pages_added = 0;
volatile int cn_enabled = 1;

/* The UI and dry-ink callbacks run on different threads. Keep both
 * destinations alive for the entire stroke, including all seam crossings. */
struct ink_route {
    struct sp top, bottom;
    int quarter, height;
};
static pthread_mutex_t route_lock = PTHREAD_MUTEX_INITIALIZER;
static struct ink_route route;
static void *notebook_listeners[MAX_REG];

static void release_route(struct ink_route *r)
{
    if (r->top.ctrl) sp_release(&r->top.ctrl);
    if (r->bottom.ctrl) sp_release(&r->bottom.ctrl);
}

static struct ink_route retain_route(struct ink_route r)
{
    void *top = r.top.ctrl, *bottom = r.bottom.ctrl;
    r.top.ctrl = r.bottom.ctrl = 0;
    if (top) sp_copy_ctrl(&r.top.ctrl, &top);
    if (bottom) sp_copy_ctrl(&r.bottom.ctrl, &bottom);
    return r;
}

static void publish_route(void)
{
    struct ink_route next = {
        {g_active_ev, g_active_ctrl}, {g_bot_ev, g_bot_ctrl},
        g_quarter, (int)g_canvas_h
    };
    next = retain_route(next);
    pthread_mutex_lock(&route_lock);
    struct ink_route old = route;
    route = next;
    for (int i = 0; i < MAX_REG; i++)
        notebook_listeners[i] = g_reg[i].ev ? (char *)g_reg[i].ev + 0x140 : 0;
    pthread_mutex_unlock(&route_lock);
    release_route(&old);
}

/* Custom libstdc++ _Sp_counted_base for heap-allocated Kindle::Stroke clones. */
struct stroke_sp_block {
    void **vptr;
    int32_t use_count;
    int32_t weak_count;
    struct kindle_stroke stroke;
};

static void stroke_sp_dtor1(struct stroke_sp_block *b) { (void)b; }
static void stroke_sp_dtor2(struct stroke_sp_block *b) { free(b); }
static void stroke_sp_dispose(struct stroke_sp_block *b) { stroke_dtor(&b->stroke); }
static void stroke_sp_destroy(struct stroke_sp_block *b) { free(b); }
static void *stroke_sp_get_deleter(struct stroke_sp_block *b, const void *ti) { (void)b; (void)ti; return 0; }

static void *g_stroke_sp_vtbl[5] = {
    (void *)stroke_sp_dtor1,
    (void *)stroke_sp_dtor2,
    (void *)stroke_sp_dispose,
    (void *)stroke_sp_destroy,
    (void *)stroke_sp_get_deleter,
};

static int16_t clamp16(int32_t v)
{
    if (v < -32768) return -32768;
    if (v > 32767) return 32767;
    return (int16_t)v;
}

static struct sp make_stroke_clone(const struct kindle_stroke *src,
                                   const struct stroke_point *abs_pts,
                                   int npts,
                                   int32_t stroke_id)
{
    struct sp out = {0, 0};
    struct stroke_sp_block *blk = (struct stroke_sp_block *)calloc(1, sizeof(*blk));
    if (!blk) return out;
    blk->vptr = g_stroke_sp_vtbl;
    blk->use_count = 1;
    blk->weak_count = 1;

    struct kindle_stroke *dst = &blk->stroke;
    stroke_ctor(dst);
    dst->id = stroke_id;
    dst->type = src->type;
    dst->untransformed_thickness = src->untransformed_thickness;
    dst->original_thickness_dp = src->original_thickness_dp;
    dst->color = src->color;
    dst->is_normalized = src->is_normalized;
    dst->stroke_context_key = src->stroke_context_key;
    dst->brush_parameters_key = src->brush_parameters_key;
    dst->random_seed = src->random_seed;
    memcpy(dst->transform, src->transform, sizeof(dst->transform));
    dst->has_transform = src->has_transform;
    dst->origin_stroke_id = src->origin_stroke_id;
    dst->wet_ink_purpose = src->wet_ink_purpose;

    int32_t min_x = 32767, min_y = 32767, max_x = -32768, max_y = -32768;
    for (int i = 0; i < npts; i++) {
        if (abs_pts[i].x < min_x) min_x = abs_pts[i].x;
        if (abs_pts[i].y < min_y) min_y = abs_pts[i].y;
        if (abs_pts[i].x > max_x) max_x = abs_pts[i].x;
        if (abs_pts[i].y > max_y) max_y = abs_pts[i].y;
    }
    int32_t pad = (int32_t)ceilf(dst->untransformed_thickness * 0.75f);
    if (pad < 2) pad = 2;
    int16_t new_left = clamp16(min_x - pad);
    int16_t new_top = clamp16(min_y - pad);
    int16_t new_right = clamp16(max_x + pad);
    int16_t new_bottom = clamp16(max_y + pad);
    dst->left = new_left;
    dst->top = new_top;
    dst->right = new_right;
    dst->bottom = new_bottom;

    if (src->is_normalized) {
        struct stroke_point *norm = (struct stroke_point *)malloc((size_t)npts * sizeof(*norm));
        if (!norm) {
            stroke_dtor(dst);
            free(blk);
            return out;
        }
        for (int i = 0; i < npts; i++) {
            norm[i] = abs_pts[i];
            norm[i].x = clamp16((int32_t)abs_pts[i].x - (int32_t)new_left);
            norm[i].y = clamp16((int32_t)abs_pts[i].y - (int32_t)new_top);
        }
        stroke_set_pts(dst, norm, npts);
        free(norm);
    } else {
        stroke_set_pts(dst, abs_pts, npts);
    }

    out.ptr = dst;
    out.ctrl = blk;
    return out;
}

static void *find_page_root(void *view, void **out_container)
{
    void *v = view;
    for (int d = 0; d < 10 && v; d++) {
        void *par = *(void **)((char *)v + 0x60);
        if (!par) break;
        void *gpar = *(void **)((char *)par + 0x60);
        if (gpar && *(u32 *)gpar == RVC_VIEW_VTBL) {
            if (out_container) *out_container = par;
            return v;
        }
        v = par;
    }
    return 0;
}

static void *find_editor_view_in_subtree(void *v, void **out_ctrl, int depth)
{
    if (!v || depth > 8) return 0;
    struct sp *c0 = *(struct sp **)((char *)v + 0x68);
    struct sp *c1 = *(struct sp **)((char *)v + 0x6c);
    if (!c0 || !c1 || c1 < c0) return 0;
    for (struct sp *it = c0; it < c1; it++) {
        if (!it->ptr) continue;
        if (*(u32 *)it->ptr == EDITOR_VIEW_VTBL) {
            if (out_ctrl) *out_ctrl = it->ctrl;
            return it->ptr;
        }
        void *found = find_editor_view_in_subtree(it->ptr, out_ctrl, depth + 1);
        if (found) return found;
    }
    return 0;
}

static void *lookup_reg_ctrl(void *ev)
{
    for (int i = 0; i < MAX_REG; i++) {
        if (g_reg[i].ev == ev) return g_reg[i].ev_ctrl;
    }
    return 0;
}

static int find_adjacent_page(void *container, void *top_root, float top_x, int want_next, void **out_root, float *out_x)
{
    if (!container || !top_root) return 0;
    struct sp *c0 = *(struct sp **)((char *)container + 0x68);
    struct sp *c1 = *(struct sp **)((char *)container + 0x6c);
    if (!c0 || !c1 || c1 <= c0) return 0;

    void *best = 0;
    float best_dist = 1e9f;
    float best_x = 0.0f;
    for (struct sp *it = c0; it < c1; it++) {
        void *ch = it->ptr;
        if (!ch || ch == top_root) continue;
        struct rect fr = {0};
        view_get_frame(&fr, ch);
        float dx = fr.x - top_x;
        if (want_next) {
            if (dx > 100.0f && dx < best_dist) {
                best = ch;
                best_dist = dx;
                best_x = fr.x;
            }
        } else {
            if (dx < -100.0f && -dx < best_dist) {
                best = ch;
                best_dist = -dx;
                best_x = fr.x;
            }
        }
    }
    if (best) {
        if (out_root) *out_root = best;
        if (out_x) *out_x = best_x;
        return 1;
    }
    return 0;
}

static void *get_note_controller(void)
{
    if (!g_coord) return 0;
    return *(void **)((char *)g_coord + 0x24);
}

static void clear_wet_ink_frontbuffer(void)
{
    void *nc = get_note_controller();
    if (!nc) return;
    void *dim = *(void **)((char *)nc + 0x80);
    if (!dim) return;
    ((void (*)(void *))0x018ecb01)(dim);
}

static void deactivate_bot_view(void)
{
    void *nc = get_note_controller();
    if (!nc || !g_bot_ev || !g_bot_ctrl) return;
    struct sp ev_sp = { g_bot_ev, 0 };
    sp_copy_ctrl(&ev_sp.ctrl, &g_bot_ctrl);
    nc_deactivate_fn deact = *(nc_deactivate_fn *)(*(char **)nc + 0x44);
    deact(nc, &ev_sp);
    sp_release(&ev_sp.ctrl);
}

static void activate_both_views(void)
{
    void *nc = get_note_controller();
    if (!nc || !g_active_ev || !g_active_ctrl || !g_bot_ev || !g_bot_ctrl) return;

    /* Activate ev_bot alongside ev_top (which is already active with full-screen
     * shouldUseZone=0) using a tiny offscreen zone so WetInkHandler keeps a
     * single uninterrupted full-screen wet ink surface across the seam. */
    struct sp bot_sp = { g_bot_ev, 0 };
    sp_copy_ctrl(&bot_sp.ctrl, &g_bot_ctrl);

    struct rect dummy_zone = { RECT_VTBL, -10.0f, -10.0f, 1.0f, 1.0f };
    struct sp zone_sp = {0, 0};
    make_sp_rect(&zone_sp, &dummy_zone);

    nc_activate_fn act = *(nc_activate_fn *)(*(char **)nc + 0x40);
    act(nc, &bot_sp, &zone_sp);

    nc_set_stylus_fn set_sty = *(nc_set_stylus_fn *)(*(char **)nc + 0x4c);
    set_sty(nc, 1);

    sp_release(&zone_sp.ctrl);
    sp_release(&bot_sp.ctrl);
    klog(4, "KS3Scroll", "Activated dual EditorViews top=%p bot=%p (quarter=%d)",
         g_active_ev, g_bot_ev, g_quarter);
}

static const char divider_svg_file[] = "/var/run/kindle-continuous-notes/divider.svg";
static const struct fstr divider_svg_path = {
    divider_svg_file,
    sizeof(divider_svg_file) - 1,
    {0}
};

static void hide_divider_line(void)
{
    if (!g_divider_sp.ptr) return;
    struct rect off = { RECT_VTBL, 0.0f, -100.0f, g_canvas_w, 4.0f };
    view_set_frame(g_divider_sp.ptr, &off);
    view_invalidate(g_divider_sp.ptr);
    if (g_divider_parent) view_invalidate(g_divider_parent);
}

static void show_divider_line(void *container, float seam)
{
    if (!container) return;
    void *rvc = *(void **)((char *)container + 0x60);
    if (!rvc || *(u32 *)rvc != RVC_VIEW_VTBL) return;

    if (!g_divider_sp.ptr || g_divider_parent != rvc) {
        if (g_divider_sp.ctrl) {
            sp_release(&g_divider_sp.ctrl);
        }
        g_divider_sp.ptr = 0;
        g_divider_sp.ctrl = 0;
        g_divider_parent = 0;
        load_svg_view(&g_divider_sp, &divider_svg_path, 0, 0, g_canvas_w, 4.0f);
        if (!g_divider_sp.ptr) {
            klog(3, "KS3Scroll", "Failed to load divider SVG view");
            return;
        }
        g_divider_parent = rvc;
    }

    struct rect r = { RECT_VTBL, 0.0f, seam - 2.0f, g_canvas_w, 4.0f };
    view_set_frame(g_divider_sp.ptr, &r);
    view_add_child(rvc, &g_divider_sp);
    view_invalidate(g_divider_sp.ptr);
    view_invalidate(rvc);
}

static void restore_single_page_layout(int reactivate_top)
{
    g_quarter = 0;
    clear_wet_ink_frontbuffer();
    hide_divider_line();
    g_in_our_layout = 1;
    if (g_top_root) {
        struct rect r0 = { RECT_VTBL, g_top_orig_x, 0.0f, g_canvas_w, g_canvas_h };
        view_set_frame(g_top_root, &r0);
        view_invalidate(g_top_root);
    }
    if (g_bot_root) {
        struct rect r1 = { RECT_VTBL, g_bot_orig_x, 0.0f, g_canvas_w, g_canvas_h };
        view_set_frame(g_bot_root, &r1);
        view_invalidate(g_bot_root);
    }
    g_in_our_layout = 0;
    if (g_container) {
        view_invalidate(g_container);
    }
    if (g_bot_ev) {
        deactivate_bot_view();
    }
    g_bot_root = 0;
    g_top_layer = 0;
    g_bot_layer = 0;
    g_bot_ev = 0;
    g_bot_ctrl = 0;

    publish_route();
    if (reactivate_top && g_coord && g_active_ev && g_active_ctrl) {
        struct sp top_sp = { g_active_ev, 0 };
        sp_copy_ctrl(&top_sp.ctrl, &g_active_ctrl);
        struct rect full = { RECT_VTBL, 0.0f, 0.0f, g_canvas_w, g_canvas_h };
        g_internal_act = 1;
        orig_set_act(g_coord, &top_sp, &full, &full);
        g_internal_act = 0;
        sp_release(&top_sp.ctrl);
    }
}

static int apply_quarter_layout(int new_quarter)
{
    if (new_quarter <= 0) {
        restore_single_page_layout(1);
        return 1;
    }
    if (!g_active_ev) return 0;

    void *container = 0;
    void *top_root = find_page_root(g_active_ev, &container);
    if (!top_root || !container) {
        klog(3, "KS3Scroll", "apply_quarter_layout: no page root for active_ev=%p", g_active_ev);
        return 0;
    }

    int already_split = (g_quarter > 0 && g_top_root == top_root && g_bot_root != 0);
    float top_x = g_top_orig_x;
    float bot_x = g_bot_orig_x;
    void *bot_root = already_split ? g_bot_root : 0;

    if (!already_split) {
        struct rect top_fr = {0};
        view_get_frame(&top_fr, top_root);
        top_x = top_fr.x;
        if (!find_adjacent_page(container, top_root, top_x, 1, &bot_root, &bot_x)) {
            klog(4, "KS3Scroll", "apply_quarter_layout: no next page in container=%p (top_x=%.0f)",
                 container, top_x);
            return 0;
        }
    }

    void *bot_ctrl = 0;
    void *bot_ev = find_editor_view_in_subtree(bot_root, &bot_ctrl, 0);
    if (!bot_ev) {
        klog(3, "KS3Scroll", "apply_quarter_layout: no EditorView under bot_root=%p", bot_root);
        return 0;
    }
    if (!bot_ctrl) bot_ctrl = lookup_reg_ctrl(bot_ev);

    if (!bot_ctrl || bot_ev == g_active_ev || !g_active_ctrl) return 0;

    int was_split = (g_quarter > 0 && g_bot_ev == bot_ev);
    g_top_root = top_root;
    g_bot_root = bot_root;
    g_top_layer = view_get_layer(top_root);
    g_bot_layer = view_get_layer(bot_root);
    g_container = container;
    g_top_orig_x = top_x;
    g_bot_orig_x = bot_x;
    g_bot_ev = bot_ev;
    g_bot_ctrl = bot_ctrl;
    g_quarter = new_quarter;
    publish_route();

    float offset = floorf(g_canvas_h * (float)new_quarter / 4.0f + 0.5f);
    float seam = g_canvas_h - offset;
    clear_wet_ink_frontbuffer();
    struct rect r0 = { RECT_VTBL, top_x, -offset, g_canvas_w, g_canvas_h };
    struct rect r1 = { RECT_VTBL, top_x, seam, g_canvas_w, g_canvas_h };
    g_in_our_layout = 1;
    view_set_frame(top_root, &r0);
    view_set_frame(bot_root, &r1);
    g_in_our_layout = 0;
    show_divider_line(container, seam);
    view_invalidate(top_root);
    view_invalidate(bot_root);
    view_invalidate(container);

    if (!was_split) {
        activate_both_views();
    }

    klog(4, "KS3Scroll", "Applied quarter=%d: top=%p(x=%.0f,y=%.0f) bot=%p(orig_x=%.0f,y=%.0f) ev_top=%p ev_bot=%p",
         g_quarter, top_root, top_x, -offset, bot_root, bot_x, seam, g_active_ev, g_bot_ev);
    return 1;
}

static int goto_page(int page_idx)
{
    if (page_idx < 0 || !g_editor_mgr || !g_coord) {
        klog(3, "KS3Scroll", "goto_page(%d): missing em=%p or coord=%p",
             page_idx, g_editor_mgr, g_coord);
        return 0;
    }

    struct sp vc_sp = {0, 0};
    weak_lock_vc(&vc_sp, (char *)g_editor_mgr + 0xb4);
    if (!vc_sp.ptr) {
        klog(3, "KS3Scroll", "goto_page(%d): failed to lock ViewController", page_idx);
        return 0;
    }

    u32 pos_id = coord_get_pos_for_section(g_coord, (u32)page_idx);
    int ok = 0;
    g_in_goto_page = 1;
    if (pos_id != 0 || page_idx == 0) {
        struct goto_pos_cmd cmd = { GOTO_POS_CMD_VTBL, 0x202u, pos_id, 0, 1, 0 };
        ok = vc_exec_cmd(vc_sp.ptr, &cmd);
        klog(4, "KS3Scroll", "goto_page(%d): GotoPositionCommand(pos=%u) -> %d",
             page_idx, pos_id, ok);
    } else {
        struct goto_section_cmd cmd = { GOTO_SEC_CMD_VTBL, 0x20au, (u32)page_idx, 0, {0, 0, 0} };
        ok = vc_exec_cmd(vc_sp.ptr, &cmd);
        klog(4, "KS3Scroll", "goto_page(%d): GotoSectionIndexCommand -> %d",
             page_idx, ok);
    }
    g_in_goto_page = 0;

    if (vc_sp.ctrl) sp_release(&vc_sp.ctrl);
    return ok;
}

void cn_seed_state(void *em, void *coord, void *active_ev, void *active_ctrl)
{
    if (em) g_editor_mgr = em;
    if (coord) g_coord = coord;
    else if (em) g_coord = *(void **)((char *)em + 0x98);
    if (active_ev) {
        g_active_ev = active_ev;
        if (active_ctrl) {
            g_active_ctrl = active_ctrl;
        } else {
            void *root = find_page_root(active_ev, 0);
            if (root) find_editor_view_in_subtree(root, &g_active_ctrl, 0);
        }
    }
    publish_route();
    klog(4, "KS3Scroll", "Seeded state em=%p coord=%p active_ev=%p active_ctrl=%p",
         g_editor_mgr, g_coord, g_active_ev, g_active_ctrl);
}

static void apply_pending_layout(void)
{
    if (!cn_enabled || g_in_goto_page || g_pending_quarter <= 0 || !g_active_ev)
        return;
    if (g_pending_page >= 0 && (!g_editor_mgr || em_cur_page(g_editor_mgr) != g_pending_page))
        return;
    int q = g_pending_quarter;
    g_pending_quarter = -1;
    if (apply_quarter_layout(q)) {
        g_pending_page = -1;
        g_adding_page = 0;
    } else {
        g_pending_quarter = q;
    }
}

static void handle_vertical_step(int step_down)
{
    cn_swipes++;
    if (g_in_goto_page) return;
    if (g_adding_page) {
        apply_pending_layout();
        return;
    }
    g_pending_page = -1;
    g_pending_quarter = -1;
    if (step_down) {
        /* Finger swiped UP -> scroll viewport downward toward later pages. */
        if (g_quarter == 3) {
            int cur = g_editor_mgr ? em_cur_page(g_editor_mgr) : -1;
            klog(4, "KS3Scroll", "Swipe UP at quarter=3 (cur=%d) -> turning to page %d",
                 cur, cur + 1);
            restore_single_page_layout(0);
            g_pending_quarter = 0;
            if (cur >= 0) {
                goto_page(cur + 1);
            }
            return;
        }
        int target_q = g_quarter + 1;
        if (apply_quarter_layout(target_q)) {
            return;
        }
        /* No next page view currently mounted in container. */
        if (g_editor_mgr) {
            struct opt_u32 cnt = {0, 0, {0, 0, 0}};
            em_page_count(&cnt, g_editor_mgr);
            int cur = em_cur_page(g_editor_mgr);
            if (cnt.has_val && cur >= 0 && (u32)cur + 1 < cnt.val) {
                /* Next page exists but was not preloaded into container yet. */
                klog(4, "KS3Scroll", "Next page %d not preloaded (count=%u) -> goto_page(%d)",
                     cur + 1, cnt.val, cur + 1);
                g_pending_quarter = 0;
                goto_page(cur + 1);
                return;
            }
            klog(4, "KS3Scroll", "At last page (cur=%d count=%u valid=%u) -> calling addPage(%u)",
                 cur, cnt.val, (u32)cnt.has_val, cnt.val);
            if (cnt.has_val && cnt.val > 0 && (cur < 0 || (u32)cur >= cnt.val - 1)) {
                g_adding_page = 1;
                g_pending_quarter = 1;
                int ok = em_add_page(g_editor_mgr, cnt.val);
                klog(4, "KS3Scroll", "EditorManager::addPage(%u) returned %d", cnt.val, ok);
                if (ok) {
                    cn_pages_added++;
                } else {
                    g_adding_page = 0;
                    g_pending_quarter = -1;
                }
            }
        }
    } else {
        /* Finger swiped DOWN -> scroll viewport upward toward earlier pages. */
        if (g_quarter > 0) {
            apply_quarter_layout(g_quarter - 1);
            return;
        }
        int cur = g_editor_mgr ? em_cur_page(g_editor_mgr) : -1;
        if (cur <= 0) {
            klog(4, "KS3Scroll", "Swipe DOWN at top of first page (cur=%d) -> staying at top", cur);
            return;
        }
        klog(4, "KS3Scroll", "Swipe DOWN at quarter=0 (cur=%d) -> turning to page %d (pending quarter=3)",
             cur, cur - 1);
        /* The native turn can finish asynchronously. Only split the newly
         * active page, after its adjacent editor has been registered. */
        g_pending_page = cur - 1;
        g_pending_quarter = 3;
        if (!goto_page(cur - 1)) {
            g_pending_page = -1;
            g_pending_quarter = -1;
        } else {
            apply_pending_layout();
        }
    }
}

/* ==================== VTABLE HOOKS ==================== */

static void reset_notebook_state(void *em)
{
    if (g_divider_sp.ctrl) {
        sp_release(&g_divider_sp.ctrl);
    }
    g_divider_sp.ptr = 0;
    g_divider_sp.ctrl = 0;
    g_divider_parent = 0;
    g_editor_mgr = em;
    g_quarter = 0;
    g_pending_quarter = -1;
    g_adding_page = 0;
    g_in_goto_page = 0;
    g_top_root = 0;
    g_bot_root = 0;
    g_top_layer = 0;
    g_bot_layer = 0;
    g_bot_ev = 0;
    g_bot_ctrl = 0;
    g_active_ev = 0;
    g_active_ctrl = 0;
    g_pending_page = -1;
    memset(g_reg, 0, sizeof(g_reg));
    publish_route();
}

int cn_setup_standalone(void *self, void *nb_sp, void *vc_sp, void **ls_uptr, const void *loc_fn)
{
    g_closed_em = 0;
    reset_notebook_state(self);
    klog(4, "KS3Scroll", "setupStandaloneNotebookRendering em=%p", self);
    return orig_setup_standalone(self, nb_sp, vc_sp, ls_uptr, loc_fn);
}

/* The firmware closes a notebook without deregistering its EditorViews, then
 * frees the EditorManager. Vertical swipes in a book reach the same pan hook,
 * so the state of a closed notebook must not survive. */
static void mark_closed(void *self, const char *how)
{
    if (self && self == g_editor_mgr) g_closed_em = self;
    klog(4, "KS3Scroll", "EditorManager %s em=%p (notebook em=%p)", how, self, g_editor_mgr);
}

void *cn_em_closing(void *self)
{
    mark_closed(self, "closing");
    return orig_em_close(self);
}

void *cn_em_destroyed(void *self)
{
    mark_closed(self, "destroyed");
    return orig_em_destroy(self);
}

void *cn_em_deleted(void *self)
{
    mark_closed(self, "deleted");
    return orig_em_delete(self);
}

static void drop_closed_notebook(void)
{
    if (!g_closed_em || g_closed_em != g_editor_mgr) return;
    g_closed_em = 0;
    reset_notebook_state(0);
    g_coord = 0;
    klog(4, "KS3Scroll", "Dropped the state of the closed notebook");
}

void cn_reg_ev(void *self, struct sp *ev, const struct fstr *note_id, const void *p1, const void *p2)
{
    g_coord = self;
    orig_reg_ev(self, ev, note_id, p1, p2);
    if (ev && ev->ptr) {
        int slot = -1;
        for (int i = 0; i < MAX_REG; i++) {
            if (g_reg[i].ev == ev->ptr) { slot = i; break; }
            if (slot < 0 && !g_reg[i].ev) slot = i;
        }
        if (slot >= 0) {
            g_reg[slot].ev = ev->ptr;
            g_reg[slot].ev_ctrl = ev->ctrl;
            if (note_id && note_id->data) {
                u32 n = note_id->len < 63 ? note_id->len : 63;
                memcpy(g_reg[slot].note_id, note_id->data, n);
                g_reg[slot].note_id[n] = 0;
            }
        }
        publish_route();
        /* If we were waiting for an added or adjacent page to finish loading, apply now! */
        if (cn_enabled && !g_in_goto_page && g_pending_quarter > 0 && g_active_ev && ev->ptr != g_active_ev) {
            apply_pending_layout();
        } else if (cn_enabled && !g_in_goto_page && g_quarter > 0 && g_top_root && g_bot_root) {
            /* Guard against KUX async preload resetting our split frames. */
            float offset = floorf(g_canvas_h * (float)g_quarter / 4.0f + 0.5f);
            float seam = g_canvas_h - offset;
            struct rect r0 = { RECT_VTBL, g_top_orig_x, -offset, g_canvas_w, g_canvas_h };
            struct rect r1 = { RECT_VTBL, g_top_orig_x, seam, g_canvas_w, g_canvas_h };
            g_in_our_layout = 1;
            view_set_frame(g_top_root, &r0);
            view_set_frame(g_bot_root, &r1);
            g_in_our_layout = 0;
            show_divider_line(g_container, seam);
            view_invalidate(g_top_root);
            view_invalidate(g_bot_root);
            if (g_container) view_invalidate(g_container);
        }
    }
}

void cn_dereg_ev(void *self, struct sp *ev)
{
    if (ev && ev->ptr) {
        if (g_quarter && (ev->ptr == g_bot_ev || ev->ptr == g_active_ev))
            restore_single_page_layout(0);
        if (ev->ptr == g_active_ev) {
            g_active_ev = 0;
            g_active_ctrl = 0;
        }
        for (int i = 0; i < MAX_REG; i++) {
            if (g_reg[i].ev == ev->ptr) {
                memset(&g_reg[i], 0, sizeof(g_reg[i]));
                break;
            }
        }
        publish_route();
    }
    orig_dereg_ev(self, ev);
}

void cn_set_act(void *self, struct sp *ev, const struct rect *canvas, const struct rect *note)
{
    g_coord = self;
    if (g_internal_act) {
        orig_set_act(self, ev, canvas, note);
        return;
    }

    /* A native turn can bypass the horizontal pan callback. Detach the
     * extra ink listener before the coordinator activates the next page. */
    if (g_quarter > 0 && (!ev || ev->ptr != g_active_ev)) restore_single_page_layout(0);
    g_active_ev = ev ? ev->ptr : 0;
    g_active_ctrl = g_active_ev ? ev->ctrl : 0;
    if (canvas && canvas->w > 100.0f && canvas->h > 100.0f) {
        g_canvas_w = canvas->w;
        g_canvas_h = canvas->h;
    }
    publish_route();
    orig_set_act(self, ev, canvas, note);
    apply_pending_layout();
}

u32 cn_on_pan(void *self, void *pan_event)
{
    drop_closed_notebook();
    if (!cn_enabled || !g_coord || !g_active_ev) {
        return orig_on_pan(self, pan_event);
    }

    char *h = (char *)self;
    u8 was_v = *(u8 *)(h + 0x95);
    u8 was_h = *(u8 *)(h + 0x96);
    float start_y = *(float *)(h + 0x9c);

    void *before = g_active_ev;
    u32 ret = orig_on_pan(self, pan_event);
    if (before != g_active_ev) return ret;

    u8 now_v = *(u8 *)(h + 0x95);
    u8 now_h = *(u8 *)(h + 0x96);

    if (!was_h && now_h && g_quarter > 0) {
        /* Horizontal page turn happened while split -> restore cleanly. */
        restore_single_page_layout(0);
    }

    if (!was_v && now_v) {
        float dy = *(float *)(h + 0xa4);
        /* Keep Kindle's top-bar swipe-down (startY < 30% H) and bottom-bar
         * swipe-up (startY > 88% H) working natively. */
        if (dy < -80.0f && start_y <= g_canvas_h * 0.88f) {
            handle_vertical_step(1);
        } else if (dy > 80.0f && start_y >= g_canvas_h * 0.30f) {
            handle_vertical_step(0);
        }
    }
    return ret;
}

static struct stroke_point interp_point(struct stroke_point a, struct stroke_point b, double t, int16_t y_val)
{
    struct stroke_point p;
    p.x = clamp16((int32_t)llround((double)a.x + ((double)b.x - (double)a.x) * t));
    p.y = y_val;
    p.pressure = clamp16((int32_t)llround((double)a.pressure + ((double)b.pressure - (double)a.pressure) * t));
    p.x_tilt = clamp16((int32_t)llround((double)a.x_tilt + ((double)b.x_tilt - (double)a.x_tilt) * t));
    p.y_tilt = clamp16((int32_t)llround((double)a.y_tilt + ((double)b.y_tilt - (double)a.y_tilt) * t));
    p.tilt = clamp16((int32_t)llround((double)a.tilt + ((double)b.tilt - (double)a.tilt) * t));
    p.thickness_adjust = clamp16((int32_t)llround((double)a.thickness_adjust + ((double)b.thickness_adjust - (double)a.thickness_adjust) * t));
    p.density_adjust = clamp16((int32_t)llround((double)a.density_adjust + ((double)b.density_adjust - (double)a.density_adjust) * t));
    return p;
}

static void emit_run(void *target_ev,
                     const struct kindle_stroke *orig_s,
                     const struct stroke_point *abs_pts,
                     int npts,
                     u32 stylus_mode,
                     int is_last,
                     int *used_orig_id)
{
    if (!target_ev || npts <= 0) return;
    int32_t sid = (*used_orig_id == 0) ? orig_s->id : (++g_synth_stroke_id);
    *used_orig_id = 1;
    struct sp cloned = make_stroke_clone(orig_s, abs_pts, npts, sid);
    if (!cloned.ptr) return;
    g_in_stroke_dispatch = 1;
    orig_on_stroke((char *)target_ev + 0x140, &cloned, stylus_mode, is_last);
    g_in_stroke_dispatch = 0;
    sp_release(&cloned.ctrl);
}

static void dispatch_stroke(struct ink_route r, void *dry_ink_listener,
                            struct sp *stroke_sp, u32 stylus_mode, int is_last)
{
    /* After native navigation the incoming listener may still belong to
     * the previous editor. Use the same active target as the split path. */
    if (r.top.ctrl) dry_ink_listener = (char *)r.top.ptr + 0x140;
    if (!r.top.ctrl || !r.bottom.ctrl || r.quarter <= 0) {
        orig_on_stroke(dry_ink_listener, stroke_sp, stylus_mode, is_last);
        return;
    }

    struct kindle_stroke *s = (struct kindle_stroke *)stroke_sp->ptr;
    int n = s->num_points;
    struct stroke_point *pts = s->points;
    if (n <= 0 || !pts) {
        orig_on_stroke(dry_ink_listener, stroke_sp, stylus_mode, is_last);
        return;
    }

    /* Resolve stroke-space canvas height from StrokeContext. */
    int stroke_h = (int)r.height;
    struct sp ctx_sp = {0, 0};
    stroke_get_ctx(&ctx_sp, s);
    if (ctx_sp.ptr) {
        struct stroke_context *ctx = (struct stroke_context *)ctx_sp.ptr;
        if (ctx->canvas_h > 0) stroke_h = ctx->canvas_h;
    }
    if (ctx_sp.ctrl) sp_release(&ctx_sp.ctrl);

    int offset_s = (int)((int64_t)stroke_h * r.quarter / 4);
    int seam_s = stroke_h - offset_s;

    /* Denormalize incoming points to absolute screen-stroke coordinates. */
    int32_t base_x = s->is_normalized ? (int32_t)s->left : 0;
    int32_t base_y = s->is_normalized ? (int32_t)s->top : 0;

    struct stroke_point *abs_in = (struct stroke_point *)malloc((size_t)n * sizeof(*abs_in));
    struct stroke_point *buf = (struct stroke_point *)malloc((size_t)(n + 4) * sizeof(*buf));
    if (!abs_in || !buf) {
        free(abs_in);
        free(buf);
        orig_on_stroke(dry_ink_listener, stroke_sp, stylus_mode, is_last);
        return;
    }

    for (int i = 0; i < n; i++) {
        abs_in[i] = pts[i];
        abs_in[i].x = clamp16((int32_t)pts[i].x + base_x);
        abs_in[i].y = clamp16((int32_t)pts[i].y + base_y);
    }

    int used_orig_id = 0;
    int cur_page = ((int32_t)abs_in[0].y < seam_s) ? 0 : 1;
    int cnt = 0;
    int runs_emitted = 0;

    struct stroke_point p0 = abs_in[0];
    p0.y = clamp16(cur_page == 0 ? ((int32_t)p0.y + offset_s) : ((int32_t)p0.y - seam_s));
    buf[cnt++] = p0;

    for (int i = 1; i < n; i++) {
        struct stroke_point prev = abs_in[i - 1];
        struct stroke_point curr = abs_in[i];
        int next_page = ((int32_t)curr.y < seam_s) ? 0 : 1;
        if (next_page == cur_page) {
            struct stroke_point mp = curr;
            mp.y = clamp16(cur_page == 0 ? ((int32_t)curr.y + offset_s) : ((int32_t)curr.y - seam_s));
            buf[cnt++] = mp;
        } else {
            double dy = (double)curr.y - (double)prev.y;
            if (cur_page == 0 && next_page == 1) {
                double t_exit = (dy != 0.0) ? (((double)(seam_s - 1) - (double)prev.y) / dy) : 0.0;
                double t_enter = (dy != 0.0) ? (((double)seam_s - (double)prev.y) / dy) : 1.0;
                if (t_exit < 0.0) t_exit = 0.0;
                if (t_exit > 1.0) t_exit = 1.0;
                if (t_enter < 0.0) t_enter = 0.0;
                if (t_enter > 1.0) t_enter = 1.0;
                buf[cnt++] = interp_point(prev, curr, t_exit, clamp16(stroke_h - 1));
                emit_run(r.top.ptr, s, buf, cnt, stylus_mode, is_last, &used_orig_id);
                runs_emitted++;
                cnt = 0;
                buf[cnt++] = interp_point(prev, curr, t_enter, 0);
            } else {
                double t_exit = (dy != 0.0) ? (((double)seam_s - (double)prev.y) / dy) : 0.0;
                double t_enter = (dy != 0.0) ? (((double)(seam_s - 1) - (double)prev.y) / dy) : 1.0;
                if (t_exit < 0.0) t_exit = 0.0;
                if (t_exit > 1.0) t_exit = 1.0;
                if (t_enter < 0.0) t_enter = 0.0;
                if (t_enter > 1.0) t_enter = 1.0;
                buf[cnt++] = interp_point(prev, curr, t_exit, 0);
                emit_run(r.bottom.ptr, s, buf, cnt, stylus_mode, is_last, &used_orig_id);
                runs_emitted++;
                cnt = 0;
                buf[cnt++] = interp_point(prev, curr, t_enter, clamp16(stroke_h - 1));
            }
            cur_page = next_page;
            struct stroke_point mp = curr;
            mp.y = clamp16(cur_page == 0 ? ((int32_t)curr.y + offset_s) : ((int32_t)curr.y - seam_s));
            buf[cnt++] = mp;
        }
    }

    if (cnt > 0) {
        emit_run(cur_page == 0 ? r.top.ptr : r.bottom.ptr, s, buf, cnt, stylus_mode, is_last, &used_orig_id);
        runs_emitted++;
    }
    if (runs_emitted > 1) cn_strokes_split++;

    free(abs_in);
    free(buf);
}

void cn_on_stroke(void *listener, struct sp *stroke, u32 mode, int last)
{
    if (!cn_enabled || g_in_stroke_dispatch || !stroke || !stroke->ptr) {
        orig_on_stroke(listener, stroke, mode, last);
        return;
    }
    pthread_mutex_lock(&route_lock);
    int known = route.top.ptr && listener == (char *)route.top.ptr + 0x140;
    for (int i = 0; !known && i < MAX_REG; i++)
        known = listener == notebook_listeners[i];
    struct ink_route current = known ? retain_route(route) : (struct ink_route){0};
    pthread_mutex_unlock(&route_lock);
    dispatch_stroke(current, listener, stroke, mode, last);
    release_route(&current);
}

void cn_layer_changed(void *layer, void *old_state, void *new_state)
{
    drop_closed_notebook();
    if (cn_enabled && g_quarter > 0 && !g_in_our_layout && layer &&
        (layer == g_top_layer || layer == g_bot_layer)) {
        float *rect = (float *)((char *)layer + 0x18);
        u32 *flags = (u32 *)((char *)layer + 0x04);
        float offset = floorf(g_canvas_h * (float)g_quarter / 4.0f + 0.5f);
        float seam = g_canvas_h - offset;
        float want_x0 = g_top_orig_x;
        float want_y0 = (layer == g_top_layer) ? -offset : seam;
        int moved = (fabsf(rect[0] - want_x0) > 1.0f || fabsf(rect[1] - want_y0) > 1.0f);
        int hidden = ((*flags & 1u) != 0);
        if (moved || hidden) {
            klog(4, "KS3Scroll",
                 "Guarded %s layer=%p: was (%.0f,%.0f) flags=0x%x -> kept (%.0f,%.0f)",
                 layer == g_top_layer ? "TOP" : "BOT", layer,
                 rect[0], rect[1], *flags, want_x0, want_y0);
            rect[0] = want_x0;
            rect[1] = want_y0;
            rect[2] = want_x0 + g_canvas_w;
            rect[3] = want_y0 + g_canvas_h;
            *flags &= ~1u;
        }
    }
    orig_layer_changed(layer, old_state, new_state);
}

/* Diagnostic helper callable from gdb for automated testing. */
int cn_test_step(int step_down)
{
    if (step_down) {
        if (g_quarter < 3) return apply_quarter_layout(g_quarter + 1);
        return 0;
    } else {
        if (g_quarter > 0) return apply_quarter_layout(g_quarter - 1);
        return 0;
    }
}

int cn_get_quarter(void) { return g_quarter; }
