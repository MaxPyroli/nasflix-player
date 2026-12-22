# Fabrique les paquets du Store. Lancer : powershell -ExecutionPolicy RemoteSigned -File store\fabriquer_msix.ps1
# (Flutter doit être lancé par PowerShell : le Python du Microsoft Store ne voit pas ses bibliothèques.)
$ErrorActionPreference = 'Continue'
$racine = Split-Path $PSScriptRoot
$flutter = "$env:USERPROFILE\dev\flutter\bin\flutter.bat"
python -I "$PSScriptRoot\fabriquer_msix.py" preparer
if ($LASTEXITCODE -ne 0) { exit 1 }
Set-Location 'C:\PanameDev\build-nasflix\app'
& $flutter pub get --offline | Select-Object -Last 1
if ($LASTEXITCODE -ne 0) { exit 1 }
$java = $env:JAVA_HOME; $path = $env:PATH
$env:NASFLIX_X64 = '1'
& $flutter build windows --release | Select-Object -Last 1
if ($LASTEXITCODE -ne 0) { exit 1 }
$env:NASFLIX_X64 = $null
$env:JAVA_HOME = "$racine\arm64_libs\fakejava"
$env:PATH = (($path -split ';') | Where-Object { $_ -notmatch 'Java|jdk|Adoptium' }) -join ';'
& $flutter build windows --release | Select-Object -Last 1
if ($LASTEXITCODE -ne 0) { exit 1 }
$env:JAVA_HOME = $java; $env:PATH = $path
python -I "$PSScriptRoot\fabriquer_msix.py" emballer
exit $LASTEXITCODE
