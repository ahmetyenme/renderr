# Checks a Renderr export folder: every *-id.png pixel should be a known ID colour
# (material, background or default face). Prints per-scene unknown-pixel share and
# the pixel share of each material.
# Usage: powershell -ExecutionPolicy Bypass -File check-idmap.ps1 <export folder> [tolerance]
param([Parameter(Mandatory)][string]$dir, [int]$tol = 6)
Add-Type -AssemblyName System.Drawing
$json = Get-Content (Join-Path $dir 'renderr-export.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$known = @{}
function Add-Known($hex, $name) { $known[[Convert]::ToInt32($hex.TrimStart('#'), 16)] = $name }
Add-Known $json.background '(background)'
Add-Known $json.defaultFace '(default)'
foreach ($m in $json.materials) { Add-Known $m.idColor $m.name }
$keys = @($known.Keys)
$ok = $true
foreach ($s in $json.scenes) {
  $bmp = [Drawing.Bitmap]::FromFile((Join-Path $dir $s.idImage))
  $rect = New-Object Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height
  $bd = $bmp.LockBits($rect, 'ReadOnly', [Drawing.Imaging.PixelFormat]::Format32bppRgb)
  $n = $bd.Stride * $bmp.Height
  $buf = New-Object byte[] $n
  [Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $buf, 0, $n)
  $bmp.UnlockBits($bd); $bmp.Dispose()
  $count = @{}; $cache = @{}; $unknown = 0; $total = $n / 4
  for ($i = 0; $i -lt $n; $i += 4) {
    $c = ([int]$buf[$i + 2] -shl 16) -bor ([int]$buf[$i + 1] -shl 8) -bor [int]$buf[$i]
    if (-not $cache.ContainsKey($c)) {
      $hit = $null
      if ($known.ContainsKey($c)) { $hit = $known[$c] } else {
        $r = $c -shr 16; $g = ($c -shr 8) -band 255; $b = $c -band 255
        foreach ($k in $keys) {
          if ([Math]::Abs(($k -shr 16) - $r) -le $tol -and [Math]::Abs((($k -shr 8) -band 255) - $g) -le $tol -and [Math]::Abs(($k -band 255) - $b) -le $tol) { $hit = $known[$k]; break }
        }
      }
      $cache[$c] = $hit
    }
    $h = $cache[$c]
    if ($h) { $count[$h] = 1 + $count[$h] } else { $unknown++ }
  }
  $pct = [Math]::Round(100.0 * $unknown / $total, 2)
  # SketchUp's GPU smoothing still blends 1-2% of pixels on material borders even with
  # antialias off; those are expected. More than 3% means something else is drawn.
  if ($pct -ge 3) { $ok = $false }
  "{0,2} {1}: unknown {2}%  ({3} distinct colours)" -f $s.index, $s.name, $pct, $cache.Count
  $count.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 12 |
    ForEach-Object { "     {0,6:N1}%  {1}" -f (100.0 * $_.Value / $total), $_.Key }
}
if ($ok) { 'RESULT: OK (<3% unknown = border blends only)' } else { 'RESULT: CHECK (>=3% unknown somewhere)' }
