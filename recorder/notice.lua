-- Display a non-interactive line in the workspace toolbar while recording.
local ffi = require("ffi")
ffi.cdef[[
int getppid(void);
int getpid(void);
int prctl(int, unsigned long, unsigned long, unsigned long, unsigned long);
int pipe(int *);
int fork(void);
int dup2(int,int);
int close(int);
int read(int,void*,unsigned int);
int execv(const char*,const char**);
void _exit(int);
void gtk_init(int*,char***);
void *gtk_window_new(int);
void gtk_window_set_accept_focus(void*,int);
void gtk_window_move(void*,int,int);
void gtk_window_set_title(void*,const char*);
void *gtk_label_new(const char*);
void gtk_label_set_ellipsize(void*,int);
void gtk_label_set_single_line_mode(void*,int);
void gtk_widget_modify_font(void*,void*);
void *pango_font_description_from_string(const char*);
void pango_font_description_free(void*);
void gtk_widget_set_size_request(void*,int,int);
void gtk_container_add(void*,void*);
void gtk_widget_realize(void*);
void *gtk_widget_get_window(void*);
void *gdk_region_new(void);
void gdk_region_destroy(void*);
void gdk_window_input_shape_combine_region(void*,void*,int,int);
int gdk_screen_width(void);
int gdk_screen_height(void);
void gtk_widget_show_all(void*);
void gtk_widget_hide(void*);
void gtk_main(void);
void gtk_main_quit(void);
unsigned int g_timeout_add(unsigned int,int(*)(void*),void*);
int g_source_remove(unsigned int);
unsigned int g_unix_fd_add(int,int,int(*)(int,int,void*),void*);
]]
local C = ffi.C
local gtk = ffi.load("libgtk-x11-2.0.so.0")
local conflict = arg[1] ~= "workspace"
local id = assert(arg[2]:match("^[%w_!%-]+$"))

local function follow_parent(parent)
    assert(C.prctl(1, 15, 0, 0, 0) == 0)
    if C.getppid() ~= parent then C._exit(0) end
end

local events
if not conflict then
    follow_parent(tonumber(arg[3]))
    local pipe = ffi.new("int[2]")
    assert(C.pipe(pipe) == 0)
    local args = ffi.new("const char *[6]", {
        "/usr/bin/lipc-wait-event", "-m", "com.lab126.appmgrd",
        "historyChange,appStateChange", nil
    })
    local parent = C.getpid()
    local pid = C.fork()
    assert(pid >= 0)
    if pid == 0 then
        follow_parent(parent)
        C.close(pipe[0])
        C.dup2(pipe[1], 1)
        C.close(pipe[1])
        C.execv(args[0], args)
        C._exit(1)
    end
    C.close(pipe[1])
    events = pipe[0]
end

local function line(cmd)
    local f = io.popen(cmd)
    if not f then return "" end
    local result = f:read("*l") or ""
    f:close()
    return result
end

-- Only a validated notebook ID enters the query. Titles stay plain GTK text.
local title = line([[sqlite3 -readonly /var/local/ksdk.asset.db "SELECT coalesce(nullif(json_extract(ADDITIONAL_DATA,'$.title'),''),TITLE) FROM Nodes WHERE ASSET_ID=']] .. id .. [[' LIMIT 1"]])
if title == "" then title = id end
local message = '“' .. title .. '”笔记正在录音'
if arg[1] == "deleting" then message = "笔记正在录音"
elseif conflict then message = '不能同时为两本笔记录音。请先停止“' .. title .. '”的录音。' end

gtk.gtk_init(nil,nil)
local win = gtk.gtk_window_new(1)
gtk.gtk_window_set_title(win,"Kindle notebook recording")
gtk.gtk_window_set_accept_focus(win,0)
local label = gtk.gtk_label_new(message)
gtk.gtk_label_set_single_line_mode(label,1)
gtk.gtk_label_set_ellipsize(label,2)
local font = gtk.pango_font_description_from_string("STHeiti 46px")
gtk.gtk_widget_modify_font(label,font)
gtk.pango_font_description_free(font)
gtk.gtk_container_add(win,label)
gtk.gtk_widget_realize(win)
local empty = gtk.gdk_region_new()
gtk.gdk_window_input_shape_combine_region(gtk.gtk_widget_get_window(win),empty,0,0)
gtk.gdk_region_destroy(empty)

local function show()
    local w,h = gtk.gdk_screen_width(),gtk.gdk_screen_height()
    local width = math.floor(w * (conflict and 0.9 or 0.70))
    gtk.gtk_widget_set_size_request(label,width,88)
    gtk.gtk_window_move(win,math.floor((w-width)/2),conflict and math.floor(h*0.15) or 230)
    gtk.gtk_widget_show_all(win)
end

if conflict then
    show()
    gtk.g_timeout_add(4500,function() gtk.gtk_main_quit(); return 0 end,nil)
else
    local timer
    local refresh = ffi.cast("int(*)(void*)",function()
        timer = nil
        local context = line("lipc-get-prop com.lab126.appmgrd activeContext")
        if context:find("app://com.lab126.KPPMainApp?",1,true)
            and (context .. "&"):match("[?&]view=KPP_NOTEBOOK&") then
            show()
        else
            gtk.gtk_widget_hide(win)
        end
        return 0
    end)
    local buffer = ffi.new("char[4096]")
    gtk.g_unix_fd_add(events,1,function(fd)
        if C.read(fd,buffer,4096) <= 0 then gtk.gtk_main_quit(); return 0 end
        if timer then gtk.g_source_remove(timer) end
        timer = gtk.g_timeout_add(120,refresh,nil)
        return 1
    end,nil)
    timer = gtk.g_timeout_add(120,refresh,nil)
end
gtk.gtk_main()
