-- M9 feature test: the debug library and the rest of the standard library.
-- (nups is left out: upvalue counts are not modelled.)
-- (Cases where the semantics follows the manual rather than lua are in tests/spec/.)

local function show(t)
  if not t then print("nil") return end
  print(t.what, t.short_src, t.source, t.linedefined, t.lastlinedefined, t.currentline, t.name, t.namewhat, t.func ~= nil)
end

-- getinfo by level, by function, with options; tail-call frames
local function f(a)
  show(debug.getinfo(1))
  show(debug.getinfo(2))
  show(debug.getinfo(3))
  return a
end
f(1)
local g = function() return f(2) end
g()
show(debug.getinfo(print))
show(debug.getinfo(f, "S"))
show(debug.getinfo(100))
show(debug.getinfo(1, "l"))
local t = {m = function(self) show(debug.getinfo(1, "n")) end}
t:m() t.m(t)
globalfn = function() show(debug.getinfo(1, "n")) end
globalfn()
local up = function() show(debug.getinfo(1, "n")) end
local function useup() up() end
useup()
for _, v in ipairs({1}) do show(debug.getinfo(1, "n")) end

-- tracebacks
print(debug.traceback("msg"))
print(debug.traceback())
local function deep() print(debug.traceback("in deep", 1)) end
local function mid() deep() end
mid()
print(debug.traceback("from level 2", 2))
print(debug.traceback({}) ~= nil, type(debug.traceback({})))
local function recurse(n) if n == 0 then return debug.traceback("deep recursion") end return (recurse(n - 1)) end
print(recurse(30))

-- hooks: call/return/tail return, then line
local events = {}
local function hook(ev, line) events[#events + 1] = ev .. (line and (":" .. line) or "") .. ":" .. tostring(debug.getinfo(2, "n").name) end
local function callee(x) return x end
local function tailer(x) return callee(x) end
debug.sethook(hook, "cr")
tailer(1)
print(type(debug.gethook()))
debug.sethook()
print(table.concat(events, " "))
print(debug.gethook())
events = {}
debug.sethook(hook, "l")
local x = 1
x = x + 1
debug.sethook()
print(table.concat(events, " "))
local h, mask, count = (function() debug.sethook(print, "rc", 0) local a, b, c = debug.gethook() debug.sethook() return a, b, c end)()
print(h == print, mask, count)

-- debug.getmetatable / setmetatable ignore __metatable
local locked = setmetatable({}, {__metatable = "locked"})
print(getmetatable(locked), type(debug.getmetatable(locked)))
debug.setmetatable(locked, nil)
print(getmetatable(locked))
print(debug.getmetatable("").__index == string, type(debug.getregistry()))

-- math
print(math.log10(1000), math.log10(2), math.frexp(8), math.frexp(-3), math.frexp(0), math.ldexp(0.75, 3), math.modf(3.7), math.modf(-3.7), math.modf(5))
print(math.sinh(1), math.cosh(1), math.tanh(1), math.sinh(0), math.tanh(100))

-- base
print(tonumber("ff", 16), tonumber("z", 36), tonumber("777", 8), tonumber("12", 2), tonumber(" 10 ", 16), tonumber("8", 8), tonumber("", 16))
print(collectgarbage("count") > 0, collectgarbage(), collectgarbage("step"), collectgarbage("setpause", 100), gcinfo() > 0)
print(pcall(tonumber, "1", 99), pcall(collectgarbage, "bogus"))

-- os: dates of a fixed time in UTC ("!"). os.time(table) is left out: lua
-- reads the table as local time, which depends on the machine's time zone.
print(os.date("!%Y-%m-%d %H:%M:%S %A %B %j %w %p %I %y %a %b %c %x %X %%", 1700000000))
local d = os.date("!*t", 1700000000) print(d.year, d.month, d.day, d.hour, d.min, d.sec, d.wday, d.yday, d.isdst)
print(os.difftime(10, 4), os.getenv("NO_SUCH_VAR_123"), os.setlocale(), type(os.time()), type(os.clock()))
print(pcall(os.time, {year = 2000}))

-- io
print(io.write("a", "b"), io.stdout:write("c\n"))
print(io.type(io.stdout), io.type(42), type(io.stderr), io.output() == io.stdout)
io.stderr:write("this goes to stderr\n")
