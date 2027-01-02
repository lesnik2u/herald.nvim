# Contributing

Bug reports and pull requests are welcome. For a new option, open an issue first, so we can agree on it.

Before you open a pull request:

```sh
nvim --clean -l tests/run.lua   # tests
stylua --check .                # formatting
luacheck --std luajit --globals vim --no-max-line-length lua plugin
```

- Keep it working on Neovim 0.9.5. CI tests 0.9.5, stable and nightly.
- Add a test for a fixed bug or a new option, and put new main options in the README.
- Start the commit message with "Add" only for a new feature: it makes a minor version, any other a patch.
