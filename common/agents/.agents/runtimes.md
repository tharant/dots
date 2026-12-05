# Runtime Rules

The host already has a runtime stack. Use it; do not install a second one.

## What loads

- `~/.envrc` calls `use_runtimes ./.runtimesrc` through direnv.
- `~/.runtimesrc` sets the tree-root defaults: python 3.12, node 24, java 25.
- The nearest `.runtimesrc` wins; ancestor `.envrc` files chain automatically.
- Backends: python → uv, node → fnm, java → sdkman. `runtimes` manages those
  three. Everything else uses its native manager.

## Commands

```bash
runtimes status                 # installed runtimes and store paths
runtimes ensure [dir]           # satisfy <dir>/.runtimesrc
runtimes install java 21        # foreground install
runtimes path java 21           # JAVA_HOME
```

## Per-language managers

| Language | Manager | Switch with |
|---|---|---|
| Java/Scala | sdkman | `sdk install java 21.0.x-amzn` then `sdk default java 21.0.x-amzn` |
| Node | fnm | `fnm install 22` then `fnm default 22` |
| Python | uv | `uv python install 3.13` then `uv venv --python 3.13` |
| Rust | rustup | `rustup toolchain install 1.xx` then `rustup default 1.xx` |
| Zig | zigup | `zigup 0.14.x` then `zigup default 0.14.x` |
| Lua | hererocks | `hererocks . -l 5.4` |
| Common Lisp | roswell | `ros install sbcl-bin` |

## Rules

- Never `apt install` a language runtime or JDK on the host.
- Never source `sdkman-init.sh` inside a direnv evaluation; use the locked
  `JAVA_HOME`.
- Never `eval "$(fnm env ...)"` inside a direnv evaluation.
- A project pins versions with `.runtimesrc`; commit `.runtimesrc.lock` only
  when the project wants reproducible installs.
- Inside a disposable build clone, switch with the manager and publish the
  clone back; the `build-env` skill is planned and will document the exact
  commands.
