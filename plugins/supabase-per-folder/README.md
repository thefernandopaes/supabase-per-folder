# supabase-per-folder

Connects each project folder to a single Supabase project in Claude Code, so several Supabase accounts never get mixed up. Read-only by default.

Unofficial. Not affiliated with, or endorsed by, Supabase or Anthropic. **Windows only for now.**

## Install

```text
/plugin install supabase-per-folder --marketplace thefernandopaes/supabase-per-folder
```

## Use it

Open your project folder in Claude Code and type:

```text
/supabase-per-folder:connect <project ref or dashboard address>
```

Then sign in to the Supabase account that owns the project, start a new conversation, type `/mcp`, choose `supabase-project` and authenticate. To see the current status, type `/supabase-per-folder:connect check`.

The command only runs when you type it. Claude does not start it on its own.

## What it changes

The command runs `scripts/connect.ps1`, a plain PowerShell script. It changes two files, both in the folder you have open:

| File | Change |
|---|---|
| `.mcp.json` | Adds the `supabase-project` connection: the official Supabase MCP server, limited to one project (`project_ref`) and read-only (`read_only=true`) |
| `.claude/settings.local.json` | Adds rules under `permissions.ask`, so SQL, migrations, branches and deploys always ask you first. Adds entries under `deniedMcpServers`, which block your other Supabase connections in this folder |

These rules only add limits. The script never adds an `allow` rule and never removes a rule you already had. It does not change your personal Claude Code settings.

Before it changes an existing file, it saves a copy in `%USERPROFILE%\.supabase-per-folder\backups`.

## What it reads

It reads your personal `.claude.json` to find the names of other Supabase connections, so it can block them in this folder. It never prints or copies what is inside that file.

## What it sends

Nothing. The script makes no network requests, downloads nothing, and never asks for a password or token. You sign in on Supabase's own page, from Claude Code. After that, Claude Code talks to `mcp.supabase.com`.

The script starts with `-ExecutionPolicy Bypass` because Windows blocks scripts by default. This applies to that one run only and does not change your Windows settings.

## Write access

The command never turns on write access. A person does it, by double-clicking a file in the plugin's `shortcuts` folder:

| File | What you get |
|---|---|
| `Connect-with-Write.cmd` | Write access from the start |
| `Unlock-Write.cmd` | Write access until you press Enter, then read-only again |
| `Connect.cmd` | Read-only |
| `Check.cmd` | The current status, nothing changes |

Even with write access on, Claude asks before it runs SQL.

## Limits

Read-only does not hide data: Claude can still read what is in the database. The full list of limits, and how to undo everything, is in the [main README](https://github.com/thefernandopaes/supabase-per-folder#know-the-limits).

## License

[MIT](LICENSE)
