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

local timeout = ffi.new("struct timeout", {2, 0})
local cred = ffi.new("struct credentials[1]")
local length = ffi.new("unsigned int[1]")
local byte = ffi.new("char[1]")
local ctl = "/var/run/kindle-notebook-recorder/recording.sh"
while true do
    local client = c.accept4(fd, nil, nil, 0x80000)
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
                if action then
                    local pipe = assert(io.popen("su -s /bin/sh -c '" .. ctl .. " " .. action .. "' voicetranscriptiond"))
                    local result = pipe:read("*l")
                    pipe:close()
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
