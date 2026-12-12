-- Run with -u NONE so LazyVim's asynchronous ensure_installed cannot race us.
local required
for _, spec in ipairs(dofile(arg[1])) do
  if spec[1] == "mason-org/mason.nvim" then
    required = spec.opts.ensure_installed
  end
end
assert(required and #required > 0, "Liste Mason absente de " .. arg[1])

local data = vim.fn.stdpath("data")
vim.opt.runtimepath:prepend(data .. "/lazy/mason.nvim")
require("mason").setup()
local registry = require("mason-registry")

local function await(label, start)
  local done, success, result = false
  start(function(ok, value)
    success, result, done = ok, value, true
  end)
  assert(vim.wait(300000, function() return done end, 100), label .. " : délai dépassé ou interruption")
  if not success then error(label .. " : " .. vim.inspect(result)) end
end

await("Registre Mason", registry.refresh)
local bin = data .. "/mason/bin/"
for _, name in ipairs(required) do
  local pkg = registry.get_package(name)
  if not pkg:is_installed() or vim.fn.executable(bin .. name) ~= 1 then
    print("Installation Mason : " .. name)
    await(name, function(callback) pkg:install({}, callback) end)
  end
  assert(pkg:is_installed(), "Installation Mason incomplète : " .. name)
end

for _, name in ipairs(required) do
  local path = bin .. name
  assert(vim.fn.executable(path) == 1, "Exécutable Mason absent : " .. path)
  local result = vim.system({ path, "--version" }, { text = true }):wait(15000)
  assert(result.code == 0 and result.signal == 0,
    path .. " --version : échec (" .. result.code .. ") " .. (result.stderr or ""))
  print(name .. " : " .. vim.trim(result.stdout or ""))
end
