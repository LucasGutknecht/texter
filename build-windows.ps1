param([switch]$Test)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
New-Item -ItemType Directory -Force bin | Out-Null
odin version
if ($LASTEXITCODE -ne 0) { throw 'O compilador Odin não está no PATH.' }
$failures = @()
# O raylib distribuído pelo Odin exclui libcmt. Evita misturar o UCRT estático
# com o UCRT dinâmico que o runtime Odin usa no Windows.
$raylibLinker = '-extra-linker-flags:/NODEFAULTLIB:libucrt.lib /NODEFAULTLIB:libvcruntime.lib /DEFAULTLIB:msvcrt.lib'
& odin build src -out:bin/texter.exe -target:windows_amd64 -linker:msvc -o:size -subsystem:windows -vet -strict-style $raylibLinker
if ($LASTEXITCODE -ne 0) { $failures += 'build' }
if ($Test) {
    foreach ($package in @('src/editor', 'src/arquivos', 'src/lsp', 'src/interface')) {
        if ($package -eq 'src/interface') {
            # O runner de testes do Odin também usa libucrt estática. A DLL
            # isola seu runtime do runtime da raylib; o EXE acima continua estático.
            $odinRoot = (& odin root).Trim()
            Copy-Item (Join-Path $odinRoot 'vendor/raylib/windows/raylib.dll') bin/raylib.dll -Force
            & odin test $package -linker:msvc -o:speed -define:RAYLIB_SHARED=true -out:bin/interface-test.exe
        } else {
            & odin test $package -linker:msvc -o:speed
        }
        if ($LASTEXITCODE -ne 0) { $failures += $package }
    }
}
if ($failures.Count -gt 0) { throw ("Falhas: " + ($failures -join ', ')) }
$file = Get-Item bin/texter.exe
$bytes = [System.IO.File]::ReadAllBytes($file.FullName)
$offset = [BitConverter]::ToInt32($bytes, 0x3c)
if ($bytes[0] -ne 0x4d -or $bytes[1] -ne 0x5a -or [BitConverter]::ToUInt32($bytes, $offset) -ne 0x4550 -or [BitConverter]::ToUInt16($bytes, $offset+4) -ne 0x8664) {
    throw 'O arquivo gerado não é um executável PE Windows x64.'
}
Write-Host ("texter.exe: {0:N0} bytes" -f $file.Length)
Get-FileHash -Algorithm SHA256 $file.FullName
