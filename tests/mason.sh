#!/usr/bin/env bash
# Offline tests with real Neovim and an asynchronous Mason fixture.
set -eu
cd "$(dirname "$0")/.."
source common.sh
init_colors
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
export HOME="$root" XDG_DATA_HOME="$root/data" XDG_STATE_HOME="$root/state"
export XDG_CACHE_HOME="$root/cache" XDG_CONFIG_HOME="$root/config" NVIM_APPNAME=nvim
export NVIM_LOG_FILE="$root/nvim.log"
lua="$root/data/nvim/lazy/mason.nvim/lua"
bin="$root/data/nvim/mason/bin"
mkdir -p "$lua" "$bin"
echo 'return {setup = function() vim.g.ready = true end}' > "$lua/mason.lua"
cat > "$lua/mason-registry.lua" <<'LUA'
local bin = vim.fn.stdpath("data") .. "/mason/bin/"
return {
  refresh = function(cb)
    assert(vim.g.ready)
    vim.defer_fn(function() cb(true) end, 10)
  end,
  get_package = function(name)
    local path = bin .. name
    return {
      is_installed = function() return vim.fn.filereadable(path .. ".receipt") == 1 end,
      install = function(_, _, cb)
        vim.fn.writefile({name}, vim.env.HOME .. "/calls", "a")
        vim.defer_fn(function()
          if vim.env.FAIL then return cb(false, vim.env.FAIL) end
          vim.fn.writefile({}, path .. ".receipt")
          if not vim.env.INCOMPLETE then
            vim.fn.writefile({"#!/bin/sh", 'test "$1" = --version || exit 2', 'echo ' .. name}, path)
            vim.fn.setfperm(path, "rwx------")
          end
          cb(true)
        end, 20)
      end,
    }
  end,
}
LUA
gate() {
  : > "$root/calls"
  nvim --headless -u NONE -i NONE -l "$PWD/provision-mason.lua" "$PWD/config/shell.lua" > "$root/log" 2>&1
}
expect_error() {
  if gate; then echo "Unexpected success" >&2; exit 1; fi
  grep -F "$1" "$root/log"
}
FAIL='npm exit 1' expect_error 'npm exit 1'
FAIL='npm EACCES' expect_error EACCES
gate
test "$(wc -l < "$root/calls")" -eq 3
gate
test ! -s "$root/calls"
mv "$bin/shfmt" "$root/old"
INCOMPLETE=1 expect_error 'Missing Mason executable'
gate
test "$(cat "$root/calls")" = shfmt
echo 'exit 9' >> "$bin/shfmt"
expect_error 'failed (9)'
npm() { echo "$root"; }
check_npm_cache
find() { echo "$root/foreign"; }
if (check_npm_cache) > "$root/error" 2>&1; then exit 1; fi
grep -F "$root/foreign" "$root/error"
echo PASS
