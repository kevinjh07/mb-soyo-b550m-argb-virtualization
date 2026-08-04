<#
.SYNOPSIS
    Liga a instrumentacao necessaria para identificar o travamento de
    desligamento. Exige Administrador. ALTERA o sistema.

.DESCRIPTION
    O diagnostico original esbarrou em tres limitacoes:

      1. VerboseStatus desligado -- a tela de desligamento nao diz o que esta
         travando, so mostra "Desligando...".
      2. Logs pequenos demais -- Diagnostics-Performance e Kernel-Boot tinham
         1 MB (17 e 30 registros). O log System, mesmo com 20 MB, nao guardava
         nem um dia. Para um problema intermitente isso e inutil.
      3. CrashDumpEnabled = 3 (minidump). O minidump do 0x133 nao guarda a
         lista de modulos em formato utilizavel, entao nao da para nomear o
         driver culpado sem um dump de kernel.

    Todas as mudancas sao reversiveis com -Revert.

.PARAMETER FullDump
    Muda o tipo de despejo para "Automatico" (dump de kernel) em vez de
    minidump. E o que permite ao WinDbg nomear o driver no !analyze -v.
    Custa espaco em disco: o arquivo pode chegar a alguns GB.

.PARAMETER Revert
    Desfaz tudo, voltando aos valores originais.

.EXAMPLE
    .\Enable-Diagnostics.ps1

.EXAMPLE
    .\Enable-Diagnostics.ps1 -FullDump

.EXAMPLE
    .\Enable-Diagnostics.ps1 -Revert
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [switch] $FullDump,
    [switch] $Revert
)

$ErrorActionPreference = 'Stop'

$isAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host ''
    Write-Host '  Este script precisa de Administrador.' -ForegroundColor Red
    Write-Host '  Abra o PowerShell como Administrador e rode de novo.' -ForegroundColor Gray
    Write-Host ''
    exit 1
}

$CONTROL = 'HKLM:\SYSTEM\CurrentControlSet\Control'
$CRASH   = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'

# Nome do log -> tamanho alvo em bytes
$LOGS = [ordered]@{
    'System'                                                 = 64MB
    'Microsoft-Windows-Diagnostics-Performance/Operational'   = 16MB
    'Microsoft-Windows-Kernel-Boot/Operational'               = 16MB
}

$DEFAULTS = @{
    SystemLog   = 20MB
    SmallLog    = 1MB
    MiniCount   = 5
    DumpMini    = 3   # small memory dump
    DumpAuto    = 7   # automatic memory dump
}

# Sob -WhatIf os cmdlets nao aplicam nada, entao a mensagem tem que dizer
# "faria" em vez de "fez" -- senao a saida do dry-run mente.
function Write-Applied {
    param([string] $Text)
    if ($WhatIfPreference) {
        Write-Host ("  ? {0}   (dry-run)" -f $Text) -ForegroundColor DarkYellow
    }
    else {
        Write-Host ("  + {0}" -f $Text) -ForegroundColor Green
    }
}

function Set-LogSize {
    param([string] $Name, [long] $Bytes)
    try {
        $log = Get-WinEvent -ListLog $Name -ErrorAction Stop
        $from = [int] ($log.MaximumSizeInBytes / 1MB)
        $to   = [int] ($Bytes / 1MB)

        if ($log.MaximumSizeInBytes -eq $Bytes) {
            Write-Host ("  = {0,-52} ja em {1} MB" -f $Name, $to) -ForegroundColor DarkGray
            return
        }
        # SaveChanges() e metodo .NET: nao herda -WhatIf, precisa do guard manual.
        if ($PSCmdlet.ShouldProcess($Name, "tamanho $from MB -> $to MB")) {
            $log.MaximumSizeInBytes = $Bytes
            $log.SaveChanges()
            Write-Host ("  + {0,-52} {1} -> {2} MB" -f $Name, $from, $to) -ForegroundColor Green
        }
        else {
            Write-Host ("  ? {0,-52} {1} -> {2} MB" -f $Name, $from, $to) -ForegroundColor DarkYellow
        }
    }
    catch {
        Write-Host ("  ! {0,-52} falhou: {1}" -f $Name, $_.Exception.Message) -ForegroundColor Yellow
    }
}

Write-Host ''
if ($Revert) {
    Write-Host '  Revertendo instrumentacao' -ForegroundColor Cyan
    Write-Host '  -------------------------' -ForegroundColor DarkGray

    # Set-/Remove-ItemProperty ja suportam -WhatIf: o parametro se propaga
    # sozinho a partir do CmdletBinding, sem guard manual.
    Remove-ItemProperty -Path $CONTROL -Name VerboseStatus -ErrorAction SilentlyContinue
    Write-Applied 'VerboseStatus removido'

    Set-LogSize -Name 'System' -Bytes $DEFAULTS.SystemLog
    Set-LogSize -Name 'Microsoft-Windows-Diagnostics-Performance/Operational' -Bytes $DEFAULTS.SmallLog
    Set-LogSize -Name 'Microsoft-Windows-Kernel-Boot/Operational' -Bytes $DEFAULTS.SmallLog

    Set-ItemProperty -Path $CRASH -Name CrashDumpEnabled -Value $DEFAULTS.DumpMini  -Type DWord
    Set-ItemProperty -Path $CRASH -Name MinidumpsCount   -Value $DEFAULTS.MiniCount -Type DWord
    Write-Applied 'Despejo de volta para minidump (5 arquivos)'

    Write-Host ''
    Write-Host '  Reverta concluida. Reinicie para aplicar o VerboseStatus.' -ForegroundColor Gray
    Write-Host ''
    exit 0
}

Write-Host '  Habilitando instrumentacao' -ForegroundColor Cyan
Write-Host '  --------------------------' -ForegroundColor DarkGray

# 1. VerboseStatus: mostra qual servico/componente esta segurando o desligamento
Set-ItemProperty -Path $CONTROL -Name VerboseStatus -Value 1 -Type DWord
Write-Applied 'VerboseStatus = 1  (mensagens detalhadas no desligamento)'

# 2. Retencao de log
Write-Host ''
foreach ($name in $LOGS.Keys) { Set-LogSize -Name $name -Bytes $LOGS[$name] }

# 3. Guardar mais minidumps -- eles sao pequenos e o problema e intermitente
Write-Host ''
Set-ItemProperty -Path $CRASH -Name MinidumpsCount -Value 50 -Type DWord
Write-Applied 'MinidumpsCount = 50  (era 5)'

if ($FullDump) {
    Set-ItemProperty -Path $CRASH -Name CrashDumpEnabled -Value $DEFAULTS.DumpAuto -Type DWord
    Write-Applied 'CrashDumpEnabled = 7 (despejo automatico de kernel)'
    Write-Host '    O proximo 0x133 vai gerar C:\Windows\MEMORY.DMP, que o' -ForegroundColor DarkGray
    Write-Host '    WinDbg consegue analisar com !analyze -v.' -ForegroundColor DarkGray
}
else {
    Write-Host '  = CrashDumpEnabled inalterado (minidump).' -ForegroundColor DarkGray
    Write-Host '    Use -FullDump para conseguir nomear o driver do 0x133.' -ForegroundColor DarkGray
}

Write-Host ''
if ($WhatIfPreference) {
    Write-Host '  Dry-run: nada foi alterado. Rode sem -WhatIf para aplicar.' -ForegroundColor DarkYellow
}
else {
    Write-Host '  Pronto. O VerboseStatus so vale a partir do proximo boot.' -ForegroundColor White
    Write-Host ''
    Write-Host '  No proximo travamento de desligamento, anote o que a tela mostrar' -ForegroundColor Gray
    Write-Host '  em "Desligando..." -- e o componente que esta segurando.' -ForegroundColor Gray
}
Write-Host ''
