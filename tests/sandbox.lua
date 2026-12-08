function bad()
    _G.g
end

setfenv(bad, {})
bad()
print(g)
