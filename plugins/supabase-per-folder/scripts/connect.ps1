# supabase-per-folder: connects ONE folder to ONE Supabase project in Claude Code.
# Read-only by default; -Mode write connects with write access from the start.
#
#   connect.ps1                                     asks for everything on screen
#   connect.ps1 -Folder <path> -Ref <ref> -NonInteractive
#   connect.ps1 -Folder <path> -Mode write -NonInteractive     same project, other mode
#   connect.ps1 -Folder <path> -Check               shows the status, changes nothing
#   connect.ps1 -UnlockWrite                        write access until you press ENTER
#
# This script never asks for, reads or stores a password or token. You sign in
# later, in the browser, from Claude Code itself (/mcp).
# Works with Windows PowerShell 5.1 and PowerShell 7.

param(
  [string]$Folder,
  [string]$Ref,
  [ValidateSet('read', 'write')][string]$Mode = 'read',
  [switch]$Replace,
  [switch]$Check,
  [switch]$UnlockWrite,
  [switch]$NonInteractive
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }

# Not called "supabase" on purpose: a personal connection with that name could
# be used instead of this one.
$ServerName = 'supabase-project'
$BaseUrl = 'https://mcp.supabase.com/mcp'
$NoBom = New-Object System.Text.UTF8Encoding $false
# SPF_HOME only exists so the tests never touch the real user profile.
$HomeDir = if ($env:SPF_HOME) { $env:SPF_HOME } else { [Environment]::GetFolderPath('UserProfile') }

# General Supabase connections that must not show up in this folder, because
# they would see a whole account instead of a single project.
# Do not deny the bare URL (https://mcp.supabase.com/mcp): Claude Code ignores
# everything after "?" for that entry and would block the right project too.
$DeniedServers = @(
  @{ key = 'serverName'; value = 'claude.ai Supabase' },
  @{ key = 'serverName'; value = 'plugin:supabase:supabase' },
  @{ key = 'serverUrl'; value = "$BaseUrl`?features=*" },
  @{ key = 'serverUrl'; value = "$BaseUrl`?read_only=*" }
)
# Tools that always ask before they run.
$AskRules = @(
  'execute_sql', 'apply_migration', 'deploy_edge_function', 'create_edge_function_secret',
  'create_branch', 'delete_branch', 'merge_branch', 'reset_branch', 'rebase_branch',
  'run_notebook', 'update_storage_config'
) | ForEach-Object { "mcp__${ServerName}__$_" }

function Stop-With([string]$message) { throw "STOP: $message" }

function Resolve-Ref([string]$text) {
  $t = "$text".Trim().Trim('"', "'")
  if ($t -match '^(sbp_|sb_secret_|sb_publishable_|eyJ)') {
    Stop-With 'that looks like a key or token, not a project ref. Do not paste keys here.'
  }
  if ($t -cmatch '^https://(?:www\.)?supabase\.com/dashboard/project/([a-z]{20})(?:[/?#].*)?$') { return $Matches[1] }
  if ($t -cmatch '^https://([a-z]{20})\.supabase\.co(?:[/?#].*)?$') { return $Matches[1] }
  if ($t -cmatch '^[a-z]{20}$') { return $t }
  Stop-With 'invalid ref. It has 20 lowercase letters. You can also paste the address of the project in the Supabase dashboard.'
}

function Resolve-Folder([string]$path) {
  if (-not $path) { Stop-With 'no folder was chosen.' }
  if (-not (Test-Path -LiteralPath $path -PathType Container)) { Stop-With "this folder does not exist: $path" }
  $full = (Get-Item -LiteralPath $path -Force).FullName.TrimEnd('\', '/')
  $root = [IO.Path]::GetPathRoot("$full/").TrimEnd('\', '/')
  if ($full -eq $root -or $full -eq $HomeDir.TrimEnd('\', '/')) {
    Stop-With 'choose the folder of a project, not a whole drive or your user folder.'
  }
  return $full
}

function Read-JsonFile([string]$file) {
  if (-not (Test-Path -LiteralPath $file)) { return [pscustomobject]@{} }
  $text = [IO.File]::ReadAllText($file)
  if (-not $text.Trim()) { return [pscustomobject]@{} }
  try { $o = $text | ConvertFrom-Json } catch { Stop-With "this file is not valid JSON and was not changed: $file" }
  if ($o -isnot [System.Management.Automation.PSCustomObject]) { Stop-With "this file has an unexpected format and was not changed: $file" }
  return $o
}

function Test-Property($o, [string]$name) { return ($null -ne $o) -and ($null -ne $o.PSObject.Properties[$name]) }

function Set-Property($o, [string]$name, $value) {
  if (Test-Property $o $name) { $o.$name = $value }
  else { $o.PSObject.Properties.Add((New-Object System.Management.Automation.PSNoteProperty $name, $value)) }
}

function Assert-Object($o, [string]$name, [string]$file) {
  if (-not (Test-Property $o $name)) { Set-Property $o $name ([pscustomobject]@{}) }
  if ($o.$name -isnot [System.Management.Automation.PSCustomObject]) { Stop-With "'$name' has an unexpected format in $file. Nothing was changed." }
}

function Assert-List($o, [string]$name, [string]$file) {
  if ((Test-Property $o $name) -and ($o.$name -isnot [array])) { Stop-With "'$name' has an unexpected format in $file. Nothing was changed." }
}

function ConvertTo-ReadableJson($o) {
  $text = $o | ConvertTo-Json -Depth 60
  # PowerShell 5.1 writes & < > ' as \u0026 and so on. Valid, but hard to read.
  foreach ($pair in @(@('0026', '&'), @('003c', '<'), @('003e', '>'), @('0027', "'"))) {
    $text = [regex]::Replace($text, '(?<!\\)((?:\\\\)*)\\u' + $pair[0], '$1' + $pair[1])
  }
  return $text + "`n"
}

function Backup-File([string]$file) {
  # Outside the project, so a backup never ends up in Git.
  $dir = Join-Path $HomeDir '.supabase-per-folder/backups'
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $name = '{0}-{1}-{2}' -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'), (Split-Path -Leaf $script:Target), (Split-Path -Leaf $file)
  $copy = Join-Path $dir $name
  [IO.File]::Copy($file, $copy, $false)
  return $copy
}

function Read-ServerUrl([string]$url) {
  $r = @{ ref = $null; readOnly = $false }
  if ($url -notmatch '^https://mcp\.supabase\.com(?::443)?/mcp/?(?:\?(.*))?$') { return $r }
  foreach ($p in "$($Matches[1])".Split('&')) {
    if ($p -cmatch '^project_ref=([a-z]{20})$') { $r.ref = $Matches[1] }
    if ($p -ceq 'read_only=true') { $r.readOnly = $true }
  }
  return $r
}

function Test-IsSupabase($config) {
  $text = $config | ConvertTo-Json -Depth 20 -Compress
  return $text -match 'mcp\.supabase\.com' -or $text -match 'mcp-server-supabase'
}

# Case-sensitive dictionaries: the Claude Code file can hold both "C:/x" and
# "c:/x" as keys, and ConvertFrom-Json in PowerShell 5.1 fails on that.
function Read-JsonDictionary([string]$file) {
  $text = [IO.File]::ReadAllText($file)
  if ($PSVersionTable.PSVersion.Major -ge 6) { return ($text | ConvertFrom-Json -AsHashtable) }
  Add-Type -AssemblyName System.Web.Extensions
  $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer
  $js.MaxJsonLength = [int]::MaxValue
  return $js.DeserializeObject($text)
}

# Looks for other Supabase connections in the folder's .mcp.json and in the
# personal Claude Code configuration. Reads only; returns names, never content.
function Find-OtherConnections([string]$path) {
  $r = @{ names = @(); failed = $false }
  $m = Read-JsonFile (Join-Path $path '.mcp.json')
  if (Test-Property $m 'mcpServers') {
    foreach ($p in $m.mcpServers.PSObject.Properties) {
      if ($p.Name -cne $ServerName -and (Test-IsSupabase $p.Value)) { $r.names += $p.Name }
    }
  }
  $file = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { $HomeDir }) '.claude.json'
  if (Test-Path -LiteralPath $file) {
    try {
      $c = Read-JsonDictionary $file
      $groups = @()
      if ($c.ContainsKey('mcpServers') -and $c['mcpServers']) { $groups += , $c['mcpServers'] }
      if ($c.ContainsKey('projects') -and $c['projects']) {
        $wanted = $path.Replace('\', '/').TrimEnd('/')
        foreach ($k in @($c['projects'].Keys)) {
          if ($k.Replace('\', '/').TrimEnd('/') -ne $wanted) { continue }
          $project = $c['projects'][$k]
          if ($project.ContainsKey('mcpServers') -and $project['mcpServers']) { $groups += , $project['mcpServers'] }
        }
      }
      foreach ($g in $groups) {
        foreach ($n in @($g.Keys)) {
          if ($n -cne $ServerName -and (Test-IsSupabase $g[$n])) { $r.names += $n }
        }
      }
    } catch { $r.failed = $true }
  }
  $r.names = @($r.names | Select-Object -Unique)
  return $r
}

function Select-ProjectFolder {
  try {
    Add-Type -AssemblyName System.Windows.Forms
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = 'Choose the project folder you open in your editor'
    $d.ShowNewFolderButton = $false
    if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $d.SelectedPath }
    return ''
  } catch { return (Read-Host 'Paste the path of the project folder').Trim('"') }
}

function Show-Status([string]$path) {
  $m = Read-JsonFile (Join-Path $path '.mcp.json')
  $s = Read-JsonFile (Join-Path $path '.claude/settings.local.json')
  Write-Output "Folder: $path"
  if (-not ((Test-Property $m 'mcpServers') -and (Test-Property $m.mcpServers $ServerName))) {
    Write-Output 'STATUS: this folder is not connected to a project yet.'
    return
  }
  $u = Read-ServerUrl "$($m.mcpServers.$ServerName.url)"
  $denied = @(if (Test-Property $s 'deniedMcpServers') { $s.deniedMcpServers | ForEach-Object { "$($_.serverName)$($_.serverUrl)" } })
  $others = Find-OtherConnections $path
  $loose = @($others.names | Where-Object { $denied -cnotcontains $_ })
  $missingDeny = @($DeniedServers | Where-Object { $denied -cnotcontains $_.value }).Count + $loose.Count
  $rules = @(if ((Test-Property $s 'permissions') -and (Test-Property $s.permissions 'ask')) { $s.permissions.ask })
  $missingAsk = @($AskRules | Where-Object { $rules -cnotcontains $_ }).Count
  Write-Output ('Project ref: ' + $(if ($u.ref) { $u.ref } else { 'NONE (this connection is not limited to one project)' }))
  Write-Output ('Mode: ' + $(if ($u.readOnly) { 'read-only' } else { 'WRITE ACCESS IS ON' }))
  Write-Output ('Other Supabase connections: ' + $(if ($missingDeny) { 'NOT BLOCKED' } else { 'blocked in this folder' }))
  Write-Output ('Ask before running SQL: ' + $(if ($missingAsk) { 'INCOMPLETE' } else { 'on' }))
  foreach ($n in $loose) { Write-Output "WARNING: the Supabase connection '$n' can still be used in this folder. Run Connect again to block it." }
  if ($others.failed) { Write-Output "WARNING: could not read your personal Claude Code configuration. Check in /mcp that '$ServerName' is the only Supabase connection." }
  $safe = $u.ref -and -not $missingDeny -and -not $missingAsk -and -not $others.failed
  if ($safe -and $u.readOnly) { Write-Output 'STATUS: OK' }
  elseif ($safe) { Write-Output 'STATUS: OK, WITH WRITE ACCESS ON' }
  else { Write-Output 'STATUS: NEEDS REVIEW' }
}

function Get-CurrentUrl([string]$path) {
  $m = Read-JsonFile (Join-Path $path '.mcp.json')
  if (-not ((Test-Property $m 'mcpServers') -and (Test-Property $m.mcpServers $ServerName))) { return '' }
  return "$($m.mcpServers.$ServerName.url)"
}

function Connect-Folder {
  $script:Target = Resolve-Folder $Folder
  if ($NonInteractive -and -not $Ref) {
    $Ref = (Read-ServerUrl (Get-CurrentUrl $script:Target)).ref
    if (-not $Ref) { Stop-With 'NOT-CONNECTED: this folder is not connected to a project yet, so a project ref is needed.' }
  }
  $finalRef = Resolve-Ref $Ref
  $mcpFile = Join-Path $script:Target '.mcp.json'
  $settingsFile = Join-Path (Join-Path $script:Target '.claude') 'settings.local.json'
  $url = "$BaseUrl`?project_ref=$finalRef&read_only=" + $(if ($Mode -eq 'write') { 'false' } else { 'true' })

  # 1. Read and validate everything before writing anything.
  $mcp = Read-JsonFile $mcpFile
  Assert-Object $mcp 'mcpServers' $mcpFile
  $settings = Read-JsonFile $settingsFile
  Assert-Object $settings 'permissions' $settingsFile
  Assert-List $settings 'deniedMcpServers' $settingsFile
  Assert-List $settings.permissions 'ask' $settingsFile

  $warnings = @()
  $others = Find-OtherConnections $script:Target
  $toDeny = @($DeniedServers) + @($others.names | ForEach-Object { @{ key = 'serverName'; value = $_ } })
  foreach ($n in $others.names) { $warnings += "'$n' is also a Supabase connection, so it is now blocked in this folder. It still works everywhere else." }
  if ((Test-Property $settings 'disabledMcpjsonServers') -and (@($settings.disabledMcpjsonServers) -ccontains $ServerName)) {
    $warnings += "'$ServerName' is turned off in .claude/settings.local.json (disabledMcpjsonServers). Turn it on again in /mcp."
  }

  if (Test-Property $mcp.mcpServers $ServerName) {
    $currentUrl = "$($mcp.mcpServers.$ServerName.url)"
    $u = Read-ServerUrl $currentUrl
    # Changing only the mode of the same project is what the person asked for.
    if ($currentUrl -cne $url -and $u.ref -cne $finalRef -and -not $Replace) {
      $what = if ($u.ref) { "project $($u.ref)" + $(if ($u.readOnly) { ' (read-only)' } else { ' (write)' }) } else { 'another Supabase setup' }
      if ($NonInteractive) { Stop-With "ALREADY-CONNECTED: this folder is connected to $what. Run again with -Replace to change it." }
      Write-Host "This folder is already connected to $what."
      if ((Read-Host 'Replace it? (y/n)') -notmatch '^[yY]') { Stop-With 'nothing was changed.' }
    }
  }

  # 2. Build the result.
  Set-Property $mcp.mcpServers $ServerName ([pscustomobject][ordered]@{ type = 'http'; url = $url })

  $deny = New-Object System.Collections.ArrayList
  if (Test-Property $settings 'deniedMcpServers') { foreach ($i in $settings.deniedMcpServers) { [void]$deny.Add($i) } }
  foreach ($d in $toDeny) {
    $found = $false
    foreach ($i in $deny) { if ((Test-Property $i $d.key) -and ($i.($d.key) -ceq $d.value)) { $found = $true } }
    if (-not $found) { $entry = [pscustomobject]@{}; Set-Property $entry $d.key $d.value; [void]$deny.Add($entry) }
  }
  Set-Property $settings 'deniedMcpServers' $deny.ToArray()

  $ask = New-Object System.Collections.ArrayList
  if (Test-Property $settings.permissions 'ask') { foreach ($i in $settings.permissions.ask) { [void]$ask.Add($i) } }
  foreach ($r in $AskRules) { if (-not $ask.Contains($r)) { [void]$ask.Add($r) } }
  Set-Property $settings.permissions 'ask' $ask.ToArray()

  $newMcp = ConvertTo-ReadableJson $mcp
  $newSettings = ConvertTo-ReadableJson $settings

  # 3. Check the generated text before replacing any file.
  $c1 = $newMcp | ConvertFrom-Json
  $c2 = $newSettings | ConvertFrom-Json
  $before = @($mcp.mcpServers.PSObject.Properties | ForEach-Object { $_.Name }) -join '|'
  $after = @($c1.mcpServers.PSObject.Properties | ForEach-Object { $_.Name }) -join '|'
  if ($c1.mcpServers.$ServerName.url -cne $url -or $before -cne $after -or
    $c2.deniedMcpServers -isnot [array] -or $c2.deniedMcpServers.Count -ne $deny.Count -or
    $c2.permissions.ask -isnot [array] -or $c2.permissions.ask.Count -ne $ask.Count) {
    Stop-With 'the new files did not pass the final check. Nothing was changed.'
  }

  # 4. Write the restrictions first, then the connection.
  $backups = @()
  foreach ($item in @(@($settingsFile, $newSettings), @($mcpFile, $newMcp))) {
    if ((Test-Path -LiteralPath $item[0]) -and ([IO.File]::ReadAllText($item[0]) -ceq $item[1])) { continue }
    if (Test-Path -LiteralPath $item[0]) { $backups += Backup-File $item[0] }
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $item[0]))
    [IO.File]::WriteAllText($item[0], $item[1], $NoBom)
  }

  Write-Output "CONNECTED: $script:Target"
  Show-Status $script:Target
  foreach ($w in $warnings) { Write-Output "WARNING: $w" }
  foreach ($b in $backups) { Write-Output "Backup of the previous file: $b" }
}

function Enable-TemporaryWrite {
  Write-Host ''
  Write-Host 'TURN ON WRITE ACCESS FOR A WHILE' -ForegroundColor Yellow
  Write-Host 'Use it on a test database, or after a backup. For production, prefer the SQL Editor.'
  Write-Host ''
  if (-not $script:Folder) { Write-Host '1) Choose the project folder in the window that opened.'; $script:Folder = Select-ProjectFolder }
  $script:Folder = Resolve-Folder $script:Folder
  $u = Read-ServerUrl (Get-CurrentUrl $script:Folder)
  if (-not $u.ref) { Stop-With 'this folder is not connected to a project yet. Run Connect.cmd first.' }
  if (-not $u.readOnly) { Stop-With 'write access is already on in this folder. To go back to read-only, run Connect.cmd.' }
  $script:Ref = $u.ref
  Write-Host "   Folder: $script:Folder"
  Write-Host "   Project ref: $script:Ref"
  Write-Host ''
  Write-Host 'Claude will be able to CREATE, CHANGE AND DELETE data in this database.' -ForegroundColor Yellow
  if ((Read-Host '2) Type WRITE to confirm') -cne 'WRITE') { Stop-With 'nothing was changed.' }
  $script:Replace = $true
  try {
    $script:Mode = 'write'
    Connect-Folder
    Write-Host ''
    Write-Host 'WRITE ACCESS IS ON. Keep this window open.' -ForegroundColor Yellow
    Write-Host '  - Start a new conversation with Claude, type /mcp and sign in again.'
    Write-Host '  - Read each permission request before you accept it.'
    Write-Host ''
    [void](Read-Host '3) When you are done, press ENTER to go back to read-only')
  } finally {
    # Runs on Ctrl+C too. Closing the window with X may skip it.
    $script:Mode = 'read'
    Connect-Folder
  }
  Write-Host ''
  Write-Host 'BACK TO READ-ONLY.' -ForegroundColor Green
  Write-Host 'Close the conversation you used for writing: it may stay connected until you do.'
}

try {
  if ($Check) {
    if (-not $Folder -and -not $NonInteractive) { $Folder = Select-ProjectFolder }
    Show-Status (Resolve-Folder $Folder)
    exit 0
  }
  if ($UnlockWrite) {
    if ($NonInteractive) { Stop-With 'temporary write access needs a person at the screen.' }
    Enable-TemporaryWrite
    exit 0
  }
  if (-not $NonInteractive) {
    Write-Host ''
    Write-Host 'CONNECT A FOLDER TO A SUPABASE PROJECT' -ForegroundColor Green
    if ($Mode -eq 'write') { Write-Host 'Mode: WRITE. Claude will be able to create, change and delete data in this database.' -ForegroundColor Yellow }
    else { Write-Host 'Mode: read-only.' }
    Write-Host 'You will not be asked for a password or token.'
    Write-Host ''
    if (-not $Folder) { Write-Host '1) Choose the project folder in the window that opened.'; $Folder = Select-ProjectFolder }
    $Folder = Resolve-Folder $Folder
    Write-Host "   Folder: $Folder"
    $currentRef = (Read-ServerUrl (Get-CurrentUrl $Folder)).ref
    if (-not $Ref -and $currentRef) {
      $Ref = Read-Host "2) Connected to project $currentRef. Press ENTER to keep it, or paste another ref"
      if (-not $Ref.Trim()) { $Ref = $currentRef; $Replace = $true }
    }
    if (-not $Ref) { $Ref = Read-Host '2) Paste the project ref, or the address of the project in the Supabase dashboard' }
    $Ref = Resolve-Ref $Ref
    if ($Mode -eq 'write' -and (Read-Host "3) Turn on write access for project $Ref? (y/n)") -notmatch '^[yY]') {
      Stop-With 'nothing was changed.'
    }
    Write-Host ''
  }
  Connect-Folder
  if (-not $NonInteractive) {
    Write-Host ''
    Write-Host 'NOW SIGN IN:' -ForegroundColor Green
    Write-Host '  1. In your browser, sign in to the Supabase account that owns this project.'
    Write-Host '  2. Open this folder in your editor and start a new conversation with Claude Code.'
    Write-Host "  3. Type /mcp, choose '$ServerName' and authenticate."
  }
  exit 0
} catch {
  $m = "$($_.Exception.Message)"
  if ($m -notlike 'STOP:*') { $m = "ERROR: $m" }
  if ($UnlockWrite) { $m += ' Run Check.cmd to see the current mode of this folder.' }
  if ($NonInteractive -or $Check) { Write-Output $m } else { Write-Host ''; Write-Host $m -ForegroundColor Yellow }
  exit 1
}
