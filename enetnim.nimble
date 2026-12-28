# Package

version       = "0.1.0"
author        = "Göran Krampe"
description   = "ENet networking library for Nim (hand-written bindings, no code generator)"
license       = "MIT"
srcDir        = "src"
skipDirs      = @["examples", "tests"]

# Dependencies

requires "nim >= 2.0.0"

# Tasks

task test, "Run all tests":
  exec "nim c -r --hints:off tests/test_basic.nim"

task examples, "Build and run the example":
  exec "nim c -r --hints:off examples/simple_echo.nim"
