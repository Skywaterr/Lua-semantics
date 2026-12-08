-- Behaviours where the Lua 5.1 Reference Manual and PUC-Rio lua disagree.
-- The semantics follows the manual, so the expected output
-- (manual.expected) is written by hand from the manual's text: lua itself
-- prints something else for every line below.

-- §2.1: numerals are decimal, with an optional decimal part and exponent,
-- or integer hexadecimal constants. §5.1 tonumber (base 10): "the number
-- can have a decimal part, as well as an optional exponent part".
-- (lua's strtod also takes hex floats and the words inf and nan.)
print(tonumber("0x10"), tonumber("0X1F"), tonumber("0x1p4"), tonumber("0x1.8p1"), tonumber("0x.8"))
print(tonumber("inf"), tonumber("-inf"), tonumber("nan"), tonumber("infinity"), tonumber("1e400"))
print(pcall(function() return "inf" + 1 end))
print()

-- §5.1 tonumber: "In other bases, only unsigned integers are accepted."
-- (lua's strtoul takes a sign, and a 0x prefix in base 16.)
print(tonumber("ff", 16), tonumber("-ff", 16), tonumber("+7", 8), tonumber("0x1f", 16), tonumber(" 10 ", 16), tonumber("z", 36))
print()

-- §2.5.9: a vararg function has `...`; there is no implicit local `arg`
-- table (§7.1: that 5.0 mechanism was replaced; lua keeps it under
-- LUA_COMPAT_VARARG). `arg` is the global table of script arguments (§6).
local function f(...) 
    print("HELLO")
    print(arg)
    print(_G.arg)
    print("WORLD")
    return arg == _G.arg, select("#", ...) end
print(f(1, 2))
print()

-- §5.4 string.format: "does not accept string values containing embedded
-- zeros, except as arguments to the q option". ((the official C implementation of) lua cuts %s at the zero.)
print(pcall(function() return string.format("%s", "a\0b") end))
print(pcall(function() return string.format("a\0%d", 1) end))
print(string.format("%q", "a\0b") == '"a\\000b"')
print()

-- §5.4.1: "A pattern cannot contain embedded zeros. Use %z instead."
-- (lua's matcher stops at the zero.) A plain find takes no pattern.
print(("a\0b"):find("%z"), ("a\0b"):find("\0", 1, true))
print(pcall(function() return ("a\0b"):find("\0") end))
print(pcall(function() return string.gsub("x", "a\0", "") end))
print()

-- §5.1 select: the index is a number or the string "#".
-- (lua accepts any string starting with '#'.)
print(select("#", 1, 2, 3))
print(pcall(function() return select("#xlkasdjlakjdlkajd", 1, 2) end))
print()

-- §5.2 coroutine.wrap: "In case of error, propagates the error to the
-- caller." (lua prefixes a string error with its caller's position.)
local w = coroutine.wrap(function() error("boom", 0) end)
print(pcall(function() return w() end))
local w2 = coroutine.wrap(function() error("boom") end)
print(pcall(function() return w2() end))
