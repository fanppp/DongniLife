$ErrorActionPreference = 'Stop'
$piRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$piHost = Join-Path $piRoot '.cache/pi-host-check'
if (-not (Test-Path -LiteralPath (Join-Path $piHost 'oh-package.json5'))) {
  & devecocli create --app-name PiHostCheck --project-path $piHost --bundle-name com.dongni.pi.hostcheck --api-level 26
  if ($LASTEXITCODE -ne 0) { throw 'Unable to scaffold isolated device host' }
}
$piTarget = Join-Path $piHost 'entry/src/main/ets/intelligence'
New-Item -ItemType Directory -Force $piTarget,(Join-Path $piHost 'entry/libs'),(Join-Path $piHost 'entry/src/main/ets/utils') | Out-Null
foreach ($piFile in @('IntelligenceSession.ets','IntelligenceMemory.ets','IntelligenceRecommendations.ets','IntelligenceEventPump.ets','HarmonySqlDatabase.ts','HarmonyRdbTransactionFactory.ts','HarmonyIntelligenceKeys.ets','IntelligenceKeyExistence.ets')) {
  Copy-Item -LiteralPath (Join-Path $piRoot "entry/src/main/ets/intelligence/$piFile") -Destination $piTarget -Force
}
Copy-Item -LiteralPath (Join-Path $piRoot 'entry/src/main/ets/utils/TextEncodingCompat.ets') -Destination (Join-Path $piHost 'entry/src/main/ets/utils') -Force
Copy-Item -LiteralPath (Join-Path $piRoot 'entry/libs/personal_intelligence_core-1.0.2.har') -Destination (Join-Path $piHost 'entry/libs') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'pi-device-check/Index.ets') -Destination (Join-Path $piHost 'entry/src/main/ets/pages/Index.ets') -Force
$piPackage = @{
  name = 'entry'; version = '1.0.0'; description = 'Isolated PersonalIntelligence host check';
  dependencies = @{ '@personal-intelligence/core' = 'file:./libs/personal_intelligence_core-1.0.2.har' }
} | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText((Join-Path $piHost 'entry/oh-package.json5'), $piPackage)
Write-Output "Prepared isolated host: $piHost"
