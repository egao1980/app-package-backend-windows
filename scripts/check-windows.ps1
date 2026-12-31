# Installs and removes scripts/sample-package.lisp's package with its own
# install.ps1 / uninstall.ps1 and checks what Windows then says: the Start Menu
# shortcut, the URL scheme, the Run value, and each service against
# services.json (binary path, start type, dependency, recovery, environment).
#
# CI ONLY. It registers services and writes the registry, so it refuses to run
# anywhere else.
#
#   pwsh scripts/check-windows.ps1 -Folder <expanded package folder> [-Shell powershell|pwsh]
param(
    [Parameter(Mandatory)][string]$Folder,
    [string]$Shell = 'pwsh'
)
$ErrorActionPreference = 'Stop'
if (-not $env:CI) { throw 'check-windows.ps1 runs in CI only: it registers services and writes the registry.' }

$Folder = (Resolve-Path $Folder).Path
$Exe = Join-Path $Folder 'apkg-sample.exe'
$script:Failed = $false
function Test-That([bool]$Ok, [string]$What) {
    if ($Ok) { "ok    $What" } else { "FAIL  $What"; $script:Failed = $true }
}

$Shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Packaging sample.lnk'
$SchemeKey = 'HKCU:\Software\Classes\apkg-sample'
$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$Definitions = @(Get-Content -Raw -LiteralPath (Join-Path $Folder 'services.json') | ConvertFrom-Json)
# What a correct quoting of the sample's arguments gives.
$PathNames = @{
    'apkg-sample-one' = '"' + $Exe + '" --serve "two words" "a\"quote"'
    'apkg-sample-two' = '"' + $Exe + '" --serve'
}

"== install.ps1 -Services under $Shell"
& $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Folder 'install.ps1') -Services
Test-That ($LASTEXITCODE -eq 0) 'install.ps1 exits 0'

Test-That (Test-Path -LiteralPath $Shortcut) 'Start Menu shortcut exists'
if (Test-Path -LiteralPath $Shortcut) {
    $Link = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut)
    Test-That ($Link.TargetPath -eq $Exe) "shortcut starts $Exe"
    Test-That ($Link.IconLocation -like '*apkg-sample.ico*') 'shortcut has the icon'
}
$Command = (Get-ItemProperty -LiteralPath "$SchemeKey\shell\open\command" -ErrorAction SilentlyContinue).'(default)'
Test-That ($Command -eq ('"' + $Exe + '" "%1"')) "URL scheme command is $Command"
Test-That ($null -ne (Get-ItemProperty -LiteralPath $SchemeKey -ErrorAction SilentlyContinue).'URL Protocol') 'URL Protocol value is set'
$Run = (Get-ItemProperty -LiteralPath $RunKey -ErrorAction SilentlyContinue).'apkg-sample'
Test-That ($Run -eq ('"' + $Exe + '"')) "Run value is $Run"

Test-That ($Definitions.Count -eq 2) 'services.json has two services'
foreach ($Definition in $Definitions) {
    $Name = $Definition.name
    $Service = Get-CimInstance Win32_Service -Filter "Name='$Name'"
    Test-That ($null -ne $Service) "$Name is registered"
    if ($null -eq $Service) { continue }
    & sc.exe qc $Name
    Test-That ($Service.PathName -eq $PathNames[$Name]) "$Name binary path is $($Service.PathName)"
    Test-That ($Service.DisplayName -eq $Definition.displayName) "$Name display name"
    $Mode = if ($Definition.startType -eq 'Automatic') { 'Auto' } else { 'Manual' }
    Test-That ($Service.StartMode -eq $Mode) "$Name start mode is $($Service.StartMode)"
    Test-That ($Service.StartName -eq 'LocalSystem') "$Name runs as $($Service.StartName)"
    $DependsOn = @((Get-Service -Name $Name).ServicesDependedOn | ForEach-Object { $_.Name })
    $Wanted = @($Definition.dependencies)
    Test-That ((@($DependsOn | Sort-Object) -join ',') -eq (@($Wanted | Sort-Object) -join ',')) "$Name depends on [$($DependsOn -join ',')]"
    $Failure = (& sc.exe qfailure $Name) -join "`n"
    if ($Definition.recovery) {
        $Delay = 1000 * $Definition.recovery.delaySeconds
        Test-That ($Failure -match "RESTART -- Delay = $Delay") "$Name restarts after $Delay ms"
    } else {
        Test-That ($Failure -notmatch 'RESTART') "$Name has no recovery action"
    }
    $Environment = @((Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$Name").Environment)
    $WantedEnvironment = @($Definition.environment.PSObject.Properties | ForEach-Object { $_.Name + '=' + $_.Value })
    Test-That (($Environment -join ';') -eq ($WantedEnvironment -join ';')) "$Name environment is [$($Environment -join ';')]"
}
$Environment = @((Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\apkg-sample-one').Environment)
Test-That (($Environment -join ';') -eq 'APKG_SAMPLE_MODE=service;APKG_SAMPLE_DATE=2026-01-02') 'a value that looks like a date is kept as written'

"== uninstall.ps1 -Services under $Shell"
& $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Folder 'uninstall.ps1') -Services
Test-That ($LASTEXITCODE -eq 0) 'uninstall.ps1 exits 0'
foreach ($Definition in $Definitions) {
    Test-That ($null -eq (Get-Service -Name $Definition.name -ErrorAction SilentlyContinue)) "$($Definition.name) is gone"
}
Test-That (-not (Test-Path -LiteralPath $Shortcut)) 'shortcut is gone'
Test-That (-not (Test-Path -LiteralPath $SchemeKey)) 'URL scheme key is gone'
Test-That ($null -eq (Get-ItemProperty -LiteralPath $RunKey -ErrorAction SilentlyContinue).'apkg-sample') 'Run value is gone'
Test-That (Test-Path -LiteralPath 'HKCU:\Software\Classes') 'HKCU\Software\Classes itself is still there'

if ($script:Failed) { 'SOME CHECKS FAILED'; exit 1 }
'ALL CHECKS PASSED'
