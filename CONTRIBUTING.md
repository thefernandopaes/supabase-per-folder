# Contributing

Issues, forks and pull requests are welcome.

## Run the tests

They use temporary folders. No network, no Supabase account and no changes to your real profile.

```powershell
powershell -ExecutionPolicy Bypass -File tests\run.ps1
```

If you have PowerShell 7, run `pwsh -File tests\run.ps1` too. Both must pass.

## Ground rules

- The script must run on Windows PowerShell 5.1, which ships with Windows. No modules to install.
- Read-only stays the default.
- Never ask for, print or store a password or token.
- Validate everything before writing, and never drop settings that were already in a file.
- Keep CRLF line endings in `.cmd` and `.ps1` files.
- Add a test for every behavior you change.

## Good places to start

- A macOS and Linux version.
- Testing in more editors based on VS Code.
- Translations of the README.
