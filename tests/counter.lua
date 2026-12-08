local next = coroutine.create(function ()
  local i = 1
  while true do
    coroutine.yield(i)
    i = i + 1
  end
end)

print(coroutine.resume(next))
