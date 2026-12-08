
function f()
    setfenv(1, {setfenv=setfenv, print=print})
    var1 = 1
    setfenv(1, {setfenv=setfenv, print=print})
    var2 = 2
    print(var1)
    print(var2)
end

f()
print(var1)
print(var2)
