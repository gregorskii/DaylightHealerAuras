#!/bin/sh
# Healer Aura's offline tests (LuaJIT or Lua 5.1).
set -e
cd "$(dirname "$0")/.."
LUA="${LUA:-luajit}"
"$LUA" tests/smoke_test.lua
