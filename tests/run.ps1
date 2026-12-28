# Runs every test in temporary folders. No network, no account and no changes to
# your real profile: SPF_HOME points the script at a throwaway home folder.
#
#   powershell -ExecutionPolicy Bypass -File tests\run.ps1     (Windows PowerShell 5.1)
#   pwsh -File tests/run.ps1                                   (PowerShell 7)

$ErrorActionPreference = 'Stop'
$script:Passed = 0
$script:Failed = 0
$Repo = Split-Path -Parent $PSScriptRoot
$Script = Join-Path $Repo 'plugins/supabase-per-folder/scripts/connect.ps1'
$Shell = (Get-Process -Id $PID).Path
$Temp = Join-Path ([IO.Path]::GetTempPath()) ('spf-tests-' + [guid]::NewGuid().ToString('N'))
$RefA = 'abcdefghijklmnopqrst'
$RefB = 'tsrqponmlkjihgfedcba'

$env:SPF_HOME = Join-Path $Temp 'home'
$env:CLAUDE_CONFIG_DIR = $null
New-Item -ItemType Directory -Force -Path $env:SPF_HOME | Out-Null

function New-Folder([string]$name) {
  $p = Join-Path $Temp $name
  New-Item -ItemType Directory -Force -Path $p | Out-Null
  return $p
}
function Write-File([string]$path, [string]$text) {
  [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
  [IO.File]::WriteAllText($path, $text)
}
# Runs the script in its own process and returns its text plus the exit code.
function Invoke-Script([string[]]$Arguments, [string[]]$Answers) {
  $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Script) + $Arguments
  $out = if ($null -ne $Answers) { $Answers | & $Shell @all 2>&1 } else { & $Shell @all 2>&1 }
  return (($out | ForEach-Object { "$_" }) -join "`n") + "`n[exit $LASTEXITCODE]"
}
function Test-That([string]$name, [bool]$condition, [string]$output) {
  if ($condition) { $script:Passed++; Write-Host "ok    $name" }
  else { $script:Failed++; Write-Host "FAIL  $name" -ForegroundColor Red; if ($output) { Write-Host $output } }
}
function Get-Url([string]$folder) {
  $f = Join-Path $folder '.mcp.json'
  if (-not (Test-Path -LiteralPath $f)) { return '' }
  return ([IO.File]::ReadAllText($f) | ConvertFrom-Json).mcpServers.'supabase-project'.url
}
function Get-Settings([string]$folder) {
  return [IO.File]::ReadAllText((Join-Path $folder '.claude/settings.local.json')) | ConvertFrom-Json
}
function Test-Empty([string]$folder) { return @(Get-ChildItem -LiteralPath $folder -Force).Count -eq 0 }
$ReadA = "https://mcp.supabase.com/mcp?project_ref=$RefA&read_only=true"
$WriteA = "https://mcp.supabase.com/mcp?project_ref=$RefA&read_only=false"

try {
  Write-Host "PowerShell $($PSVersionTable.PSVersion)"

  # Connecting
  $a = New-Folder 'a & b (1)'
  $o = Invoke-Script @('-Folder', $a, '-Ref', $RefA, '-NonInteractive')
  Test-That 'connects a new folder, even with & and () in its name' ($o -match 'STATUS: OK\n' -and $o -match '\[exit 0\]') $o
  Test-That 'writes the exact read-only address' ((Get-Url $a) -ceq $ReadA)
  $before = [IO.File]::ReadAllText((Join-Path $a '.mcp.json')) + [IO.File]::ReadAllText((Join-Path $a '.claude/settings.local.json'))
  $o = Invoke-Script @('-Folder', $a, '-Ref', $RefA, '-NonInteractive')
  $after = [IO.File]::ReadAllText((Join-Path $a '.mcp.json')) + [IO.File]::ReadAllText((Join-Path $a '.claude/settings.local.json'))
  $backups = Join-Path $env:SPF_HOME '.supabase-per-folder/backups'
  Test-That 'running it twice changes nothing' ($before -ceq $after -and -not (Test-Path $backups)) $o
  $o = Invoke-Script @('-Folder', $a, '-Ref', $RefB, '-NonInteractive')
  Test-That 'refuses to switch projects silently' ($o -match "ALREADY-CONNECTED.*$RefA" -and $o -match '\[exit 1\]' -and (Get-Url $a) -ceq $ReadA) $o
  $o = Invoke-Script @('-Folder', $a, '-Ref', $RefB, '-Replace', '-NonInteractive')
  $saved = @(Get-ChildItem $backups | Where-Object { [IO.File]::ReadAllText($_.FullName) -match $RefA }).Count
  Test-That 'switches with -Replace and keeps a backup' ((Get-Url $a) -match $RefB -and $saved -ge 1) $o

  # Existing files
  $b = New-Folder 'b'
  $odd = 'it''s <a>&\u0026'
  Write-File (Join-Path $b '.mcp.json') ('{"mcpServers":{"other":{"command":"npx","args":["x"],"env":{"K":"it''s <a>&\\u0026"}},"sb2":{"type":"http","url":"https://mcp.supabase.com/mcp"}},"extra":[]}')
  Write-File (Join-Path $b '.claude/settings.local.json') '{"permissions":{"allow":["Bash(ls)"],"ask":["Bash(rm *)"]},"deniedMcpServers":[{"serverName":"x"}],"env":{"Z":"1"}}'
  $o = Invoke-Script @('-Folder', $b, '-Ref', "https://supabase.com/dashboard/project/$RefA/editor?x=1", '-NonInteractive')
  $m = [IO.File]::ReadAllText((Join-Path $b '.mcp.json')) | ConvertFrom-Json
  $s = Get-Settings $b
  Test-That 'accepts the dashboard address' ((Get-Url $b) -ceq $ReadA) $o
  Test-That 'keeps the servers that were there' ($m.mcpServers.other.env.K -ceq $odd -and $m.mcpServers.other.args[0] -ceq 'x' -and $m.mcpServers.sb2.url -and $m.extra -is [array])
  Test-That 'keeps the settings that were there' ($s.permissions.allow[0] -ceq 'Bash(ls)' -and $s.permissions.ask[0] -ceq 'Bash(rm *)' -and $s.deniedMcpServers[0].serverName -ceq 'x' -and $s.env.Z -ceq '1')
  Test-That 'warns about another Supabase connection' ($o -match "WARNING: 'sb2'") $o
  foreach ($bad in @('{broken', '[1]', '{"mcpServers":[]}')) {
    $c = New-Folder ('bad-' + [guid]::NewGuid().ToString('N'))
    Write-File (Join-Path $c '.mcp.json') $bad
    $o = Invoke-Script @('-Folder', $c, '-Ref', $RefA, '-NonInteractive')
    Test-That "leaves an odd file alone: $bad" ($o -match 'STOP:' -and [IO.File]::ReadAllText((Join-Path $c '.mcp.json')) -ceq $bad -and -not (Test-Path (Join-Path $c '.claude'))) $o
  }

  # Input checks
  $d = New-Folder 'd'
  foreach ($bad in @('sbp_abc', 'eyJhbGci', 'ABCDEFGHIJKLMNOPQRST', 'abc', "$RefA&read_only=false", "https://evil.example/project/$RefA")) {
    $o = Invoke-Script @('-Folder', $d, '-Ref', $bad, '-NonInteractive')
    Test-That "refuses a bad ref: $bad" ($o -match 'STOP:' -and $o -match '\[exit 1\]' -and (Test-Empty $d)) $o
  }
  foreach ($bad in @($env:SPF_HOME, [IO.Path]::GetPathRoot($Temp), (Join-Path $Temp 'missing'))) {
    $o = Invoke-Script @('-Folder', $bad, '-Ref', $RefA, '-NonInteractive')
    Test-That 'refuses the home folder, a drive or a missing folder' ($o -match 'STOP:') $o
  }

  # Other connections in the personal configuration
  $e = New-Folder 'e'
  $key = $e.Replace('\', '/')
  $config = Join-Path $env:SPF_HOME '.claude.json'
  $sb = '{"type":"http","url":"https://mcp.supabase.com/mcp"}'
  $json = '{"mcpServers":{"general":' + $sb + ',"old":{"command":"npx","args":["-y","@supabase/mcp-server-supabase","--access-token","FAKE-SECRET"]},"notion":{"type":"http","url":"https://mcp.notion.com/mcp"}},"projects":{"' + $key + '":{"mcpServers":{"local":' + $sb + '}},"' + $key.ToUpper() + '/OTHER":{"mcpServers":{"elsewhere":' + $sb + '}}}}'
  Write-File $config $json
  $o = Invoke-Script @('-Folder', $e, '-Ref', $RefA, '-NonInteractive')
  $names = @((Get-Settings $e).deniedMcpServers | ForEach-Object { $_.serverName } | Where-Object { $_ } | Sort-Object) -join ','
  Test-That 'blocks only the Supabase connections' ($names -ceq 'claude.ai Supabase,general,local,old,plugin:supabase:supabase' -and $o -match 'STATUS: OK\n') "$names`n$o"
  $everything = $o + [IO.File]::ReadAllText((Join-Path $e '.mcp.json')) + [IO.File]::ReadAllText((Join-Path $e '.claude/settings.local.json'))
  Test-That 'never prints or copies a secret, never edits the personal file' ($everything -notmatch 'FAKE-SECRET' -and [IO.File]::ReadAllText($config) -ceq $json)
  Write-File $config $json.Replace('"general":', '"newer":')
  $o = Invoke-Script @('-Folder', $e, '-Check', '-NonInteractive')
  Test-That 'check finds a connection added later' ($o -match "'newer'" -and $o -match 'NEEDS REVIEW') $o
  Write-File $config '{broken'
  $o = Invoke-Script @('-Folder', $e, '-Check', '-NonInteractive')
  Test-That 'an unreadable personal file becomes a warning' ($o -match 'could not read' -and $o -match 'NEEDS REVIEW') $o
  Remove-Item -LiteralPath $config -Force

  # Write access
  $w = New-Folder 'w'
  $o = Invoke-Script @('-Folder', $w, '-Mode', 'write') @($RefA, 'n')
  Test-That 'connect with write: "n" cancels' ($o -match 'nothing was changed' -and (Test-Empty $w)) $o
  $o = Invoke-Script @('-Folder', $w, '-Mode', 'write') @($RefA, 'y')
  $asks = (Get-Settings $w).permissions.ask -ccontains 'mcp__supabase-project__execute_sql'
  Test-That 'connect with write: "y" turns it on and SQL still asks' ((Get-Url $w) -ceq $WriteA -and $o -match 'OK, WITH WRITE ACCESS ON' -and $asks) $o
  $o = Invoke-Script @('-Folder', $w, '-UnlockWrite') @('WRITE', '')
  Test-That 'unlock leaves a folder that already has write access alone' ($o -match 'already on' -and (Get-Url $w) -ceq $WriteA) $o
  $o = Invoke-Script @('-Folder', $w) @('')
  Test-That 'connect + ENTER keeps the project and goes back to read-only' ((Get-Url $w) -ceq $ReadA -and $o -match 'STATUS: OK\n') $o
  $o = Invoke-Script @('-Folder', $w, '-UnlockWrite') @('write')
  Test-That 'unlock needs the exact word' ($o -match 'nothing was changed' -and (Get-Url $w) -ceq $ReadA) $o
  $o = Invoke-Script @('-Folder', $w, '-UnlockWrite', '-NonInteractive')
  Test-That 'unlock refuses to run without a person' ($o -match 'STOP:' -and (Get-Url $w) -ceq $ReadA) $o
  $o = Invoke-Script @('-Folder', $w, '-UnlockWrite') @('WRITE', '')
  Test-That 'unlock turns write on, then off again' ($o -match 'WITH WRITE ACCESS ON' -and $o -match 'BACK TO READ-ONLY' -and (Get-Url $w) -ceq $ReadA) $o
  $n = New-Folder 'n'
  $o = Invoke-Script @('-Folder', $n, '-UnlockWrite') @('WRITE', '')
  Test-That 'unlock needs a connected folder' ($o -match 'not connected' -and (Test-Empty $n)) $o
  # Commands typed in the chat (no questions on screen)
  $h = New-Folder 'h'
  $o = Invoke-Script @('-Folder', $h, '-Mode', 'write', '-NonInteractive')
  Test-That 'chat: "write" needs a connected folder' ($o -match 'NOT-CONNECTED' -and (Test-Empty $h)) $o
  $o = Invoke-Script @('-Folder', $h, '-Ref', $RefA, '-Mode', 'write', '-NonInteractive')
  Test-That 'chat: a ref plus "write" connects with write access' ((Get-Url $h) -ceq $WriteA -and $o -match 'WITH WRITE ACCESS ON') $o
  $o = Invoke-Script @('-Folder', $h, '-Mode', 'read', '-NonInteractive')
  Test-That 'chat: "read" goes back to read-only on the same project' ((Get-Url $h) -ceq $ReadA -and $o -match 'STATUS: OK\n') $o
  $o = Invoke-Script @('-Folder', $h, '-Mode', 'write', '-NonInteractive')
  Test-That 'chat: "write" keeps the same project' ((Get-Url $h) -ceq $WriteA) $o
  $o = Invoke-Script @('-Folder', $h, '-Ref', $RefB, '-Mode', 'write', '-NonInteractive')
  Test-That 'chat: "write" never switches projects silently' ($o -match 'ALREADY-CONNECTED' -and (Get-Url $h) -ceq $WriteA) $o

  # Shortcuts
  foreach ($name in @('Connect', 'Connect-with-Write', 'Unlock-Write', 'Check')) {
    $outer = [IO.File]::ReadAllText((Join-Path $Repo "$name.cmd"))
    $inner = Join-Path $Repo "plugins/supabase-per-folder/shortcuts/$name.cmd"
    Test-That "shortcut points to the right place: $name" ($outer.Contains("shortcuts\$name.cmd") -and (Test-Path $inner) -and [IO.File]::ReadAllText($inner).Contains('..\scripts\connect.ps1'))
  }
  if ($env:OS -eq 'Windows_NT') {
    $k = New-Folder 'shortcut test'
    $run = { param($file, $rest) (('' | & cmd.exe /d /c $file @rest 2>&1 | ForEach-Object { "$_" }) -join "`n") }
    $o = & $run (Join-Path $Repo 'Connect.cmd') @('-Folder', $k, '-Ref', $RefA, '-NonInteractive')
    Test-That 'Connect.cmd really connects a folder' ((Get-Url $k) -ceq $ReadA -and $o -match 'STATUS: OK') $o
    $o = & $run (Join-Path $Repo 'Check.cmd') @('-Folder', $k, '-NonInteractive')
    Test-That 'Check.cmd really shows the status' ($o -match "Project ref: $RefA" -and $o -match 'STATUS: OK') $o
    $o = & $run (Join-Path $Repo 'Connect-with-Write.cmd') @('-Folder', $k, '-Ref', $RefA, '-Replace', '-NonInteractive')
    Test-That 'Connect-with-Write.cmd really turns write on' ((Get-Url $k) -ceq $WriteA) $o
  }
} finally {
  Remove-Item -LiteralPath $Temp -Recurse -Force -ErrorAction SilentlyContinue
  $env:SPF_HOME = $null
}

Write-Host ''
Write-Host "$script:Passed passed, $script:Failed failed"
if ($script:Failed) { exit 1 }
exit 0
