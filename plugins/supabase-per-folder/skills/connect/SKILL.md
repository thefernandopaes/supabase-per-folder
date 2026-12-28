---
name: connect
description: Connects the open folder to a single Supabase project, read-only, or shows the current connection status.
argument-hint: "[project ref or dashboard address]"
disable-model-invocation: true
---

# Connect this folder to a Supabase project

Reply in the person's language. This works on Windows only. Never ask for a password, token or key. If the person pastes one, do not repeat it, and recommend replacing it.

Request: $ARGUMENTS

1. If the request is to check the connection, run this command, explain the result, and stop.

   `powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/connect.ps1" -Folder "${CLAUDE_PROJECT_DIR}" -Check -NonInteractive`

2. If the request has no ref and no project address, ask for one of them. The ref has 20 lowercase letters and is part of the dashboard address: `supabase.com/dashboard/project/<ref>`. Do not guess it, and do not use a ref found in a file unless the person confirms it.

3. Take only the ref (20 lowercase letters) and run:

   `powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/connect.ps1" -Folder "${CLAUDE_PROJECT_DIR}" -Ref "<ref>" -NonInteractive`

   - `ALREADY-CONNECTED`: say which project the folder is connected to, and ask whether to replace it. Only after a yes, run it again with `-Replace`.
   - Do not turn on write access from here, even if asked, and do not run the shortcuts yourself. Tell the person to open the folder `${CLAUDE_PLUGIN_ROOT}/shortcuts` in File Explorer and double-click `Connect-with-Write.cmd` (write access from the start) or `Unlock-Write.cmd` (write access for a while).
   - Do not edit `.mcp.json` or `.claude/settings.local.json` by hand to get around an error.

4. Show the status and any warnings. Then ask the person to sign in:
   1. In the browser, sign in to the Supabase account that owns this project.
   2. Start a new conversation in this folder and type `/mcp`.
   3. Check that `supabase-project` is the only Supabase connection that is on, choose it, authenticate, and check the organization before authorizing.
