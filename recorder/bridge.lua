-- Accept only the Kindle framework user and validated recorder commands.
local ffi = require("ffi")
ffi.cdef[[
struct address { unsigned short family; char path[108]; };
struct credentials { int pid; unsigned int uid, gid; };
struct timeout { long sec, usec; };
int socket(int,int,int);
int bind(int,const void*,unsigned int);
int listen(int,int);
int accept4(int,void*,void*,int);
int getsockopt(int,int,int,void*,unsigned int*);
int setsockopt(int,int,int,const void*,unsigned int);
int recv(int,void*,unsigned int,int);
int send(int,const void*,unsigned int,int);
int close(int);
int chmod(const char*,unsigned int);
int chown(const char*,unsigned int,unsigned int);
]]

local c = ffi.C
local path = "/var/run/kindle-notebook-recorder/control"
local address = ffi.new("struct address", {1, path})
local fd = c.socket(1, 1 + 0x80000, 0)
assert(fd >= 0 and c.bind(fd, address, ffi.sizeof(address)) == 0, "bind failed")
assert(c.chown(path, 0, 150) == 0 and c.chmod(path, 432) == 0, "socket permissions")
assert(c.listen(fd, 4) == 0, "listen failed")

-- tinyrot can drop all syslog archives at once. Keep the page events of the
-- latest opened notebook for active-page.sh. Accept wakes up to follow the log.
-- The journal holds the open event, the latest line per editor view and the
-- active view, which replay to the same state as the full event stream.
local journal = "/var/run/kindle-notebook-recorder/page-events"
local OPEN = "[NotebookAppManager:INFO] Opening notebook with ID:"
local REGISTER = "[EditorCoordinator:INFO] Registering EditorView"
local UPDATE = "[EditorCoordinator:INFO] Updating context for EditorView"
local ACTIVE = "[EditorCoordinator:INFO] Setting active EditorView"
local DEREGISTER = "[EditorCoordinator:INFO] Deregistering EditorView"
local opening, views, active, dirty = nil, {}, nil, false
local function field(line, n)
    local t = {}
    for f in line:gmatch("%S+") do t[#t + 1] = f end
    return n > 0 and t[n] or t[#t + 1 + n]
end
local function consume(line)
    if not line:find(" KPPMainApp: [", 1, true) then return end
    if line:find(OPEN, 1, true) then
        opening, views, active = line, {}, nil
    elseif line:find(REGISTER, 1, true) or line:find(UPDATE, 1, true) then
        views[field(line, -4)] = line
    elseif line:find(DEREGISTER, 1, true) then
        views[field(line, 7)] = nil
    elseif line:find(ACTIVE, 1, true) then
        active = line
    else
        return
    end
    dirty = true
end
-- A restarted bridge keeps the notebook that is already open.
do
    local saved = io.open(journal, "r")
    if saved then
        for line in saved:lines() do consume(line) end
        saved:close()
    end
end
local log, offset, partial = nil, 0, ""
local function drain()
    while true do
        local chunk = log:read(65536)
        if not chunk then return end
        offset = offset + #chunk
        local text, rest = partial .. chunk, 1
        for line, stop in text:gmatch("([^\n]*)\n()") do
            rest = stop
            consume(line)
        end
        partial = text:sub(rest)
    end
end
local function follow_log()
    if not log then
        log = io.open("/var/log/messages", "rb")
        if not log then return end
        offset, partial = 0, ""
    end
    drain()
    -- tinyrot renames the log and syslog-ng opens a new file. Finish the old
    -- file through the open handle first, so no event before the rename is lost.
    local current = io.open("/var/log/messages", "rb")
    if current and current:seek("end") < offset then
        log:close()
        log, offset, partial = current, 0, ""
        log:seek("set", 0)
        drain()
    elseif current then
        current:close()
    end
    if dirty then
        local lines = {opening}
        for _, line in pairs(views) do lines[#lines + 1] = line end
        lines[#lines + 1] = active
        local out = assert(io.open(journal .. ".new", "w"))
        out:write(table.concat(lines, "\n"), "\n")
        out:close()
        c.chmod(journal .. ".new", 420)
        assert(os.rename(journal .. ".new", journal))
        dirty = false
    end
end
c.setsockopt(fd, 1, 20, ffi.new("struct timeout", {10, 0}), ffi.sizeof("struct timeout"))
pcall(follow_log)

local timeout = ffi.new("struct timeout", {2, 0})
local cred = ffi.new("struct credentials[1]")
local length = ffi.new("unsigned int[1]")
local byte = ffi.new("char[1]")
local ctl = "/var/run/kindle-notebook-recorder/recording.sh"
while true do
    local client = c.accept4(fd, nil, nil, 0x80000)
    pcall(follow_log)
    if client >= 0 then
        length[0] = ffi.sizeof(cred[0])
        if c.getsockopt(client, 1, 17, cred, length) == 0 and cred[0].uid == 9000 then
            c.setsockopt(client, 1, 20, timeout, ffi.sizeof(timeout))
            if c.recv(client, byte, 1, 0) == 1 then
                local op = ffi.string(byte, 1)
                local action
                if op == "S" or op == "T" then
                    action = op == "S" and "status" or "toggle"
                elseif op == "D" and c.recv(client, byte, 1, 0) == 1 then
                    local n = ffi.cast("unsigned char", byte[0])
                    local id = ffi.new("char[128]")
                    if n > 0 and n <= 128 and c.recv(client, id, n, 256) == n then
                        local name = ffi.string(id, n)
                        if name:match("^[%w_!%-]+$") then action = "can-delete " .. name end
                    end
                end
                -- A client that already gave up must not trigger a late action.
                if action and c.recv(client, byte, 1, 0x42) == 0 then action = nil end
                if action then
                    -- A stuck helper must not stop the bridge from serving.
                    local pipe = io.popen("timeout 5 su -s /bin/sh -c '" .. ctl .. " " .. action .. "' voicetranscriptiond")
                    local result = pipe and pipe:read("*l")
                    if pipe then pipe:close() end
                    local answer = "E"
                    if result == "allowed" then answer = "Y"
                    elseif result == "recording" then answer = "R"
                    elseif result == "idle" or (result and result:sub(1, 1) == "/") then answer = "I" end
                    c.send(client, answer, 1, 0x4000)
                end
            end
        end
        c.close(client)
    end
end
