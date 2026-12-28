<p align="center">
  <img src="docs/hero.png" alt="Three project folders, each holding its own database. One folder, one Supabase project." width="100%">
</p>

# supabase-per-folder

[![Tests](https://github.com/thefernandopaes/supabase-per-folder/actions/workflows/test.yml/badge.svg)](https://github.com/thefernandopaes/supabase-per-folder/actions/workflows/test.yml) [![License: MIT](https://img.shields.io/badge/license-MIT-3E62E0)](LICENSE)

**Several Supabase accounts in Claude Code, without mixing them up.** Each project folder connects to one Supabase project, read-only until you say otherwise.

Installs as a Claude Code plugin. No server to host, no tokens to create or paste.

> Unofficial. Not affiliated with, or endorsed by, Supabase or Anthropic. Windows only for now.

## Why

You have a client on one Supabase account, a side project on another and your day job on a third. The usual Supabase connection signs in to one organization at a time, so you keep signing out and in, and Claude can see every project in that organization.

With this tool, you open a folder and Claude sees that folder's project. Open another folder, and it sees the other one. Both stay signed in.

## Install

You need Windows and [Claude Code](https://code.claude.com/docs/en/overview).

**In VS Code, Antigravity or another editor based on VS Code**

1. In the Claude Code chat, type `/plugins`.
2. Open **Marketplaces** and add `thefernandopaes/supabase-per-folder`.
3. Go back to **Plugins**, search for `supabase-per-folder` and select **Install**.
4. Choose **Install for you**, so it works in every folder.

**In the terminal**, start `claude` and type:

```text
/plugin install supabase-per-folder --marketplace thefernandopaes/supabase-per-folder
```

## Connect a folder

1. Open your project folder and type this in the chat, with the address of the project from the Supabase dashboard:

   ```text
   /supabase-per-folder:connect https://supabase.com/dashboard/project/<your-ref>
   ```

2. In your browser, sign in to the Supabase account that owns the project.
3. Start a new conversation in the same folder and type `/mcp`.
4. Choose `supabase-project` and authenticate. Check the organization before you authorize.

Repeat in the next folder.

**Signing in to the wrong account?** Copy the sign-in address into a browser profile where the right account is signed in. One browser profile per account works well.

## Commands

| Type | What you get |
|---|---|
| `/supabase-per-folder:connect <address>` | Read-only. Good for production and customer data |
| `/supabase-per-folder:connect <address> write` | Write access from the start. Good for projects you are building |
| `/supabase-per-folder:connect write` | Write access for the project this folder already uses |
| `/supabase-per-folder:connect read` | Back to read-only |
| `/supabase-per-folder:connect check` | The current status, nothing changes |

These commands only run when you type them. In every mode, Claude asks before it runs SQL or applies a migration.

Read-only and write are two different connections for Claude Code, so each one needs its own sign-in.

## Can I trust this?

You do not have to take my word for it. The code is short enough to read.

- **What runs.** The command runs one PowerShell script on your computer: [connect.ps1](plugins/supabase-per-folder/scripts/connect.ps1), about 400 lines of plain text. Nothing is compiled or hidden, and it installs nothing else.
- **What it changes.** Two files in the folder you have open: `.mcp.json` and `.claude/settings.local.json`. It backs them up first.
- **What it reads.** The names of the Supabase connections in your personal Claude Code configuration, so it can block them in this folder. It never prints or copies what is in that file.
- **What it sends.** Nothing. The script makes no network requests.
- **What it asks for.** Never a password or token. You sign in on Supabase's own page.
- **What it cannot loosen.** It only adds rules that ask or block. It never adds an `allow` rule.
- **How it is tested.** [On every change](https://github.com/thefernandopaes/supabase-per-folder/actions), on Windows, in public. You can [run the tests](CONTRIBUTING.md) yourself.

You may notice `-ExecutionPolicy Bypass` in the command. Windows blocks scripts by default, and this allows that one run. It does not change your Windows settings.

## See that it works

Ask Claude in a connected folder:

```text
Use only the supabase-project tools and do not work around errors.
1) Show the project URL.
2) List the tables in the public schema, names only.
3) Can you list all my Supabase projects?
4) Run with execute_sql: begin; create table public.write_test (id int); rollback;
```

In read-only mode, 1 and 2 show this project, 3 is not possible, and 4 fails with `cannot execute CREATE TABLE in a read-only transaction`.

## How it works

It uses the [official Supabase MCP server](https://supabase.com/docs/guides/getting-started/mcp). This goes in the `.mcp.json` of your folder:

```json
{
  "mcpServers": {
    "supabase-project": {
      "type": "http",
      "url": "https://mcp.supabase.com/mcp?project_ref=<your-ref>&read_only=true"
    }
  }
}
```

- `project_ref` limits the connection to one project and turns off the account tools.
- `read_only=true` runs SQL as a read-only Postgres user.
- Claude Code keeps one sign-in per address. A different `project_ref` is a different address, so two accounts can stay signed in side by side.

The tool also edits `.claude/settings.local.json` in that folder. It blocks the other Supabase connections it finds, and makes SQL, migrations and deploys ask first.

Your existing servers and settings stay as they are. Before it changes a file, it saves a copy in `%USERPROFILE%\.supabase-per-folder\backups`.

You could do all of this by hand. The plugin does it the same way every time, checks the result, and tells you when something is off.

## Creating tables

For a live database, let Claude write the file and run it yourself:

1. Ask Claude to create the migration in `supabase/migrations`.
2. Review it, then run it in the Supabase SQL Editor.
3. Ask Claude to check the result.

For a test database, type `/supabase-per-folder:connect write` and let Claude apply it.

## Without the plugin

Prefer to do it by hand? Copy the JSON above into the `.mcp.json` of your folder, with your own ref. That is the core of it.

You can also use double-click shortcuts. Get the source code from the [latest release](https://github.com/thefernandopaes/supabase-per-folder/releases/latest), extract it, and use:

| Double-click | What you get |
|---|---|
| `Connect.cmd` | Read-only |
| `Connect-with-Write.cmd` | Write access from the start |
| `Unlock-Write.cmd` | Write access until you press Enter, then read-only again |
| `Check.cmd` | The current status, nothing changes |

Windows may warn you about downloaded files. They are plain text, so open them in Notepad before you run them.

## Know the limits

- **Read-only does not hide data.** Claude can still read what is in the database. For customer data, use a test database.
- **Other connections are blocked by name.** If you add a new one later, connect the folder again. In `/mcp`, `supabase-project` should be the only Supabase connection that is on.
- **That block is tested, not guaranteed.** It worked in Claude Code 2.1.358, but the Claude Code docs describe this rule for user and managed settings, not for a folder. The limit to one project does not depend on it: Supabase applies that one.
- **It covers Claude Code only.** The Claude app and other agents in your editor have their own connections.
- **`Unlock-Write.cmd` needs its window.** If you close it with the X, write access may stay on. Check the status to be sure.
- **`.mcp.json` contains your project ref.** It is not a password, but decide if you want it in Git. Keep `.claude/settings.local.json` out.
- **Mind the rules on accounts.** The [Supabase Acceptable Use Policy](https://supabase.com/aup) does not allow one person to keep an excessive number of accounts without permission. This tool is for keeping accounts you already have apart.

## Undo

Remove `supabase-project` from `.mcp.json`. In `.claude/settings.local.json`, remove what was added under `deniedMcpServers` and `permissions.ask`. To end the access, sign out of the connection in `/mcp`.

## Something else you may want

If you need several accounts in the *same* conversation, look at [supabase-multi](https://github.com/khalilmahcene/supabase-multi). This project does the opposite: one conversation, one project.

## Contributing

Forks, issues and pull requests are welcome. A macOS and Linux version is the most wanted one. See [CONTRIBUTING.md](CONTRIBUTING.md).

If this saved you from running SQL in the wrong database, a star helps other people find it.

## License

[MIT](LICENSE). Use it, change it, sell it, fork it. Just keep the license notice.
