$ErrorActionPreference = 'Stop'
$healthRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$healthHost = Join-Path $healthRoot '.cache/health-host-check'
New-Item -ItemType Directory -Path $healthHost -Force | Out-Null

foreach ($healthConfig in @('build-profile.json5', 'hvigorfile.ts', 'local.properties', 'oh-package.json5',
    'oh-package-lock.json5', 'code-linter.json5')) {
  $healthConfigSource = Join-Path $healthRoot $healthConfig
  if (Test-Path -LiteralPath $healthConfigSource) {
    Copy-Item -LiteralPath $healthConfigSource -Destination $healthHost -Force
  }
}
foreach ($healthDir in @('AppScope', 'hvigor', '.sign', 'entry/src', 'entry/libs')) {
  $healthSource = Join-Path $healthRoot $healthDir
  $healthTarget = Join-Path $healthHost $healthDir
  if (Test-Path -LiteralPath $healthSource) {
    & robocopy $healthSource $healthTarget /E /XJ /R:1 /W:1 /NJH /NJS /NFL /NDL /NP
    if ($LASTEXITCODE -ge 8) { throw "Unable to copy $healthDir" }
  }
}
foreach ($healthConfig in @('build-profile.json5', 'hvigorfile.ts', 'obfuscation-rules.txt', 'oh-package.json5',
    'oh-package-lock.json5')) {
  $healthSource = Join-Path $healthRoot ('entry/' + $healthConfig)
  Copy-Item -LiteralPath $healthSource -Destination (Join-Path $healthHost 'entry') -Force
}
$healthEntry = Join-Path $healthHost 'entry/src/main/ets/pages/Index.ets'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'health-device-check/Index.ets') -Destination $healthEntry -Force
Write-Output "Prepared emulator test project at $healthHost"
