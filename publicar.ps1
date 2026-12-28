# Prepara os ficheiros para publicar, na pasta "publicar":
#   Pinstalgia.apk          Android, assinado com a chave verdadeira
#   Pinstalgia_Setup.exe    instalador do Windows
#   Pinstalgia_Windows.zip  a mesma app, sem instalar
#
#   powershell -ExecutionPolicy Bypass -File publicar.ps1            os dois
#   powershell -ExecutionPolicy Bypass -File publicar.ps1 -So windows
#   powershell -ExecutionPolicy Bypass -File publicar.ps1 -So android
param([ValidateSet('tudo', 'windows', 'android')][string]$So = 'tudo', [string]$Chave = "$HOME\Documents\chaves\pinstalgia.jks")
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

function Para([string]$porque) { Write-Host "`n$porque" -ForegroundColor Red; exit 1 }
function Confere([string]$que) { if ($LASTEXITCODE -ne 0) { Para "Falhou: $que. A mensagem está mais acima." } }

$versao = ((Get-Content pubspec.yaml | Where-Object { $_ -match '^version:' }) -replace '^version:\s*', '' -split '\+')[0].Trim()
New-Item -ItemType Directory -Force publicar | Out-Null
Write-Host "Pinstalgia $versao" -ForegroundColor Cyan

if ($So -ne 'windows') {
    if (-not (Test-Path $Chave)) { Para "Não encontrei a chave em $Chave" }
    $props = Join-Path $PSScriptRoot 'android\key.properties'
    if (Test-Path $props) { Para 'Já existe um android\key.properties. Apaga-o: este programa cria um só enquanto trabalha.' }
    $segredo = Read-Host 'Palavra-passe da chave (não aparece no ecrã)' -AsSecureString
    $p = (New-Object System.Net.NetworkCredential('', $segredo)).Password
    if (-not $p) { Para 'Sem palavra-passe não dá para assinar.' }
    try {
        # A barra ao contrário tem de ir a dobrar neste formato.
        $p = $p.Replace('\', '\\')
        $texto = "storeFile=$($Chave.Replace('\', '/'))`nstorePassword=$p`nkeyAlias=pinstalgia`nkeyPassword=$p`n"
        [IO.File]::WriteAllText($props, $texto)
        flutter build apk --release
        Confere 'a app de Android (se fala de "password", a palavra-passe está errada)'
        Copy-Item build\app\outputs\flutter-apk\app-release.apk publicar\Pinstalgia.apk -Force
    } finally {
        # A palavra-passe não fica em lado nenhum.
        if (Test-Path $props) { Remove-Item $props -Force }
        $p = $null; $texto = $null
    }
}

if ($So -ne 'android') {
    flutter build windows --release
    Confere 'a app de Windows'
    $saida = 'build\windows\x64\runner\Release'
    # Peças da Microsoft que nem todos os PCs têm.
    foreach ($d in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') { Copy-Item "$env:WINDIR\System32\$d" $saida -Force }

    $pasta = Join-Path $env:TEMP 'pinstalgia_publicar'
    if (Test-Path $pasta) { Remove-Item $pasta -Recurse -Force }
    New-Item -ItemType Directory "$pasta\Pinstalgia" | Out-Null
    Copy-Item "$saida\*" "$pasta\Pinstalgia" -Recurse
    Compress-Archive "$pasta\Pinstalgia" publicar\Pinstalgia_Windows.zip -Force
    Remove-Item $pasta -Recurse -Force

    $inno = Get-ChildItem "$env:ProgramFiles\Inno Setup *\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup *\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup *\ISCC.exe" -ErrorAction SilentlyContinue | Select-Object -Last 1
    if ($inno) {
        & $inno.FullName /Qp "/DVersao=$versao" instalador\pinstalgia.iss
        Confere 'o instalador'
    } else {
        Write-Host 'Não encontrei o Inno Setup: fica só a pasta comprimida.' -ForegroundColor Yellow
    }
}

Write-Host "`nPronto, na pasta publicar:" -ForegroundColor Green
Get-ChildItem publicar | ForEach-Object { '{0,-26}{1,8:N1} MB' -f $_.Name, ($_.Length / 1MB) }
