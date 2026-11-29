# Renderr - ChatGPT desktop UI Automation helper (no installs; uses .NET UIAutomation).
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File uia.ps1 <command> [arg]
#   focus          focus the "Ask ChatGPT" composer
#   newchat        invoke the sidebar "New chat" button
#   state          one line: stop=<0|1> send=<0|1> attach=<n> images=<n> lastimg=<x,y,w,h>
#   dump [regex]   list named elements (debug)
param([string]$cmd = 'state', [string]$arg = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$AE = [Windows.Automation.AutomationElement]
$CT = [Windows.Automation.ControlType]

function Get-Win {
  $p = Get-Process -Name 'ChatGPT Classic' -ErrorAction SilentlyContinue
  if (-not $p) { return $null }
  foreach ($proc in $p) {
    $c = New-Object Windows.Automation.PropertyCondition($AE::ProcessIdProperty, $proc.Id)
    $w = $AE::RootElement.FindFirst('Children', $c)
    if ($w) { return $w }
  }
  return $null
}
function Find-All($w, $type) {
  $c = New-Object Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $type)
  # Chromium builds its tree lazily: the first query can come back nearly empty.
  for ($i = 0; $i -lt 3; $i++) {
    $r = $w.FindAll('Descendants', $c)
    if ($r.Count -gt 0) { return $r }
    Start-Sleep -Milliseconds 700
  }
  return $r
}

$w = Get-Win
if (-not $w) { 'NOWINDOW'; exit 2 }

switch ($cmd) {
  'focus' {
    $ed = Find-All $w $CT::Edit | Where-Object { $_.Current.Name -match 'Ask|ChatGPT|Message' } | Select-Object -Last 1
    if (-not $ed) { 'FAIL'; exit 1 }
    $ed.SetFocus(); 'OK'
  }
  'newchat' {
    $b = Find-All $w $CT::Button | Where-Object { $_.Current.Name -eq 'New chat' } | Select-Object -First 1
    if (-not $b) { 'FAIL'; exit 1 }
    $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); 'OK'
  }
  'state' {
    $btn = Find-All $w $CT::Button
    $names = $btn | ForEach-Object { $_.Current.Name }
    $stop = [int]([bool]($names | Where-Object { $_ -match '^Stop' }))
    $send = [int]([bool]($names | Where-Object { $_ -match '^Send' }))
    $attach = @($names | Where-Object { $_ -match '^Remove .+\.(png|jpe?g|webp)$' }).Count
    # Large images in the conversation pane (x > sidebar) = uploaded thumbnails + generated results.
    $imgs = @(Find-All $w $CT::Image | Where-Object {
        $r = $_.Current.BoundingRectangle; -not $r.IsEmpty -and $r.Width -ge 300 -and $r.Height -ge 200 })
    $last = ''
    if ($imgs.Count) { $r = $imgs[-1].Current.BoundingRectangle; $last = '{0},{1},{2},{3}' -f [int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height }
    "stop=$stop send=$send attach=$attach images=$($imgs.Count) lastimg=$last"
  }
  'clearattach' {
    $n = 0
    foreach ($i in 1..10) {
      $b = Find-All $w $CT::Button | Where-Object { $_.Current.Name -match '^Remove .+\.(png|jpe?g|webp)$' } | Select-Object -First 1
      if (-not $b) { break }
      $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); $n++; Start-Sleep -Milliseconds 300
    }
    "OK $n"
  }
  'copyimage' {
    # context menu of a generated image is open: invoke its "Copy image" item
    $mi = Find-All $AE::RootElement $CT::MenuItem | Where-Object { $_.Current.Name -match '^Copy image' } | Select-Object -First 1
    if (-not $mi) { $mi = Find-All $w $CT::MenuItem | Where-Object { $_.Current.Name -match '^Copy image' } | Select-Object -First 1 }
    if (-not $mi) { 'FAIL'; exit 1 }
    $mi.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); 'OK'
  }
  'dump' {
    $all = $w.FindAll('Descendants', [Windows.Automation.Condition]::TrueCondition)
    $all | Where-Object { $_.Current.Name -and ($arg -eq '' -or $_.Current.Name -match $arg -or $_.Current.ControlType.ProgrammaticName -match $arg) } |
      ForEach-Object { '{0} | {1} | {2}' -f $_.Current.ControlType.ProgrammaticName.Replace('ControlType.', ''), $_.Current.Name, $_.Current.BoundingRectangle }
  }
}
