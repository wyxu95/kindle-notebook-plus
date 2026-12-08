"""Replay a page turn with a delayed dry-ink callback on the host."""
from pathlib import Path
import re
import subprocess
import tempfile


def test_stroke_routing():
    source = (Path(__file__).resolve().parents[1] /
              "continuous-notes/continuous_notes.c").read_text()
    # Host pointers can be wider than the Kindle's ARM32 pointers.
    source = re.sub(r'^_Static_assert\(sizeof\(struct kindle_stroke\).*$', '',
                    source, flags=re.MULTILINE)
    for name in ("orig_on_stroke", "sp_copy_ctrl", "sp_release", "stroke_ctor",
                 "stroke_get_ctx", "stroke_set_pts", "orig_set_act"):
        source, count = re.subn(r"static const (\w+) " + name + r" = [^;]+;",
                                r"static \1 " + name + ";", source)
        assert count == 1, name
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "replay.c"
        path.write_text(source + REPLAY)
        exe = path.with_suffix("")
        subprocess.run(["cc", "-pthread", str(path), "-lm", "-o", str(exe)], check=True)
        subprocess.run([str(exe)], check=True)


REPLAY = r"""
#include <assert.h>

static char first[512], second[512], unrelated[512];
static int refs[2], count;
static void *targets[4];
static int ys[4];

static void retain(void **dst, void *const *src) {
    *dst = *src;
    ++*(int *)*dst;
}
static void release(void **ctrl) {
    if (*ctrl == refs || *ctrl == refs + 1) --*(int *)*ctrl;
    else free(*ctrl);
    *ctrl = NULL;
}
static void init(struct kindle_stroke *s) {}
static void context(struct sp *c, const struct kindle_stroke *s) {}
static void activate(void *self, struct sp *ev, const struct rect *c, const struct rect *n) {}
static void points(struct kindle_stroke *s, const struct stroke_point *p, int n) {
    s->points = (struct stroke_point *)p;
    s->num_points = n;
}
static void record(void *listener, struct sp *value, u32 mode, int last) {
    struct kindle_stroke *stroke = value->ptr;
    assert(count < 4);
    targets[count] = listener;
    ys[count++] = stroke->points[0].y;
}

int main(void) {
    sp_copy_ctrl = retain;
    sp_release = release;
    orig_on_stroke = record;
    stroke_ctor = init;
    stroke_get_ctx = context;
    stroke_set_pts = points;
    orig_set_act = activate;

    struct stroke_point line[2] = {{.y = 700}, {.y = 800}};
    struct kindle_stroke stroke = {.points = line, .num_points = 2};
    struct sp input = {&stroke, NULL}, next = {second, refs + 1};
    g_reg[0].ev = g_active_ev = first;
    g_reg[1].ev = g_bot_ev = second;
    g_active_ctrl = refs;
    g_bot_ctrl = refs + 1;
    g_canvas_h = 1000;
    g_quarter = 1;
    publish_route();
    cn_on_stroke(first + 0x140, &input, 0, 1);
    assert(count == 2 && targets[0] == first + 0x140 && ys[0] == 950);
    assert(targets[1] == second + 0x140 && ys[1] == 0);

    // Native navigation has closed the split, but the old listener still fires.
    g_quarter = 0;
    g_bot_ev = g_bot_ctrl = NULL;
    cn_set_act(NULL, NULL, NULL, NULL);
    cn_set_act(NULL, &next, NULL, NULL);
    cn_on_stroke(first + 0x140, &input, 0, 1);
    assert(count == 3 && targets[2] == second + 0x140 && ys[2] == 700);
    cn_on_stroke(unrelated + 0x140, &input, 0, 1);
    assert(count == 4 && targets[3] == unrelated + 0x140);
    cn_set_act(NULL, NULL, NULL, NULL);
    assert(refs[0] == 0 && refs[1] == 0);
}
"""

if __name__ == "__main__":
    test_stroke_routing()
