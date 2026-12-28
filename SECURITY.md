# Security

## Report a vulnerability

Please report it in private: on the GitHub page of this repository, open **Security** and choose **Report a vulnerability**. Do not open a public issue. Do not include real tokens or customer data.

## What this tool touches

| It does | It never does |
|---|---|
| Writes `.mcp.json` and `.claude/settings.local.json` in the folder you choose | Asks for, prints or stores a password or token |
| Reads your personal `.claude.json` to find the names of other Supabase connections | Changes that file, or prints what is inside it |
| Keeps backups in `%USERPROFILE%\.supabase-per-folder\backups` | Sends anything over the network |

Backups are copies of your own files. If your old `.mcp.json` had a token in it, so does the backup.
