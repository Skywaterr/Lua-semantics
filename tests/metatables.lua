local function selfSandbox()
  setfenv(1, {print = print})
  y_global = "inside"
  return y_global
end
print(selfSandbox(), y_global)
