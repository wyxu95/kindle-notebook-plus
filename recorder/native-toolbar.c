/* Kindle Scribe 3 / 5.20.1.0.2, KPPMainAppV2 SHA-256 ba696268…624006. */
typedef unsigned int u32;
typedef unsigned short u16;

struct firmware_string {
    const char *data;
    u32 length;
    char storage[16];
};

struct option {
    struct firmware_string id;
    u32 width, height, type, enabled;
    struct firmware_string icon_id, label;
    u32 suffix[7];
};

struct options {
    const struct option *begin, *end, *capacity;
};

struct icon_node {
    void *next;
    struct firmware_string key;
    struct firmware_string files[3];
    u32 hash;
};

struct shared_view {
    void *view, *refcount;
};

struct unix_address {
    u16 family;
    char path[108];
};

struct timeout {
    long seconds, microseconds;
};

extern int socket(int domain, int type, int protocol);
extern int connect(int fd, const struct unix_address *address, u32 length);
extern int setsockopt(int fd, int level, int name, const void *value, u32 length);
extern int send(int fd, const void *buffer, u32 length, int flags);
extern int recv(int fd, void *buffer, u32 length, int flags);
extern int close(int fd);
extern void stock_assign(struct firmware_string *, const struct firmware_string *)
    __asm__("_ZNSt7__cxx1112basic_stringIcSt11char_traitsIcESaIcEE9_M_assignERKS4_");

static const struct unix_address bridge = {1, "/var/run/kindle-notebook-recorder/control"};
static const struct timeout deadline = {2, 0};
static const char record_id[] = "toolbar_option_record";
static const char label[] = "Record audio";
static const char icon[] = "/var/run/kindle-notebook-recorder/microphone.svg";
static const char stop_icon[] = "/var/run/kindle-notebook-recorder/stop.svg";
static const struct options *const notebook_options = (const struct options *)0x03214ef8;
static const struct firmware_string key = {record_id, sizeof record_id - 1, {0}};
static const struct firmware_string mic_path = {icon, sizeof icon - 1, {0}};
static const struct firmware_string stop_path = {stop_icon, sizeof stop_icon - 1, {0}};

static void (*const stock_build)(void *, const struct options *) = (void *)0x01983101;
static void (*const set_enabled)(void *, int) = (void *)0x0197fe63;
static void *(*const stock_find)(void *, const struct firmware_string *) = (void *)0x0195743d;
static u32 (*const stock_hash)(const struct firmware_string *) = (void *)0x01956535;
static void (*const stock_insert)(void *, u32, u32, struct icon_node *, u32) = (void *)0x019586dd;
static void *(*const stock_new)(u32) = (void *)0x0107e980;
static void (*const stock_string)(struct firmware_string *, const char *) = (void *)0x01956609;
static double (*const scaled)(double) = (void *)0x0195adf1;
static void (*const load_svg)(struct shared_view *, const struct firmware_string *,
                              int, int, float, float) = (void *)0x018823ad;
static void (*const replace_icons)(void *, const struct firmware_string *,
                                   const struct shared_view *, const struct shared_view *,
                                   const struct shared_view *) = (void *)0x01975319;
static void (*const release_view)(void **) = (void *)0x01246dc1;
static void (*const invalidate)(void *) = (void *)0x018901e9;

volatile u32 native_recorder_layouts, native_recorder_taps, native_recorder_icons;
volatile int native_recorder_state;

_Static_assert(sizeof(struct firmware_string) == 24, "wrong string ABI");
_Static_assert(sizeof(struct option) == 116, "wrong option ABI");
_Static_assert(sizeof(struct icon_node) == 104, "wrong icon ABI");

static int exchange(const char *message, u32 length)
{
    char answer = 0;
    int fd = socket(1, 1 | 0x80000, 0);
    if (fd < 0)
        return -1;
    setsockopt(fd, 1, 20, &deadline, sizeof deadline);
    setsockopt(fd, 1, 21, &deadline, sizeof deadline);
    if (connect(fd, &bridge, sizeof bridge) == 0 &&
        send(fd, message, length, 0x4000) == (int)length)
        recv(fd, &answer, 1, 0);
    close(fd);
    return answer;
}

static int request(char operation)
{
    int answer = exchange(&operation, 1);
    return answer == 'R' ? 1 : answer == 'I' ? 0 : -1;
}

static int matches(const struct firmware_string *id)
{
    if (id->length != key.length)
        return 0;
    for (u32 i = 0; i < key.length; i++)
        if (id->data[i] != key.data[i])
            return 0;
    return 1;
}

static void add_icon(void *view, int active)
{
    char *controller = *(char **)((char *)view + 0x138);
    char *toolbar = *(char **)(controller + 0xe8);
    char *provider = *(char **)(toolbar + 0x1e8);
    char *map = provider + 0x88;
    u32 buckets = *(u32 *)(map + 4);
    if (*(u32 *)(provider + 0xc0) != 4 || !buckets || buckets > 4096)
        return;
    const struct firmware_string *path = active > 0 ? &stop_path : &mic_path;
    struct icon_node *node = stock_find(map, &key);
    if (node) {
        for (unsigned i = 0; i < 3; i++)
            stock_assign(&node->files[i], path);
        return;
    }
    node = stock_new(sizeof *node);
    node->next = 0;
    stock_string(&node->key, record_id);
    for (unsigned i = 0; i < 3; i++)
        stock_string(&node->files[i], path->data);
    u32 hash = stock_hash(&node->key);
    stock_insert(map, hash % buckets, hash, node, 1);
    native_recorder_icons++;
}

static void copy_option(struct option *out, const struct option *in)
{
    u32 *dest = (u32 *)out;
    const u32 *src = (const u32 *)in;
    for (unsigned i = 0; i < sizeof *out / sizeof *dest; i++)
        dest[i] = src[i];
}

void native_recorder_build(void *view, const struct options *stock)
{
    if (stock != notebook_options || stock->end - stock->begin != 11) {
        stock_build(view, stock);
        return;
    }

    add_icon(view, request('S'));
    struct option data[12];
    for (unsigned i = 0; i < 6; i++)
        copy_option(&data[i], &stock->begin[i]);

    /* Use the native action-button shape between Pointer and the divider. */
    copy_option(&data[6], &stock->begin[9]);
    data[6].id.data = data[6].icon_id.data = record_id;
    data[6].id.length = data[6].icon_id.length = key.length;
    data[6].label.data = label;
    data[6].label.length = sizeof label - 1;
    for (unsigned i = 6; i < 11; i++)
        copy_option(&data[i + 1], &stock->begin[i]);

    const struct options modified = {data, data + 12, data + 12};
    stock_build(view, &modified);
    native_recorder_layouts++;

    void **begin = *(void ***)((char *)view + 0x1c0);
    void **end = *(void ***)((char *)view + 0x1c4);
    for (; begin != end; begin += 2) {
        char *button = *begin;
        if (matches((void *)(button + 0x144))) {
            set_enabled(button, 1);
            break;
        }
    }
}

/* Replay the eight displaced bytes in the original tap callback. Its two
   literal loads are expanded here. The following original instruction
   still performs the PC-relative addition at its original address. */
__attribute__((naked))
static void stock_tap(const void *capture, void **button_ref)
{
    __asm__ volatile(
        "ldr r2, =0x01862e38\n"
        "ldr r3, =0x00014e98\n"
        "push {r4,r5,r6,r7,lr}\n"
        "sub sp, #0x3c\n"
        "ldr pc, =0x019721c5\n"
        ".ltorg\n");
}

void native_recorder_tap(const void *capture, void **button_ref)
{
    char *button = *button_ref;
    if (!matches((void *)(button + 0x144))) {
        stock_tap(capture, button_ref);
        return;
    }
    native_recorder_taps++;
    int active = request('T');
    native_recorder_state = active;
    if (active < 0)
        return;

    char *toolbar = *(char *const *)capture;
    void *view = *(void **)(toolbar + 0x140);
    const struct firmware_string *path = active ? &stop_path : &mic_path;
    struct shared_view svg[3];
    float size = (float)scaled(24.5);
    for (unsigned i = 0; i < 3; i++)
        load_svg(&svg[i], path, button[0x268] != 0, i, size, size);
    replace_icons(view, &key, &svg[0], &svg[1], &svg[2]);
    for (unsigned i = 0; i < 3; i++)
        release_view(&svg[i].refcount);
    invalidate(button);
}

// Both the menu action and its confirmation enter the handler's execute method.
// Resolve the same asset ID as the stock handler before forwarding the action.
extern void destroy_string(struct firmware_string *)
    __asm__("_ZNSt7__cxx1112basic_stringIcSt11char_traitsIcESaIcEED1Ev");

typedef int (*execute_fn)(void *, void ***, void *);

static int guard_delete(void *self, void ***targets, void *context, execute_fn execute)
{
    if (!targets || targets[0] == targets[1])
        return execute(self, targets, context);

    // Both stock handlers act on the first shared pointer only.
    void *asset = *targets[0];
    if (!asset) return 0;
    void **methods = *(void ***)asset;
    void (*get_id)(void *, void *) = methods[2];
    void (*as_string)(struct firmware_string *, void *) = (void *)0x027f9185;
    void (*release_id)(void *) = (void *)0x027f980d;
    unsigned long long value[12];
    struct firmware_string id;
    get_id(value, asset);
    as_string(&id, value);
    release_id(value);
    char message[130];
    message[0] = 'D';
    u32 n = id.length;
    if (n > 0 && n < sizeof(message)-1)
        for (u32 j = 0; j < n; ++j) message[j+2] = id.data[j];
    destroy_string(&id);
    if (!n || n >= sizeof(message)-1) return 0;
    message[1] = (char)n;
    if (exchange(message, n+2) != 'Y') return 0;
    return execute(self, targets, context);
}

// PermanentlyDeleteNotebookActionHandler::execute
int native_recorder_delete(void *self, void ***targets, void *context)
{
    return guard_delete(self, targets, context, (execute_fn)0x02411445);
}

// PermanentlyDeleteFolderActionHandler::execute deletes every notebook below the folder.
int native_recorder_delete_folder(void *self, void ***targets, void *context)
{
    return guard_delete(self, targets, context, (execute_fn)0x0240ffb5);
}
