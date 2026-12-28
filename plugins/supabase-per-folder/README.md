# supabase-per-folder

Connects each project folder to a single Supabase project in Claude Code, so several Supabase accounts never get mixed up. Read-only by default.

Unofficial. Not affiliated with, or endorsed by, Supabase or Anthropic. **Windows only for now.**

## Install

```text
/plugin install supabase-per-folder --marketplace thefernandopaes/supabase-per-folder
```

## Use it

Open your project folder in Claude Code and type one of these:

| Type | What you get |
|---|---|
| `/supabase-per-folder:connect <address or ref>` | Read-only |
| `/supabase-per-folder:connect <address or ref> write` | Write access from the start |
| `/supabase-per-folder:connect write` | Write access for the project this folder already uses |
| `/supabase-per-folder:connect read` | Back to read-only |
| `/supabase-per-folder:connect check` | The current status, nothing changes |

Then sign in to the Supabase account that owns the project, start a new conversation, type `/mcp`, choose `supabase-project` and authenticate.

The command only runs when you type it. Claude does not start it on its own, and it turns on write access only when you type the word `write`. Even then, Claude asks before it runs SQL.

## What it changes

The command runs `scripts/connect.ps1`, a plain PowerShell script. It changes two files, both in the folder you have open:

| File | Change |
|---|---|
| `.mcp.json` | Adds the `supabase-project` connection: the official Supabase MCP server, limited to one project (`project_ref`) and read-only (`read_only=true`) unless you typed `write` |
| `.claude/settings.local.json` | Adds rules under `permissions.ask`, so SQL, migrations, branches and deploys always ask you first. Adds entries under `deniedMcpServers`, which block your other Supabase connections in this folder |

These rules only add limits. The script never adds an `allow` rule and never removes a rule you already had. It does not change your personal Claude Code settings.

Before it changes an existing file, it saves a copy in `%USERPROFILE%\.supabase-per-folder\backups`.

## What it reads

It reads your personal `.claude.json` to find the names of other Supabase connections, so it can block them in this folder. It never prints or copies what is inside that file.

## What it sends

Nothing. The script makes no network requests, downloads nothing, and never asks for a password or token. You sign in on Supabase's own page, from Claude Code. After that, Claude Code talks to `mcp.supabase.com`.

The script starts with `-ExecutionPolicy Bypass` because Windows blocks scripts by default. This applies to that one run only and does not change your Windows settings.

## Shortcuts

The `shortcuts` folder has four `.cmd` files that do the same with a double-click: `Connect.cmd`, `Connect-with-Write.cmd`, `Unlock-Write.cmd` and `Check.cmd`. You do not need them to use the command.

## Limits

Read-only does not hide data: Claude can still read what is in the database. The full list of limits, and how to undo everything, is in the [main README](https://github.com/thefernandopaes/supabase-per-folder#know-the-limits).

## License

[MIT](LICENSE)
