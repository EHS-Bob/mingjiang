# build-pwa.ps1
# Generates the installable PWA page from the single source file.
#
# Source of truth : 课后时序\课后时序.html      (single-file app, used daily)
# Output          : ..\index.html              (repo root, served by GitHub Pages)
#
# Usage:  pwsh -File .\课后时序\build-pwa.ps1   (run from the repo root, or anywhere)
#
# Rules:
#   - Never edit the root index.html by hand; edit the source, then run this script.
#   - The script is idempotent: running it twice gives the same output.
#   - Keep index.html at the repo root: GitHub Pages publishes root (or /docs) only.

param(
    [string]$SourcePath = (Join-Path $PSScriptRoot '课后时序.html'),
    [string]$OutPath    = (Join-Path (Split-Path $PSScriptRoot -Parent) 'index.html'),
    [switch]$ForceOverwrite
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $SourcePath)) { throw "source not found: $SourcePath" }

# ── 防误覆盖保护（2026-12-28 加）─────────────────────────────────────────
# 背景：v5 演武场、虚拟摇杆等改动是直接改在根 index.html 上的，
# 课后时序.html 已落后（停在 2026-11-30，没有演武场）。
# 这时若直接跑本脚本，会用旧源覆盖 index.html，把演武场整块抹掉。
# 因此：源文件比 index.html 旧时，默认拒绝执行。
# 确认要用旧源覆盖，请显式加 -ForceOverwrite。
if (-not $ForceOverwrite -and (Test-Path -LiteralPath $OutPath)) {
    $srcTime = (Get-Item -LiteralPath $SourcePath).LastWriteTime
    $outTime = (Get-Item -LiteralPath $OutPath).LastWriteTime
    if ($srcTime -lt $outTime) {
        throw ("拒绝执行：源文件比 index.html 旧。`n" +
               "  源    : {0}  ({1})`n" +
               "  index : {2}  ({3})`n" +
               "说明：近期的改动是直接改在 index.html 上的，直接构建会把新功能覆盖掉。`n" +
               "做法：先把 index.html 的改动合并回源文件；确实要用旧源覆盖，加 -ForceOverwrite。") -f `
               $SourcePath, $srcTime, $OutPath, $outTime
    }
}

$s = [IO.File]::ReadAllText($SourcePath, [Text.Encoding]::UTF8)

# 1) theme-color + manifest + apple touch icon
$themeOld = '<meta name="theme-color" content="#f0f2ef">'
$headNew  = '<meta name="theme-color" content="#101613">' + "`n" +
            '<link rel="manifest" href="./manifest.webmanifest">' + "`n" +
            '<link rel="apple-touch-icon" href="./icon-180.png">'

if ($s.Contains($headNew)) {
    Write-Host 'head: already injected, skip'
} elseif ($s.Contains($themeOld)) {
    $s = $s.Replace($themeOld, $headNew)
    Write-Host 'head: injected manifest + theme-color'
} else {
    throw 'head: theme-color anchor not found; source layout changed'
}

# 2) service worker registration (https / localhost only, skipped on file://)
$swBlock = @'
<script>
/* Installable build: register the Service Worker.
   Enable only on https or localhost; file:// has no service worker support. */
if ('serviceWorker' in navigator && (location.protocol === 'https:' || location.hostname === 'localhost' || location.hostname === '127.0.0.1')) {
  window.addEventListener('load', function () {
    navigator.serviceWorker.register('./sw.js').then(function (reg) {
      function watch(worker) {
        if (!worker) return;
        worker.addEventListener('statechange', function () {
          if (worker.state === 'installed' && navigator.serviceWorker.controller) {
            window.dispatchEvent(new CustomEvent('mj-newversion'));
          }
        });
      }
      if (reg.waiting && navigator.serviceWorker.controller) {
        window.dispatchEvent(new CustomEvent('mj-newversion'));
      }
      reg.addEventListener('updatefound', function () { watch(reg.installing); });
      watch(reg.installing);
      reg.update().catch(function () {});
    }).catch(function () {});
  });
}
</script>
'@

if ($s.Contains("serviceWorker.register('./sw.js')")) {
    Write-Host 'sw: already injected, skip'
} else {
    if (-not $s.Contains('</body>')) { throw 'sw: </body> not found' }
    $s = $s.Replace("</body>", ($swBlock + "`n</body>"))
    Write-Host 'sw: injected registration block'
}

# 3) write without BOM
$enc = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($OutPath, $s, $enc)

$inLen  = (Get-Item -LiteralPath $SourcePath).Length
$outLen = (Get-Item -LiteralPath $OutPath).Length
Write-Host ("source  {0}  {1:N0} bytes" -f $SourcePath, $inLen)
Write-Host ("output  {0}  {1:N0} bytes" -f $OutPath, $outLen)
