-- M10 feature test: edge cases not covered elsewhere: number limits and
-- conversions, string byte order and embedded zeros, evaluation order,
-- scoping corners, odd table keys, indexing non-tables, and the Lua and C
-- stack limits (LUAI_MAXCALLS, LUAI_MAXCCALLS).
-- (Cases where the semantics follows the manual rather than lua are in tests/spec/.)

-- numbers
local z = 0
print(2^0.5, (-8)^(1/3), 0^0, 0^-1, (-2)^2, (-2)^3, 2^1024, 2^-1080, 10^308 * 10)
print(1/0 - 1/0, -(1/0), 1/0 > 1e308, -z, z * -1, 1/(-z), math.huge == 1/0)
print(0/0 == 0/0, 0/0 ~= 0/0, (0/0) < 1, 1 < (0/0), math.max(0/0, 1), math.min(1, 0/0))
print(2^53, 2^53 + 1, 2^63, -2^63, 1e15, 1e16, 123456789012, 0.1 + 0.2, 100 * 1.1)
print(tonumber("1e+2"), tonumber("1E-2"), tonumber(".e1"), tonumber("1."), tonumber("- 1"), tonumber("--1"), tonumber("0x-1"))
print(tonumber("  -7  "), tonumber("1e309"), tonumber("-1e309"), tonumber("0x7fffffff"), tonumber("0xFFFFFFFFFFFFFFFF"))
print(string.format("%d %d %d", 2^31, -2^31, 3.99), string.format("%5.1f|%-8.3e|%G", -0.05, 123456, 1e-20))
-- strings: byte order, embedded zeros, high bytes
print("a\0b" < "a\0c", #"a\0b", ("a\0b"):byte(2), "\255" > "a", "Z" < "a", "abc" < "abcd", "" == "", "\0" > "")
print(("x"):rep(3, nil), ("abc"):sub(2, -2), ("abc"):sub(-100, 100), ("hello"):find("l", -2), ("hello"):find("xyz", 10))
print(string.format("%q", "\1\2\0013"))
print(("abc"):upper():lower():len(), #tostring(12.5), tostring(nil) .. "|", 10 .. 20, 1.5 .. "")
print(("%5s|%-5s|%.2s"):format("ab", "cd", "efgh"), ("[%c%c]"):format(65, 255):byte(1, -1))
-- evaluation order
local log = {}
local function v(x) log[#log + 1] = type(x) == "function" and "fn" or x return x end
local t = {}
t[v("k1")], t[v("k2")] = v("a"), v("b")
local _ = v(1) + v(2) * v(3)
local _ = {v("c1"), v("c2"), k = v("c3")}
local id = function(...) return ... end
print(v(id)(v("g"), v("h")), table.concat(log, " "))
-- scoping corners
local x = "outer"
do local x = x .. "+inner" print(x) end
print(x)
local fns = {}
local i = 1
while i <= 3 do local j = i fns[i] = function() return j end i = i + 1 end
print(fns[1](), fns[2](), fns[3]())
local function rec(n) if n == 0 then return "base" end return rec(n - 1) end
print(rec(5))
local a, b, c = (function() return 1, 2, 3 end)()
print(a, b, c, select("#", (function() end)()), select("#", nil, nil))
local function va(...) local n = select("#", ...) return n, ... end
print(va(), va(nil), va(nil, nil))
print(select(-1, 1, 2, 3), select(2, "a", "b", "c"))
-- integer-valued float keys and odd keys
local k = {}
k[1] = "int" k[1.5] = "float" k[2^53] = "big" k[-1] = "neg"
print(k[1.0], k[3/2], k[2^53], k[-1], #k)
k[true] = "t" k[k] = "self"
print(k[true], k[k], k[false])
-- metamethods on strings and numbers
print(("x"):rep(2), pcall(function() return (5):foo() end))
print(pcall(function() local n = 5 return n.x end))
print(getmetatable("").__index == string, getmetatable(5))
print(#arg, ...)
print(pcall(table.concat, {1, {}, 3}))
print(1e2, 0X1F, 0x10)

-- stack limits
local depth = 0
local function f() depth = depth + 1 return 1 + f() end
print(pcall(f)) print("depth", depth)
depth = 0
local function g() depth = depth + 1 local t = setmetatable({}, {__index = function() return g() end}) return t.x end
print(pcall(g)) print("depth", depth)
depth = 0
local function h() depth = depth + 1 return pcall(h) end
print(h()) print("depth", depth)
local function tail(n) if n == 0 then return "tail ok" end return tail(n - 1) end
print(tail(100000))
depth = 0
local function s() depth = depth + 1 return tostring(setmetatable({}, {__tostring = s})) end
print(pcall(s)) print("depth", depth)
