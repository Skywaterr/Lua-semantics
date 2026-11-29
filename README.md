

# Quick Start 

Since our semantics will be testing `Lua 5.1`, build from the following [source](https://www.lua.org/ftp/lua-5.1.5.tar.gz$0). In a directory of your choice, untar and run their Makefile:

```bash
tar zxf lua-5.1.5.tar
cd lua-5.1.5
make macosx
```


# Building for MacOS

If you have `nmap` installed, one of its dependencies will be the most updated version of `Lua`, which is not backwards compatible with some of the tests for `Lua 5.1` (example, `/tests/echo.lua`). In that case, to run the tests in this repository, you will need to point `lua` to your 5.1 binary:

```bash
echo 'export PATH="/path/to/your/binary/lua:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

# Makefile Targets

Run `make generate` to run `lua` on each `.lua` file within `tests`. The output files will go into the `reference-output` folder.

Later on, when we generate output files from the same `tests` directory and put them into an `output` folder, we can see if the output matches with the reference via 

```bash
make compare output reference-output
```

# Not Tested / Out of Scope

These parts of Lua 5.1 are missing from the K semantics, or are implemented but not covered by `make test`:

- **Not implemented:**
  - `loadstring`/`load`/`dofile`
  - `require`/`module`/`package`
  - `io.open` and file I/O beyond stdin/stdout/stderr
  - `os.remove`/`rename`/`tmpname`/`execute`
  - `string.dump`
  - `debug.getlocal`/`setlocal`/`getupvalue`/`setupvalue`/`debug.debug`
  - userdata other than the standard file handles.
- **Simplified:**
  - `os.clock` always returns 0; local time is treated as UTC in `os.date`/`os.time`
  - `debug.getinfo`'s `nups` is always 0; count hooks are not supported
  - `__gc`, `__mode` and `collectgarbage` have no effect: garbage collection is not modelled
- **Implemented but not tested:**
  - `os.getenv`
  - `os.time`
  - `io.read`/`io.lines` on stdin
