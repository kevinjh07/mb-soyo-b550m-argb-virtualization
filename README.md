# Guia: Docker + Virtualização + RAM 3200 na SOYO SY-YL B550M ARGB

![Motherboard](https://img.shields.io/badge/Motherboard-SOYO_SY--YL_B550M_ARGB-blue)
![OS](https://img.shields.io/badge/OS-Windows_11-0078D4)
![License](https://img.shields.io/badge/License-MIT-yellow.svg)

Guia de configuração para habilitar Docker Desktop (WSL2 / Hyper-V), virtualização (SVM),
NX Mode e memória a 3200 MHz nesta placa-mãe específica. Escrito depois de resolver, na
marra, o problema de "Falha na inicialização do hipervisor" (Event ID 44).

> **Instalação limpa:** vá para [Setup do zero](#setup-do-zero-instalação-limpa).
>
> **Funcionava e parou:** rode [`Check-VirtHealth.ps1`](#diagnóstico-rápido) antes de qualquer
> outra coisa. Ele diz em 2 segundos se você precisa da BIOS ou só de um ciclo de energia —
> e na maioria das vezes é só o ciclo de energia.

---

## Hardware de referência

Este guia foi validado neste conjunto. Coisas podem mudar em outras revisões de BIOS/CPU.

| Componente | Valor |
|---|---|
| Placa-mãe | SOYO **SY-YL B550M ARGB** (Mother Board Name: `SY-YL B550M ARGB`) |
| BIOS | AMI, Core 5.17 — Project Version `AB5N1 0.03` (Build 12/06/2025) |
| Interface BIOS | Version 2.22.1286 (C) 2025 AMI |
| CPU | AMD Ryzen 7 5700X (também validado com Ryzen 5 5600) |
| AGESA | ComboAm4v2PI 1.2.0.Ca |
| RAM | 2×16 GB DDR4 genérica (SPD sem fabricante/PN), base JEDEC 2667, XMP 3200 MHz @ 1.35V |
| GPU | AMD RX 9060 XT (o problema também ocorria com NVIDIA — ver [causa raiz](#travamento-de-desligamento-a-causa-raiz-do-problema-2)) |
| SO | Windows 11 Pro (25H2, build 26200.x) |

---

## São quatro problemas diferentes

Este é o ponto que custou mais tempo para entender. Não confunda um com o outro — as causas e
os tratamentos são diferentes:

**Problema 1 — configuração inicial.** Nesta placa o **NX Mode vem DESABILITADO de fábrica**.
Sem ele o hypervisor não sobe e o Docker falha com *"Virtualization support not detected"*,
mesmo com o SVM ligado. E ativar o NX com o VBS do Windows ainda ligado causa tela preta de
boot. Resolve-se uma vez, na ordem certa — é a seção [Setup do zero](#setup-do-zero-instalação-limpa).

**Problema 2 — a quebra que volta sempre.** Depois de configurado, o Docker morre de novo
periodicamente. **A causa não é o VBS ressuscitando, e quase nunca exige mexer na BIOS.**
É consequência de um desligamento que trava e é cortado na força. Ver
[Troubleshooting](#troubleshooting).
**Resolvido nesta máquina** por `bcdedit /set hypervisoriommupolicy disable` — 0 travamentos em
14 desligamentos, contra 41% antes. Ver
[Resultado do teste 1](#resultado-do-teste-1-2708--06092026-resolveu-dois-dos-três).

**Problema 3 — congelamento com o PC ocioso.** A máquina trava de tela preta enquanto está
bloqueada (Win+L) e sem uso, e só volta com corte de energia. **Não é o Problema 2**: aqui não
existe pedido de desligamento nenhum, a máquina morre em uso. Ver
[Congelamento com o PC ocioso](#congelamento-com-o-pc-ocioso-tela-preta).
**É o único que sobrou** depois que o teste 1 resolveu o 2 e o 4.

**Problema 4 — o boot que morre antes do log existir.** Você liga, a tela fica preta, e só um
novo corte de energia resolve. **O log de eventos não registra nada disso** — para ele aquele
boot nunca aconteceu, e por isso o problema passou despercebido por muito tempo. Nesta máquina
foram **52 tentativas de boot sem log contra 45 com log**. Ver
[O boot que não deixa log](#o-boot-que-não-deixa-log-problema-4).
**Resolvido pela mesma mudança do Problema 2** — 15 boots seguidos sem um único buraco de
`BootId`.

> **Como saber qual é o seu:** rode `Check-VirtHealth.ps1 -History`. O placar separa
> `travados no desligamento` (Problema 2) de `quedas em uso` (Problema 3). Para o Problema 4 o
> log de eventos é cego — use a contagem de `LastBootId` descrita na seção dele.

> **Os quatro só aparecem com a virtualização ligada?** É a impressão nesta máquina, mas o log
> **não prova**: dos 45 boots registrados, 42 subiram com `HYPERVISORLAUNCHTYPE=AUTO` e os
> únicos 3 sem ele são os boots de setup de 03/08, quando a BIOS ainda estava sendo mexida.
> Não existe período de controle limpo. Ver [Isto é firmware da placa?](#isto-é-firmware-da-placa)
> para o experimento que decide.

---

## Diagnóstico rápido

```powershell
.\scripts\Check-VirtHealth.ps1
```

Somente leitura, não altera nada. Roda sem privilégio, mas como Administrador verifica também
o `bcdedit` e o log `Kernel-Boot`.

Ele termina com um veredito de três estados:

| Veredito | Significa | O que fazer |
|---|---|---|
| `[OK]` | Hipervisor ativo | Nada |
| `[AÇÃO]` | Hipervisor caído, **mas o XMP intacto** | [Ciclo de energia](#o-ciclo-de-energia). Não vá na BIOS. |
| `[BIOS]` | Hipervisor caído **e o XMP caiu junto** | A placa resetou de verdade — aí sim, BIOS |

O critério que separa `[AÇÃO]` de `[BIOS]` é a frequência da RAM. Se o XMP ainda está em 3200,
a BIOS não voltou aos defaults, o NX continua *Enabled* lá, e entrar na BIOS não vai consertar nada.

Use `-History` para ver como cada sessão terminou. O placar separa `travados no desligamento`
(Problema 2) de `quedas em uso` (Problema 3) — é assim que se sabe qual dos dois você tem:

```powershell
.\scripts\Check-VirtHealth.ps1 -History
```

> **O que ele não vê:** boots que falharam antes de o log de eventos existir. Se você costuma
> precisar de mais de um ciclo de energia para a máquina subir, conte-os pelo `LastBootId` — ver
> [O boot que não deixa log](#o-boot-que-não-deixa-log-problema-4).

---

## Setup do zero (instalação limpa)

### Etapa 1 — BIOS (antes de instalar/entrar no Windows)

Entre na BIOS com **DEL** e configure:

| Caminho na BIOS | Ajuste |
|---|---|
| `Advanced → CPU Configuration → SVM Mode` | **Enabled** |
| `Advanced → CPU Configuration → NX Mode` | **deixe DISABLED por enquanto** (liga na Etapa 4) |
| `OC → Memory Overclock → XMP` | **Profile 1** (RAM a 3200 MHz) |

`F10` para salvar e sair.

> **Por que deixar o NX desligado agora?** Porque se o Windows subir com VBS ativo + NX ligado,
> ele dá tela preta. Primeiro preparamos o Windows (Etapas 2–3), depois ligamos o NX.

### Etapa 2 — Windows: desligar VBS e preparar virtualização

Abra o **PowerShell como Administrador** e rode, na ordem:

```powershell
# 1. Desliga a Integridade de Memória (VBS) — a principal causa da tela preta de boot
reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled /t REG_DWORD /d 0 /f

# 2. Desliga o launch do VBS no bootloader
bcdedit /set vsmlaunchtype off

# 3. Garante que o hypervisor inicia junto com o Windows
bcdedit /set hypervisorlaunchtype auto

# 4. Força o NX sempre ligado no lado do bootloader
bcdedit /set nx AlwaysOn

# 5. Mata hibernação E Fast Startup (essencial para o boot frio funcionar)
powercfg /h off
```

Habilitar os recursos de virtualização (necessário em instalação limpa):

```powershell
dism /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
dism /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
wsl --install
```

### Etapa 3 — Desligamento FRIO (não reiniciar)

```powershell
shutdown /s /t 0
```

Espere ~10 segundos e ligue no botão. Ver [o ciclo de energia](#o-ciclo-de-energia) para
entender por que "reiniciar" não serve.

### Etapa 4 — BIOS: agora sim, ligar o NX

Entre na BIOS (DEL) e ligue:

| Caminho na BIOS | Ajuste |
|---|---|
| `Advanced → CPU Configuration → NX Mode` | **Enabled** |
| `Advanced → CPU Configuration → SVM Mode` | confirme **Enabled** |

`F10` → salvar. Deixe o PC fazer o boot frio.

### Etapa 5 — Blindagem permanente (faça uma vez)

No Windows, vá em:

**Segurança do Windows → Segurança do dispositivo → Isolamento de núcleo → Integridade da memória → Desligado**

Trava o VBS desligado pela interface gráfica, para o Windows não reativá-lo após grandes updates.

### Etapa 6 — Verificação

```powershell
.\scripts\Check-VirtHealth.ps1
docker run hello-world
```

No Docker Desktop, confirme em **Settings → General** que **"Use WSL 2 based engine"** está marcado.

---

## Bloco único (copiar e colar)

Para instalação limpa. Rode como Administrador, depois `shutdown /s /t 0` e ligue o NX na BIOS.

```powershell
reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled /t REG_DWORD /d 0 /f
bcdedit /set vsmlaunchtype off
bcdedit /set hypervisorlaunchtype auto
bcdedit /set nx AlwaysOn
powercfg /h off
dism /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
dism /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
wsl --install
shutdown /s /t 0
```

---

## O ciclo de energia

Existem três níveis de "desligar", e só o terceiro força um POST realmente frio:

| | O que acontece | Serve? |
|---|---|---|
| **Reiniciar** | O CPU nunca perde energia. Sem POST completo. | Não |
| **Desligar** (`shutdown /s`) | O Windows sai, mas a fonte segue entregando **+5VSB**: placa, chipset e PSP continuam energizados. | Às vezes |
| **Cortar a energia** | Chave da fonte em `O` (ou tirar da tomada), ~30s para drenar, e ligar. | Sim |

Quando o PC está "desligado" no padrão ATX, ele não está sem energia — está em standby. É por
isso que ele acorda pelo teclado e que o LED da placa continua aceso. Esse estado residual é
exatamente onde mora o problema: a informação de NX que o Windows lê vem do handoff do firmware
no POST, e depois de um corte na força seguido de religa rápida esse handoff sai errado.

O `powercfg /h off` é a versão *em software* da mesma ideia — mata o Fast Startup, que faz o
Windows hibernar o kernel em vez de desligar. Necessário, mas não substitui o corte físico,
porque não desenergiza a placa.

**Na prática:** `shutdown /s /t 0` → chave da fonte em `O` → conta até 30 → chave em `I` → ligar.

---

## Troubleshooting

### O Docker parou de funcionar (caso mais comum)

**Não comece pela BIOS.** Rode primeiro:

```powershell
.\scripts\Check-VirtHealth.ps1
```

Se o veredito for `[AÇÃO]` — hipervisor caído mas XMP intacto — faça só o
[ciclo de energia](#o-ciclo-de-energia). A BIOS não está errada.

Se for `[BIOS]`, aí sim a placa resetou aos defaults; reponha NX, SVM e XMP conforme as
[Etapas 1 e 4](#etapa-1--bios-antes-de-instalarentrar-no-windows).

<details>
<summary><b>Por que a BIOS quase nunca é o problema — a evidência</b></summary>

Numa sessão de diagnóstico com os logs reais desta máquina:

- O `bcdedit` estava **intacto** (`nx AlwaysOn`, `hypervisorlaunchtype Auto`, `vsmlaunchtype Off`)
  mesmo depois de várias falhas. Nada os resetou.
- O VBS estava **desligado** o tempo todo (`EnableVirtualizationBasedSecurity = 0`).
- O XMP continuava em **3200 MHz** — ou seja, a BIOS nunca voltou aos defaults.
- Nos boots que falharam, o `Kernel-Boot` registrou `Id=158 BL_LOG_ERROR_OSL_LOAD_HYPERV`
  com `STATUS_INVALID_DEVICE_REQUEST`. Isso vem do `winload.efi`, **antes** do Windows subir.

Consequência prática: **reaplicar `reg add` + `bcdedit` + `powercfg` não conserta nada**, porque
esses valores nunca mudaram. Era placebo. O que resolvia era o ciclo de energia embutido no
ritual (o toggle NX off → boot → NX on força dois POSTs completos).

~~A correlação foi 100% consistente: todo Event 44 veio depois de um desligamento travado, e
nenhum desligamento limpo produziu Event 44.~~

> **Correção (22/08/2026): essa correlação não se sustentou.** Com mais dados ela se inverteu.
> Nos boots de 17, 18, 19, 20 e 21/08 o `Event 44` apareceu — e **todos os cinco vieram depois
> de desligamentos limpos**, confirmados pelo `-History`. Nos três boots de 22/08 não houve
> `Event 44` nenhum, sendo que dois deles vieram de queda em uso.
>
> O que continua valendo, e é o que importa na prática, é o resto do bloco acima: `bcdedit`,
> VBS e XMP permanecem intactos, então **reaplicá-los não conserta nada** e o ciclo de energia
> é o que resolve. O que caiu foi só a explicação de *por que* o `Event 44` aparece — segue em
> aberto.

</details>

### Travamento de desligamento (a causa raiz do Problema 2)

Nesta máquina, **18 de 44 desligamentos travaram**. Para medir:

```powershell
.\scripts\Check-VirtHealth.ps1 -History
```

Ele separa os modos de falha, que têm causas diferentes:

| Resultado | O que aconteceu | Problema |
|---|---|---|
| `TRAVOU (não chegou a desligar)` | Pedido (`1074`) registrado, mas nunca chegou ao `Event 13` | 2 |
| `TRAVOU no power-off final` | Chegou ao `Event 13`, mas o boot seguinte logou `Event 41` | 2 |
| `QUEDA em uso (sem pedido de desligamento)` | Sem `1074` — ninguém mandou desligar | 3 |

A hora marcada com `~` no placar é **inferida** do último evento do log, não registrada: uma
queda em uso não deixa pedido de desligamento para datar o fim. A coluna `Ativa` diz há quanto
tempo a sessão estava de pé — é o que denuncia queda com a máquina parada.

> **Nesta máquina os travamentos de desligamento pararam em 16/08/2026.** De 16 a 21/08 foram
> seis desligamentos limpos seguidos, logo após a instalação do **KB5121003** (16/08). Não há
> prova de causalidade — só a coincidência de datas. O que apareceu no lugar foi o Problema 3.

> **Chegar ao `Event 13` não significa desligamento limpo.** O `13` é registrado quando o SO
> *começa* a desligar; o power-off final vem depois, e é lá que esta placa falha. Quem denuncia
> é o `Event 41` do boot **seguinte**. Uma versão anterior deste script classificava esses casos
> como limpos e subestimava o problema.

#### Onde exatamente a máquina morre

Comparando um desligamento limpo com um travado, a diferença é uma janela de 3 a 4 segundos:

```
limpo:   1074 → EventLog 6006 → Kernel-General 13
travado: 1074 → EventLog 6006 → (nada)
```

O `6006` é o serviço de log de eventos se encerrando; o `13` é o SO desligando. Morrer entre os
dois significa que **o modo usuário já tinha acabado**: não sobrou serviço nem aplicativo para
culpar, e o que resta é o desligamento dos drivers na transição para S5. Foi assim nos quatro
travamentos de 24 a 26/08/2026.

Para ver isso no seu caso:

```powershell
Get-WinEvent -FilterHashtable @{LogName='System'} -MaxEvents 3000 |
  Where-Object { ($_.ProviderName -eq 'EventLog' -and $_.Id -in 6005,6006,6008) -or
                 ($_.ProviderName -eq 'Microsoft-Windows-Kernel-General' -and $_.Id -in 12,13) -or
                 ($_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' -and $_.Id -eq 41) -or
                 ($_.ProviderName -eq 'User32' -and $_.Id -eq 1074) } |
  Sort-Object TimeCreated | Format-Table TimeCreated, ProviderName, Id -AutoSize
```

> **Só uma parte dos travamentos gera bugcheck.** Dos quatro de 24 a 26/08, **um** produziu o
> `0x133` e três morreram em silêncio, com `Event 41` trazendo `BugcheckCode=0`. Mesmo ponto de
> morte, mas o watchdog só dispara às vezes — então não conte com o dump para todo travamento.

Para investigar, ligue a instrumentação (exige Administrador):

```powershell
.\scripts\Enable-Diagnostics.ps1 -FullDump
```

Isso liga o `verbosestatus` (a tela de desligamento passa a dizer **qual** componente está
segurando, em vez de só "Desligando..."), aumenta a retenção dos logs e muda o despejo para
dump de kernel — com arquivo de despejo dedicado, porque só mudar o `CrashDumpEnabled` não
basta se o pagefile for pequeno demais (ver
[instrumentar](#testes-do-mais-barato-ao-mais-caro)).

#### Primeiro, elimine metade do espaço de busca

Antes de suspeitar de qualquer software, pergunte: **o problema sobreviveu a quê?**

Nesta máquina ele atravessou uma troca de GPU (NVIDIA RTX 5050 → AMD RX 9060 XT) e **duas
instalações limpas do Windows**. Isso descarta de uma vez o driver de vídeo, sujeira de driver,
deriva de registro e qualquer teoria de estado acumulado do sistema. Sobra o que não mudou:
placa-mãe e firmware, CPU, RAM, fonte, armazenamento, e o Hyper-V/WSL2 que você sempre instala.

Esse raciocínio vale mais que qualquer log. Faça-o primeiro.

#### Causa identificada nesta máquina: o stack GPIO da AMD

**Três** bugchecks `0x133` (DPC_WATCHDOG_VIOLATION) foram capturados — 03/08, 07/08 e 24/08 de
2026 — e a pilha mostra sempre a mesma cadeia. Este é o de 24/08:

```
rsp+0x00020  ntoskrnl.exe+0xfc53c8   <- a rotina da DPC do bugcheck (param3)
rsp+0x00130  amdgpio2.sys+0x7120     <- driver GPIO da AMD
rsp+0x001a8  amdgpio2.sys+0x93c0
rsp+0x001d0  amdgpio2.sys+0x5280
rsp+0x004c0  msgpioclx.sys+0x13420   <- extensao de classe GPIO da Microsoft
rsp+0x004f0  msgpioclx.sys+0x1287a
```

Uma DPC do controlador GPIO não termina, o watchdog dispara, e o desligamento morre. O GPIO
participa justamente do tratamento de eventos ACPI na transição para S5 — por isso falha no
desligamento e não durante o uso.

Duas coisas sustentam a leitura:

- O endereço do `param3` do bugcheck aparece em `rsp+0x20`, no topo da pilha. Confirma que é a
  pilha certa, não sobra de frames antigos.
- Os três travamentos têm o **mesmo offset** `+0xFC53C8` dentro do ntoskrnl — só a base muda,
  por KASLR. Mesmo caminho de código nas três vezes.

> **O offset é medido, não estimado.** A base do `ntoskrnl` sai da própria lista de drivers do
> dump (em 24/08, `0xfffff807de800000`), então `param3 − base` fecha exatamente em `0xFC53C8`.
> Não é preciso supor alinhamento de página para chegar nesse número.

**Correção a testar:** o `amdgpio2` vem do pacote de chipset da AMD e costuma ter uma versão
anterior guardada no DriverStore. Reverta em *Gerenciador de Dispositivos → Dispositivos de
sistema → **AMD GPIO Controller** (`ACPI\AMDI0030`) → Propriedades → Driver → Reverter Driver*,
use a máquina alguns dias e compare o placar do `-History`.

```powershell
# Versoes de GPIO instaladas e qual esta em uso
Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceName -match 'GPIO' |
  Select-Object DeviceName, DriverVersion, DriverDate, InfName
Get-CimInstance Win32_SystemDriver | Where-Object Name -match 'gpio' |
  Select-Object Name, State, PathName
```

> **Cuidado com um detalhe que engana:** pode haver cópias antigas de `amdgpio2.sys` em
> `C:\Windows\System32\drivers\` que **não** são as carregadas. O serviço aponta para o
> DriverStore — confira o `PathName` do serviço, não o arquivo em `System32\drivers`.

#### Como achar o driver no dump

Depois de `Enable-Diagnostics.ps1 -FullDump`, o próximo bugcheck gera `C:\Windows\MEMORY.DMP`.

O caminho normal é o **WinDbg** (grátis na Microsoft Store): abra o dump e rode `!analyze -v`.
Com símbolos ele nomeia a função, não só o módulo.

Se o WinDbg não estiver disponível, dá para chegar ao módulo culpado lendo o dump direto.
**Comece olhando o `DumpType`, em `0xF98` do cabeçalho** — ele decide qual dos dois caminhos
abaixo você precisa, e a diferença de esforço entre eles é enorme.

**`DumpType = 4` (triage) — minidumps e todos os live dumps. Caminho fácil.**

Um dump de triagem já traz mastigado o que interessa: em `0x2000` há um cabeçalho com offsets
*absolutos de arquivo* para a lista de drivers e para a pilha já extraída. Não é preciso traduzir
endereço nenhum.

| Campo | Offset (a partir de `0x2000`) |
|---|---|
| `ContextOffset` | `+0x0c` |
| `CallStackOffset` / `SizeOfCallStack` | `+0x28` / `+0x2c` |
| `DriverListOffset` / `DriverCount` | `+0x30` / `+0x34` |
| `StringPoolOffset` | `+0x38` |
| `TopOfStack` | `+0x48` |

Cada entrada da lista de drivers tem passo `(StringPoolOffset − DriverListOffset) / DriverCount`
e três campos úteis: o offset do nome no string pool em `+0x00`, o `DllBase` em `+0x38` e o
`SizeOfImage` em `+0x48`. O nome é um `ULONG` de comprimento em WCHARs seguido da string UTF-16.
Com isso monta-se a tabela base→módulo e resolve-se cada qword da pilha.

**`DumpType = 6` (bitmap) — o `MEMORY.DMP` completo. Caminho difícil.**

- O cabeçalho traz `DirectoryTableBase` (`0x10`), `PsLoadedModuleList` (`0x20`), o código do
  bugcheck (`0x38`) e os quatro parâmetros (`0x40`).
- Em `0x2000` há a assinatura `SDMPDUMP`, e as páginas presentes são indicadas por um bitmap de
  PFNs. O deslocamento de uma página no arquivo é a posição ordinal do seu bit, não o endereço
  físico.
- Com o `DirectoryTableBase` dá para traduzir endereços virtuais pelas tabelas de página de 4
  níveis (tratando páginas grandes de 1 GB e 2 MB) e percorrer o `PsLoadedModuleList` para
  mapear endereço → módulo.
- Varrer a pilha do `CONTEXT` (offset `0x348` no cabeçalho; `Rsp` em `+0x98`) e resolver cada
  valor contra a lista de módulos dá uma pilha aproximada, suficiente para atribuir o culpado.

O sinal de que a pilha é a certa: o **`param3` do bugcheck aparece no topo dela**. Se não
aparecer, você está olhando frames obsoletos e a atribuição não vale.

> **Na prática, o caminho difícil quase nunca é necessário.** Para todo bugcheck há um minidump
> em `C:\Windows\Minidump`, que é triage e responde a mesma pergunta. O `MEMORY.DMP` só vale a
> pena quando você precisa de estado que o triage não guarda.

> **A hora dentro do arquivo é confiável; o nome nem sempre.** O `SystemTime` fica em `0xFA8` do
> cabeçalho, em FILETIME UTC. Num minidump ela é a hora em que o dump foi *extraído* no boot
> seguinte, não a do crash; num live dump é a hora da captura, e essa é a que interessa.

#### Se não for o seu caso, na ordem

1. **Teardown do WSL2/Hyper-V.** Teste `wsl --shutdown` antes de desligar.
2. **Instabilidade de RAM com o hypervisor ligado.** Desligue o XMP, deixe em JEDEC e compare o
   placar. `Speed` é a base JEDEC do SPD e `ConfiguredClockSpeed` é o que está rodando; se o
   segundo é maior, você está em overclock.
   > Ausência de erros em **WHEA não inocenta a RAM**: memória não-ECC de consumo não reporta
   > erro de bit por esse caminho.
3. **Fonte.** Explicaria travamento na transição de energia. Só testável com uma sobressalente.
4. **Firmware da placa.** Esta BIOS falha em gravar a variável UEFI `SBAT` em *todo* boot
   (`Kernel-Boot Id=292`) e não suporta **nenhum** estado de suspensão — nem S3. Uma interrupção
   GPIO mal declarada nas tabelas ACPI seria a causa de fundo do item anterior, mas não há
   utilitário de flash na interface.

> **Não perca tempo com serviços de usuário.** O `WaitToKillServiceTimeout` desta máquina é de
> 5 segundos. Um travamento de vários minutos não pode ser um serviço em modo usuário — é
> driver ou hardware, em modo kernel.

> **Driver de vídeo: descartado aqui, mas verifique no seu caso.** Se os travamentos começaram
> logo depois de uma atualização de driver, o rollback é um teste de um clique. Cuidado com um
> falso positivo: **numa instalação recente do Windows todos os drivers têm a mesma data**, então
> "o driver foi instalado pouco antes do problema" não significa nada. E ver dois pacotes do
> mesmo driver no DriverStore é normal — o Windows retém a versão anterior de propósito.

### Congelamento com o PC ocioso (tela preta)

Sintoma: você bloqueia a tela (Win+L), sai, e ao voltar a máquina está congelada com tela preta.
Não responde a nada e só volta cortando a energia. O boot seguinte frequentemente também falha —
aí vale o [ciclo de energia](#o-ciclo-de-energia).

**Não confunda com o [travamento de desligamento](#travamento-de-desligamento-a-causa-raiz-do-problema-2).**
A diferença é objetiva e está no log:

| | Travamento de desligamento | Congelamento com o PC ocioso |
|---|---|---|
| `1074` (pedido de desligamento) | presente | **ausente** |
| `Event 13` (SO desligando) | presente ou não | **ausente** |
| Como o `-History` classifica | `TRAVOU ...` | `QUEDA em uso` |

Se não há `1074`, ninguém mandou desligar: a máquina morreu em uso. Todo o roteiro do Problema 2
(dump de desligamento, `VerboseStatus`, teardown do WSL2) não se aplica aqui.

#### O que os logs dizem

Os dois congelamentos de 22/08/2026 nesta máquina:

| | Congelamento 1 | Congelamento 2 |
|---|---|---|
| Último evento antes de morrer | 13:10:24 | 14:50:54 |
| **Live dump capturado** | **13:14:50** | **14:52:07** |
| Sinal de agonia | — | `7011` WerSvc: timeout de 30 s às 14:52:37 e 14:53:07 |
| Religou em | 14:07:33 | 15:03:27 |

E o de 01/09/2026, já com a instrumentação ligada — o primeiro que **bugcheckou** em vez de
congelar em silêncio:

| | Congelamento 3 (01/09) |
|---|---|
| Último evento do `System` | 22:12:43 |
| Último sinal de vida (log `Application`) | 22:16:49, `edgeupdate` |
| **Bugcheck** | **22:28:50** — `SystemTime` do dump, 12 min depois |
| `1074` | **ausente** — ninguém pediu desligamento |
| Bugcheck | `0x000000A0 INTERNAL_POWER_ERROR` (`0x618`, `0xffff920ba332f810`, `0xffffba014701d040`, `0x0`) |
| Dump | `C:\WINDOWS\MEMORY.DMP`, 3,21 GB, 22:56:20 |
| Religou em | 22:56:42, sozinha (`AutoReboot=1`) |

O `0xA0` é assinatura nova neste repositório — não é o `0x133` do desligamento nem os live dumps
`0x193`/`0x141`. É erro interno do subsistema de energia. Numa placa que não suporta **nenhum**
estado de baixo consumo, a única transição de energia que sobra com o PC ocioso é o monitor
desligando, que é a hipótese principal desta seção.

##### O que o dump mostra — e o que ele não mostra

O minidump (`090126-24078-01.dmp`, `DumpType 4`, 225 drivers) foi lido pelo mesmo parser usado
nos `0x133` — ver [Como achar o driver no dump](#como-achar-o-driver-no-dump). O resultado é o
oposto do caso do GPIO:

```
Rip           ntoskrnl.exe+0x4F90B0     (base 0xFFFFF8059D800000)
stack         303 slots capturados
              0 (zero) frames fora do ntoskrnl.exe
param1        0x618                     subtipo do INTERNAL_POWER_ERROR
param2        0xFFFF920BA332F810        mesma regiao do stack, +183 MB
param3        0xFFFFBA014701D040        outra regiao
```

**Não há driver de terceiro no stack.** No `0x133` o parser entregou `amdgpio2` e `msgpioclx` em
seis frames; aqui os 303 slots são todos do kernel. A falha está no caminho de energia do próprio
`ntoskrnl`, que é o que se espera quando o kernel detecta um estado de energia inconsistente
imposto pela plataforma — e não quando um driver trava.

Isso **reforça** a leitura de firmware para o Problema 3 e é o argumento a favor de atacar pela
BIOS (teste 4) em vez de por driver.

> **O limite honesto:** um dump de triagem guarda só a pilha da thread que bugcheckou. O `0xA0`
> costuma ser levantado por um componente diferente do que está com o IRP de energia pendente, e
> essa outra thread não está aqui. Quem teria isso é o `MEMORY.DMP` de 3,21 GB, com todas as
> threads. Não foi analisado: o esforço é grande e o teste 4 é gratuito e mira o mesmo alvo. Se o
> teste 4 falhar, o `MEMORY.DMP` passa a ser o próximo passo — ele continua em `C:\Windows`.
| `Kernel-Power 41` no boot | sim | sim |

**Não houve bugcheck**, mas isso não quer dizer que não há rastro. O `Event 41` traz
`BugcheckCode=0`, `PowerButtonTimestamp=0`, `SleepInProgress=0` — sem BSOD e sem `MEMORY.DMP`.
O que existe é um **live dump**, e nos dois casos ele é *a última coisa que a máquina fez* antes
de congelar.

> **Erro que custou caro aqui: listar `C:\Windows\LiveKernelReports` sem ser Administrador.**
> A pasta exige elevação. Sem ela o `Get-ChildItem` lança *"acesso ao caminho foi negado"* — mas
> com `-ErrorAction SilentlyContinue`, que é o reflexo de quem está varrendo várias pastas, o erro
> some e **o resultado é indistinguível de pasta vazia**. Uma versão anterior deste guia concluiu
> daí que "não havia nada para analisar" e travou a investigação do Problema 3 numa hipótese não
> testável. Havia oito dumps na pasta.
>
> Não suprima o erro numa checagem cuja conclusão é "não existe nada aqui": rode elevado e sem
> `-EA SilentlyContinue`, para que a diferença entre *vazio* e *sem permissão* apareça.

Os três congelamentos em uso que deixaram rastro têm **o mesmo código e a mesma pilha**:

```
0x193 (VIDEO_DXGKRNL_LIVEDUMP), subcodigo 0x810, contexto System

  dxgkrnl.sys+0xc60e0
  dxgkrnl.sys+0x196c70
  dxgkrnl.sys+0x196ec4
  dxgkrnl.sys+0x196de0
```

| Arquivo | Quando | Corresponde a |
|---|---|---|
| `WATCHDOG-20260808-2245.dmp` | 08/08 22:45:01 | queda em uso de 08/08 |
| `WATCHDOG-20260822-1314.dmp` | 22/08 13:14:50 | congelamento 1 |
| `WATCHDOG-20260822-1452.dmp` | 22/08 14:52:07 | congelamento 2 |

Não é o `amdgpio2` do Problema 2: a pilha é do **kernel do DirectX**, não do GPIO. E em 07/08 há
dois live dumps `0x141` (VIDEO_ENGINE_TIMEOUT_DETECTED) cujo `param2` cai dentro do
`amdkmdag.sys` — o driver de vídeo da AMD nomeado diretamente. O Problema 3 tem assinatura de
stack gráfico.

> **Nem todo live dump é falha.** O `WATCHDOG-20260825-1400.dmp` também é `0x193`, mas com
> subcódigo `0x815`, pilha em `watchdog.sys` e horário batendo no minuto com a instalação do
> `amdkmdag.sys`. É reset de display durante troca de driver — compare **subcódigo e pilha**,
> não só o código do bugcheck.

Para conferir isso no seu caso (**PowerShell como Administrador**):

```powershell
Get-ChildItem C:\Windows\LiveKernelReports -Recurse -File |
  Select-Object LastWriteTime, Length, FullName

Get-WinEvent -FilterHashtable @{LogName='System'; Id=41} -MaxEvents 5 | ForEach-Object {
  $x = [xml]$_.ToXml(); $h = @{}
  $x.Event.EventData.Data | ForEach-Object { $h[$_.Name] = $_.'#text' }
  [pscustomobject]@{ Quando = $_.TimeCreated; Bugcheck = $h['BugcheckCode']
                     PowerBtn = $h['PowerButtonTimestamp']; Sleep = $h['SleepInProgress'] }
} | Format-Table -AutoSize
```

O código do bugcheck de um live dump está no offset `0x38` do arquivo, e os quatro parâmetros
em `0x40` — dá para triar a pasta inteira sem abrir dump nenhum:

```powershell
Get-ChildItem C:\Windows\LiveKernelReports -Recurse -Filter *.dmp | ForEach-Object {
  $fs = [IO.File]::OpenRead($_.FullName); $b = New-Object byte[] 0x48
  $null = $fs.Read($b, 0, 0x48); $fs.Close()
  [pscustomobject]@{ Arquivo = $_.Name
                     Bugcheck = '0x{0:x}' -f [BitConverter]::ToUInt32($b, 0x38)
                     Sub      = '0x{0:x}' -f [BitConverter]::ToUInt64($b, 0x40) }
} | Format-Table -AutoSize
```

> **`Bugcheck=0` no `Event 41` é informação, não ausência de informação.** Quer dizer que o
> congelamento foi duro o bastante para o caminho de crash não rodar, o que exclui a família
> inteira de falhas que produzem BSOD. **Mas não exclui procurar dump** — o live dump é gravado
> por outro caminho, antes do congelamento fechar, e é justamente ele que sobrou aqui.

#### O que já está descartado

- **Não é suspensão.** Esta placa não suporta **nenhum** estado de baixo consumo. O
  `powercfg /a` responde S1, S2, S3, hibernação e S0-idle todos com *"o firmware do sistema não
  oferece suporte"*. A máquina não tem como suspender, então não pode travar suspendendo.
- **Não é erro de hardware reportado.** Zero eventos WHEA, zero erros de storage, ambos os SSDs
  em `Healthy`.
- **Não é um aplicativo.** Nada de anormal no log de Aplicativo nas horas em volta. E o
  `WaitToKillServiceTimeout` de 5 s já descarta serviço em modo usuário, como no Problema 2.

> **Cuidado ao datar a morte pelo log `System` sozinho.** Na queda de 26/08/2026 o `System` para
> às 14:13:03, mas o log `Application` continua até **14:21:00** — oito minutos a mais de vida.
> O `-History` marca essa hora com `~` justamente porque ela é inferida; para saber quando a
> máquina realmente morreu, olhe todos os logs:
>
> ```powershell
> Get-WinEvent -FilterHashtable @{LogName='Application','System','Setup'
>   StartTime=[datetime]'2026-08-26 14:00'; EndTime=[datetime]'2026-08-26 15:17'} |
>   Sort-Object TimeCreated | Select-Object -Last 5
> ```

#### A hipótese principal: a transição de energia do monitor

Como não há suspensão possível e o plano de energia é o "Desempenho Máximo" (disco nunca
desliga, ASPM desligado na tomada), sobra **uma única** transição de energia com o PC bloqueado
e ocioso: **o monitor desligando** — `VIDEOIDLE = 900 s`, 15 minutos. Isso encaixa com o
sintoma de travar depois de ~30 minutos bloqueado.

Confira o que o seu plano faz no ocioso:

```powershell
powercfg /a
powercfg /q SCHEME_CURRENT SUB_VIDEO
powercfg /q SCHEME_CURRENT SUB_DISK
powercfg /q SCHEME_CURRENT SUB_PCIEXPRESS
```

O live dump reforça essa direção: a pilha é toda de `dxgkrnl`, e uma transição de energia de
display é exatamente o que faz o `dxgkrnl` conversar com o driver de vídeo em modo kernel.

> **Ressalva honesta:** a pilha diz *onde* o kernel estava, não *por quê*. O `dxgkrnl` ser o
> módulo não prova que o gatilho foi o `VIDEOIDLE`; prova que o stack gráfico estava envolvido.
> O `Kernel-Power 566` que aparece pouco antes dos travamentos é evento rotineiro (4 a 28 por dia
> nesta máquina) e **não prova causalidade** — ele é só a última coisa logada porque a máquina
> estava ociosa. O que é sólido: morreu ociosa e bloqueada, sem pedido de desligamento, com o
> `dxgkrnl` capturando um live dump no mesmo minuto.

#### Testes, do mais barato ao mais caro

**1. Eliminar a transição de display.** Um comando, reversível, e decide a hipótese acima:

```powershell
powercfg /setacvalueindex SCHEME_CURRENT SUB_VIDEO VIDEOIDLE 0
powercfg /setactive SCHEME_CURRENT
```

Desligue o monitor pelo botão dele ao sair. Use a máquina uma semana com a mesma rotina e
compare o placar do `-History`. Para reverter, troque `0` por `900`.

**2. Reverter o driver GPIO da AMD.** Vale mesmo tendo sido levantado para o Problema 2: o
GPIO participa do tratamento de eventos ACPI, que é exatamente o que uma transição de energia
de display exercita. Ver [o stack GPIO](#causa-identificada-nesta-máquina-o-stack-gpio-da-amd).

```powershell
Get-CimInstance Win32_PnPEntity | Where-Object Name -match 'GPIO' | ForEach-Object {
  $d = Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceID -eq $_.PnPDeviceID
  [pscustomobject]@{ HWID = $_.PNPDeviceID; Versao = $d.DriverVersion; Data = $d.DriverDate }
}
```

**3. Instrumentar antes do próximo travamento.** Nem todo congelamento deixa live dump — dos
sete desta máquina, três deixaram. O instrumento que fecha a lacuna é o `CrashOnCtrlScroll`: com
ele ligado, **Ctrl
direito + ScrollLock duas vezes** força um bugcheck com dump durante o travamento — o que
nomearia o driver culpado. Depende do teclado ainda responder, o que num congelamento duro pode
não acontecer, mas é barato tentar.

```powershell
.\scripts\Enable-Diagnostics.ps1 -FullDump -CrashKey
```

O `-CrashKey` liga o `CrashOnCtrlScroll`; o `-FullDump` garante que o bugcheck forçado gere
arquivo. Reinicie para valer. Reverte com `-Revert`.

> **Por que os dois juntos.** Nesta máquina o `CrashDumpEnabled` já era `7` (automático), mas
> com **pagefile de 4864 MB para 32 GB de RAM** — daí o `volmgr Event 46` *"Falha na
> inicialização do despejo de memória"* nos boots. O despejo estava configurado e mesmo assim
> não sairia. O `-FullDump` agora cria um arquivo de despejo dedicado, que contorna o pagefile.

Para conferir como está o seu:

```powershell
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl' |
  Select-Object CrashDumpEnabled, DumpFile, DedicatedDumpFile, DumpFileSize
Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize
```

**4. O SSD de boot.** Nesta máquina é um `HS-SSD-FUTURE Lite 1024G`, NVMe econômico sem DRAM.
Drive barato que cai em estado de baixo consumo no ocioso e não volta é causa clássica de
congelamento sem bugcheck que só sai com corte de energia. Fica por último porque os testes
1 e 2 são muito mais baratos, não porque é improvável.

```powershell
Get-Partition -DriveLetter C | Get-Disk | Select-Object FriendlyName, FirmwareVersion, BusType
```

### O boot que não deixa log (Problema 4)

Sintoma: você liga, a tela fica preta ou o PC parece morto, e só um novo corte de energia
resolve. Depois, quando finalmente sobe, **o log de eventos não tem nada** sobre a tentativa que
falhou. É por isso que este problema demorou tanto a ser notado: todas as ferramentas que olham
o log de eventos — o `-History` deste repositório inclusive — são cegas para ele.

#### Como contar os boots que falharam

O que enxerga esses boots é o `bootstat.dat`, que o carregador do Windows atualiza a **cada
tentativa de boot**, tenha ela dado certo ou não. O `Kernel-Boot Event 20` publica esse contador:

```powershell
Get-WinEvent -FilterHashtable @{LogName='System'
  ProviderName='Microsoft-Windows-Kernel-Boot'; Id=20} | Sort-Object TimeCreated | ForEach-Object {
  $x = [xml]$_.ToXml(); $h = @{}
  $x.Event.EventData.Data | ForEach-Object { $h[$_.Name] = $_.'#text' }
  [pscustomobject]@{ Boot = $_.TimeCreated; BootId = [int]$h['LastBootId'] + 1
                     BootAnteriorOk = $h['LastBootGood']; DesligamentoOk = $h['LastShutdownGood'] }
} | Format-Table -AutoSize
```

O `BootId` é sequencial. **Todo buraco na sequência é um boot que aconteceu e não deixou log.**
Se entre dois boots registrados o número pula de 93 para 97, três tentativas morreram no meio.

Além do buraco, a própria linha acusa: `LastBootGood = false` quer dizer que o boot anterior foi
marcado como malsucedido pelo próprio Windows.

#### O que isso mostrou nesta máquina

```
17/08 12:03   69
18/08 12:34   70
19/08 19:32   71     <- 16 a 22/08: a sequencia limpa do KB5121003.
20/08 12:55   72        ZERO buracos. isso valida a metrica.
21/08 13:23   73
22/08 11:26   74
22/08 14:07   77   +2 falhos   (congelamento as 13:14)
...
25/08 12:08   85
26/08 12:27   91   +5 falhos   (travamento de desligamento as 22:22 de 25/08)
26/08 15:17   92
26/08 16:20   93
26/08 16:35   94
26/08 20:56   97   +2 falhos   (travamento de desligamento as 18:15)

total: 52 boots sem log  vs  45 boots com log
```

Duas leituras saem daí:

- **A métrica é confiável.** O período de 16 a 22/08, que o `-History` já mostrava como seis
  desligamentos limpos seguidos, tem **zero** buracos. Os buracos não são ruído: eles aparecem
  exatamente onde as outras falhas aparecem.
- **Toda falha dura é seguida de 1 a 5 boots que falham.** É a razão pela qual o
  [ciclo de energia](#o-ciclo-de-energia) precisa ser repetido às vezes — agora com número, e não
  com "às vezes precisa insistir".

#### O que morre nesses boots

Os boots falhos chegam longe: carregam o driver de vídeo e só então morrem. O rastro são live
dumps `0x144` (`BUGCODE_USB3_DRIVER`), com `USBXHCI.SYS` e `Wdf01000.sys` na pilha, gravados
**dentro dos buracos da sequência**:

| Arquivo | Quando | Boot com log seguinte |
|---|---|---|
| `USBXHCI-20260808-1131.dmp` | 08/08 11:31:52 | 08/08 12:29:05 |
| `USBXHCI-20260814-1202.dmp` | 14/08 12:02:39 | 14/08 12:06:08 |
| `USBXHCI-20260826-2049.dmp` | 26/08 20:49:32 | 26/08 20:56:37 |

O de 26/08 é o mais claro: dump às 20:49:32, e o `Kernel-General 12` do boot que deu certo só às
20:56:37. Sete minutos em que a máquina estava ligada, com drivers carregados, e o log de eventos
não registra absolutamente nada.

> **Por que o log fica vazio.** As gravações no `.evtx` são bufferizadas. Um boot que morre antes
> do primeiro flush perde tudo o que já tinha sido enfileirado — inclusive os eventos de
> `Kernel-Boot` que teriam datado a tentativa. O `bootstat.dat` sobrevive porque é escrito pelo
> carregador, antes de o kernel subir.

#### O que fazer

Não há correção conhecida separada aqui: o Problema 4 acompanha os Problemas 2 e 3 e some junto
com eles. O valor da contagem é ser **a medida mais sensível que existe nesta máquina** — 52
eventos contra 18 travamentos de desligamento. Ao testar qualquer mudança
([BIOS, IOMMU, driver](#isto-é-firmware-da-placa)), compare a contagem de buracos antes e depois:
ela reage antes do placar do `-History`.

### Tela preta de boot: "Seu dispositivo encontrou um problema" (SrtTrail.txt)

Esse é o cenário do **setup inicial**: VBS ativo colidindo com o NX recém-ligado. Se aparecer
o **Reparo de Inicialização**, recuse — escolha continuar para o Windows. Depois:

1. BIOS → `NX Mode → Disabled` → F10.
2. No Windows, PowerShell Administrador:
   ```powershell
   reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled /t REG_DWORD /d 0 /f
   bcdedit /set vsmlaunchtype off
   powercfg /h off
   ```
3. [Ciclo de energia](#o-ciclo-de-energia).
4. BIOS → `NX Mode → Enabled` → boot frio.
5. Aplique a [blindagem permanente](#etapa-5--blindagem-permanente-faça-uma-vez).

### RAM não fecha 3200 (volta pra 2667) ou não boota com XMP

Nesta placa o XMP às vezes não "treina" sozinho (o SPD do kit traz um `tRC 74` inflado). Se o
XMP Profile 1 não estabilizar:

- **Não insista em subir voltagem** — falha de treino não se resolve com voltagem de DRAM.
- Vá em `OC → AMD Overclocking → DDR and Infinity Fabric Frequency/Timings` e ajuste **ProcODT**
  (`DRAM Controller Configuration → ProcODT`), testando um por vez: **40 → 43.6 → 36.9 → 48 ohm**.
  Isto resolve a maioria dos "3200 não treina" em AM4.
- Mantenha **Memory Voltage 1.35V**.
- Se nada resolver, aceite **3000 ou 2933** manual — de 2667 pra 2933 já se pega a maior parte do
  ganho, com FCLK 1:1.

> Se você baixar a frequência da RAM permanentemente, ajuste o script:
> `.\scripts\Check-VirtHealth.ps1 -ExpectedRamMhz 2933`. Senão ele vai achar que a BIOS resetou.

> **Atenção:** com o hypervisor ligado, a RAM fica **muito** menos tolerante a instabilidade.
> Uma config "quase estável" que rodava sem Docker pode dar tela preta com o NX ligado.
> Se travar só depois de ligar o NX, teste com a RAM em 2667 para isolar.

### `systeminfo` ainda lista requisitos do Hyper-V

Se aparece o bloco "Requisitos do Hyper-V" com uma lista, o hypervisor **não** subiu. Quando ele
sobe, esse bloco vira "Um hipervisor foi detectado".

---

## VirtualBox e emuladores Android

Com o Hyper-V ligado (obrigatório para WSL2/Docker), ele é dono exclusivo do AMD-V. Outros
hipervisores só funcionam através da **Plataforma do Hipervisor do Windows (WHP)**, que roda
por cima do Hyper-V em vez de brigar por acesso direto.

```powershell
dism /online /enable-feature /featurename:HypervisorPlatform /all /norestart
```

Depois, [ciclo de energia](#o-ciclo-de-energia). Convive sem conflito com Hyper-V, WSL2 e Docker.

**Emulador Android:** no Ryzen, WHP não é opção, é o único caminho — o HAXM da Intel não existe
para AMD. O Android Emulator suporta WHPX oficialmente e roda bem.

**VirtualBox:** funciona sob WHP desde a série 6, com perda de desempenho perceptível. A
alternativa (desligar o Hyper-V para rodar nativo) mataria Docker e WSL2. Se as VMs forem
exigentes, considere migrá-las para o próprio Hyper-V, onde rodam nativas.

> **Alerta:** habilitar o WHP amplia o estrago do problema recorrente. Hoje um boot ruim derruba
> Docker e WSL2; com WHP no jogo derruba também o emulador e o VirtualBox, porque tudo depende do
> mesmo hipervisor subir. Resolva o travamento de desligamento antes de empilhar coisas em cima.

---

## Onde fica cada coisa nesta BIOS (mapa rápido)

| O que | Caminho |
|---|---|
| NX Mode | `Advanced → CPU Configuration → NX Mode` |
| SVM Mode | `Advanced → CPU Configuration → SVM Mode` |
| XMP / RAM 3200 | `OC → Memory Overclock → XMP → Profile 1` |
| Timings / ProcODT | `OC → AMD Overclocking → DDR and Infinity Fabric Frequency/Timings` |
| Memory Voltage | `OC → Memory Voltage` |
| PBO | `OC → AMD Overclocking → Precision Boost Overdrive` |
| IOMMU (para VM/passthrough) | `OC → AMD CBS → NBIO Common Options → IOMMU` |
| Above 4G / Resize BAR | `Advanced → PCI Subsystem Settings` |
| Versão da BIOS | `Main → Project Version` |

---

## Isto é firmware da placa?

A leitura mais provável, com o que há hoje: **o defeito é do firmware da placa, e o hypervisor é
o gatilho que o expõe.** Nem bug do Windows, nem bug de um driver isolado.

#### O que sustenta isso

- **Sobreviveu a duas instalações limpas do Windows e a uma troca de GPU entre fabricantes**
  (NVIDIA → AMD). Isso descarta estado do sistema operacional, sujeira de driver e o driver de
  vídeo como causa de fundo.
- **São três stacks de dispositivo sem relação entre si.** GPIO/ACPI no Problema 2, `dxgkrnl` no
  Problema 3, USB xHCI no Problema 4. Um bug de driver não atinge os três ao mesmo tempo. A única
  camada abaixo de todos é a plataforma: tabelas ACPI, roteamento de interrupção, IOMMU.
- **Os três são detectores de *timeout*.** `0x133` é watchdog de DPC, `0x193` é watchdog do
  `dxgkrnl`, `0x144` é timeout de comando do xHCI. Nenhum deles é "acesso inválido" — todos são
  "alguém demorou demais". Uma plataforma marginal só precisa de um empurrão para estourar o
  orçamento de latência dos três de uma vez.
- **Os três acontecem em transições de energia ou de inicialização**: desligamento para S5,
  monitor desligando com o PC ocioso, enumeração de dispositivos no boot. É território de
  firmware.
- **A placa já falha em firmware de forma comprovada e independente:** não suporta nenhum estado
  de baixo consumo e erra a gravação da variável UEFI `SBAT` em 100% dos boots. Ver
  [Notas honestas sobre esta placa](#notas-honestas-sobre-esta-placa).

Com o Hyper-V ativo, as interrupções e o DMA da partição raiz passam a ser mediados pelo
hypervisor, e o IOMMU entra no caminho. Isso adiciona latência a exatamente os caminhos que os
três watchdogs vigiam — o que explica a impressão de que "só acontece com virtualização ligada".

#### O que o log **não** prova

A frase "sem virtualização funciona perfeitamente" é plausível, mas **não está demonstrada aqui**.
Dos 45 boots registrados, 42 subiram com `HYPERVISORLAUNCHTYPE=AUTO`; os únicos 3 sem ele são os
boots de setup de 03/08, com a BIOS sendo mexida no meio. Não existe período de controle. Para
verificar de verdade:

```powershell
# em quais boots o hypervisor subiu
Get-WinEvent -FilterHashtable @{LogName='System'
  ProviderName='Microsoft-Windows-Kernel-Boot'; Id=27} | Sort-Object TimeCreated | ForEach-Object {
  $x = [xml]$_.ToXml()
  '{0}  {1}' -f $_.TimeCreated, ($x.Event.EventData.Data |
    Where-Object Name -eq 'LoadOptions').'#text'
}
```

**O experimento que decide:** `bcdedit /set hypervisorlaunchtype off`, uma semana de uso normal,
e depois compare **os buracos de `BootId`** (ver [Problema 4](#o-boot-que-não-deixa-log-problema-4))
e o placar do `-History`. Se os buracos forem a zero, a hipótese está confirmada. Reverte com
`bcdedit /set hypervisorlaunchtype auto`. Custo: uma semana sem Docker/WSL2.

#### Testes, do mais barato ao mais caro

Todos reversíveis. Faça **um de cada vez** e meça com a contagem de `BootId`, que é a métrica
mais sensível (52 eventos contra 18 travamentos).

**1. Tirar o IOMMU do hypervisor — sem mexer na BIOS.** Mantém Hyper-V, WSL2 e Docker
funcionando; só diz ao hypervisor para não programar o IOMMU. Se as tabelas `IVRS` da placa
forem o problema, isto resolve sem tocar em firmware.

```powershell
bcdedit /set hypervisoriommupolicy disable      # reverte: bcdedit /deletevalue hypervisoriommupolicy
```

**2. Trocar o escalonador do hypervisor.** O padrão no Windows cliente é o *root scheduler*, que
adiciona latência de agendamento à partição raiz — justamente o que estoura watchdog.

```powershell
bcdedit /set hypervisorschedulertype classic    # reverte: bcdedit /deletevalue hypervisorschedulertype
```

**3. BIOS: `IOMMU = Disabled`.** Mesmo alvo do teste 1, um nível abaixo. Fica em
`Advanced → AMD CBS → NBIO Common Options`. Só vale a pena se o teste 1 não mudou nada.

**4. BIOS: os dois ajustes clássicos de AM4 para travamento em ocioso.** Alvo direto do
Problema 3.

| Caminho | Ajuste |
|---|---|
| `Advanced → AMD CBS → CPU Common Options → Global C-state Control` | **Disabled** |
| `Advanced → AMD CBS → Power Supply Idle Control` | **Typical Current Idle** |

**5. BIOS: `ErP` / `Deep Sleep` desligado.** Afeta o power-off final para S5 — exatamente onde o
Problema 2 morre.

**6. Reverter o driver GPIO da AMD.** Continua valendo e continua não tendo sido feito nesta
máquina (`ACPI\AMDI0030` segue em `amdgpio2` 2.2.0.137). Ver
[o stack GPIO](#causa-identificada-nesta-máquina-o-stack-gpio-da-amd).

**7. BIOS nova.** Esta placa está em `AB5N1 0.03` (build 12/06/2025) com AGESA
`ComboAm4v2PI 1.2.0.Ca`, e não há utilitário de flash na interface. Fabricante pequeno: pode
simplesmente não existir versão mais nova. Fica por último pelo risco, não pela probabilidade.

> **Antes de qualquer um desses, ligue a instrumentação.** Sem ela o travamento não deixa nada
> para analisar — foi o que aconteceu com três dos quatro travamentos de 24 a 26/08.
>
> ```powershell
> .\scripts\Enable-Diagnostics.ps1 -FullDump -CrashKey
> ```
>
> Confira que pegou de verdade, porque parte disso só vale no próximo boot:
>
> ```powershell
> (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System').verbosestatus
> Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl' |
>   Select-Object CrashDumpEnabled, DedicatedDumpFile, DumpFileSize
> (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdhid\Parameters').CrashOnCtrlScroll
> ```

#### Resultado do teste 1 (27/08 – 06/09/2026): resolveu dois dos três

Janela de **10,6 dias**, 15 boots (`BootId 97 → 111`) e 14 desligamentos, com
`HYPERVISORIOMMUPOLICY=DISABLE` confirmado nas `LoadOptions` de **todos** os 15 — não só no
`bcdedit`.

| Problema | Linha de base | Na janela do teste | Veredito |
|---|---|---|---|
| 2 — travamento de desligamento | 18 travados em 44 (~41%) | **0 em 14** | **resolvido** |
| 4 — boot que não deixa log | 52 invisíveis contra 45 registrados | **0 buracos** em 15 boots | **resolvido** |
| 3 — congelamento com o PC ocioso | recorrente | **1 evento** (01/09) | **persiste** |

A janela passa a barra com folga. Ela precisava bater os 6,5 dias de silêncio de 16–22/08; deu
10,6 dias e o dobro dos desligamentos. Com a taxa de base, 14 desligamentos limpos seguidos
saem por acaso em cerca de **1 em 1600** — contra 1 em 8 dos primeiros quatro. E o `BootId`, que
era a métrica mais sensível (~1,15 boot invisível para cada registrado), ficou perfeitamente
sequencial de 97 a 111.

**Deixe o teste 1 aplicado.** Ele não é mais experimento; é a configuração que funciona.

##### O que sobrou: o congelamento ocioso, agora com dump

Em 01/09 a máquina caiu uma vez, e o padrão é o do Problema 3, não o do 2:

```
22:12:43  ultimo evento do System
22:16:49  ultimo sinal de vida (edgeupdate, log Application)
22:28:50  BUGCHECK 0xA0        <- SystemTime do proprio dump
   ...    28 min escrevendo 3,21 GB de MEMORY.DMP
22:56:42  maquina volta sozinha (AutoReboot=1)
```

A diferença é que desta vez **ela bugcheckou em vez de congelar em silêncio** — a instrumentação
ligada em 27/08 fez exatamente o que devia:

```
0x000000A0  INTERNAL_POWER_ERROR
  param1  0x618
  param2  0xffff920ba332f810
  param3  0xffffba014701d040
  param4  0x0
  dump    C:\WINDOWS\MEMORY.DMP
```

`0xA0` é **assinatura nova** — não é o `0x133` do desligamento, nem o `0x193`/`0x141` dos live
dumps, nem o `0x144` do USB. É um erro interno do subsistema de energia, e cai na mesma família
dos outros: um watchdog de transição de energia estourando com a máquina ociosa, que é a única
transição que sobra numa placa sem nenhum estado de baixo consumo.

##### Próximo teste: o 4, não o 2

A ordem original da lista partia do princípio de que os três problemas tinham a mesma causa. Não
têm: o IOMMU do hypervisor explicava o desligamento e o boot, e não explica o congelamento
ocioso. Pule os testes 2 e 3 — eles miram o mesmo alvo que o teste 1 já acertou — e vá direto
ao **teste 4** (`Global C-state Control = Disabled` e `Power Supply Idle Control = Typical
Current Idle`), que é o alvo direto do Problema 3.

Um evento em 10,6 dias é uma taxa baixa: a janela para avaliar o teste 4 precisa ser **maior**
que esta, não menor. Duas semanas sem congelamento é o mínimo para significar alguma coisa.

Para acompanhar a próxima janela, como Administrador:

```powershell
$ini = Get-Date '2026-08-27 01:38'
"=== janela: {0:dd/MM HH:mm} ate agora ({1:N1} dias) ===" -f $ini, ((Get-Date) - $ini).TotalDays

'--- desligamentos ---'
$ev = Get-WinEvent -FilterHashtable @{LogName='System'; Id=6006,13,12; StartTime=$ini} -EA SilentlyContinue |
      Where-Object { $_.ProviderName -in 'EventLog','Microsoft-Windows-Kernel-General' } | Sort-Object TimeCreated
$lim = 0; $trv = 0
for ($i=0; $i -lt $ev.Count; $i++) {
  if ($ev[$i].Id -ne 6006) { continue }
  $ok = $false
  for ($j=$i+1; $j -lt [Math]::Min($i+4,$ev.Count); $j++) {
    if ($ev[$j].Id -eq 13) { $ok = $true; break }
    if ($ev[$j].Id -eq 12) { break }
  }
  if ($ok) { $lim++ } else { $trv++ }
  '  {0}  {1}' -f $ev[$i].TimeCreated.ToString('dd/MM HH:mm'), $(if($ok){'limpo'}else{'TRAVOU'})
}
"  => $lim limpos, $trv travados"

'--- BootId (buraco = boot que nao deixou log) ---'
$ant = $null
Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-Kernel-Boot'; Id=20; StartTime=$ini} -EA SilentlyContinue |
  Sort-Object TimeCreated | ForEach-Object {
    $x=[xml]$_.ToXml(); $h=@{}; $x.Event.EventData.Data | ForEach-Object { $h[$_.Name]=$_.'#text' }
    $id=[int]$h['LastBootId']
    $gap = if ($ant -ne $null -and $id -ne $ant+1) { "  <== BURACO de $($id-$ant-1)" } else { '' }
    '  {0}  BootId={1}  BootAnteriorOk={2}{3}' -f $_.TimeCreated.ToString('dd/MM HH:mm'), $id, $h['LastBootGood'], $gap
    $ant=$id
  }

'--- dumps novos (exige Administrador) ---'
foreach ($p in 'C:\Windows\Minidump','C:\Windows\LiveKernelReports') {
  try {
    $n = @(Get-ChildItem $p -Recurse -File -EA Stop | Where-Object LastWriteTime -gt $ini)
    if ($n.Count) { $n | Select-Object LastWriteTime,Name | Format-Table -AutoSize }
    else { "  $p  ->  nenhum" }
  } catch { "  $p  ->  ERRO: $($_.Exception.Message)" }
}
```

O Problema 3 (congelamento ocioso) também não apareceu: todos os `Kernel-Boot Id=20` da janela
trazem `LastShutdownGood=true`, não há nenhum `Kernel-Power 41`, e as pastas de dump estão
paradas desde antes da mudança:

| Pasta | Arquivos | Mais recente |
|---|---|---|
| `C:\Windows\Minidump` | 3 | 24/08 10:26 — os bugchecks `0x133` do `amdgpio2` |
| `C:\Windows\LiveKernelReports` | 11 | 26/08 20:49 — ~5 h **antes** do teste começar |

Os live dumps se separam em duas famílias pelo nome, e isso é informação nova:

| Família | Qtd. | Datas |
|---|---|---|
| `WATCHDOG-*` | 7 | 07/08 (×3), 08/08, **22/08 (×2)**, 25/08 |
| `USBXHCI-*` | 4 | 08/08, 14/08, 15/08, **26/08 20:49** |

Os `USBXHCI-*` são a descoberta: o stack USB3 está gerando live dump **com a máquina de pé**, não
só no boot que falha. Até aqui o `0x144 BUGCODE_USB3_DRIVER` estava catalogado como assinatura do
[Problema 4](#o-boot-que-não-deixa-log-problema-4); estes quatro mostram o mesmo stack falhando e
se recuperando durante o uso normal — o de 26/08 20:49 sete minutos antes do boot que registrou
`LastBootGood=false`. Classificação pelo nome do arquivo, ainda não pelo conteúdo do dump.

Isso descarta a alternativa que mais atrapalha a leitura: **a via de captura está provada viva.**
Ela produziu 14 artefatos até cinco horas antes da mudança, então o silêncio desde 27/08 é
ausência de evento, não instrumentação quebrada.

> **Essa checagem exige Administrador, e checagem sem privilégio aqui mente.** As duas pastas
> *negam acesso* — não devolvem vazio. Um `-ErrorAction SilentlyContinue` engole o
> `PermissionDenied` e o resultado fica idêntico a "nada encontrado". Foi assim que uma análise
> anterior concluiu que o Problema 3 não deixava rastro, quando havia 11 dumps na pasta. Use
> uma consulta que distinga os casos:
>
> ```powershell
> foreach ($p in 'C:\Windows\Minidump','C:\Windows\LiveKernelReports') {
>   if (-not (Test-Path $p)) { "$p  ->  PASTA NAO EXISTE"; continue }
>   try {
>     $f = Get-ChildItem $p -Recurse -File -ErrorAction Stop
>     "{0}  ->  LIDA OK, {1} arquivo(s) no total" -f $p, @($f).Count
>     if ($f) { "   mais recente: " + ($f | Sort-Object LastWriteTime | Select-Object -Last 1).LastWriteTime }
>   } catch { "{0}  ->  ERRO: {1}" -f $p, $_.Exception.Message }
> }
> ```

---

## Notas honestas sobre esta placa

- A interface da BIOS é enxuta e os menus AGESA vêm "crus" (o XMP aparece dentro de
  *Memory Overclock*, não como "DOCP"; timings ficam no submenu AMD Overclocking).
- **Não existe utilitário de flash de BIOS na interface gráfica.** O flash, se necessário, é feito
  por método externo — confirme que a versão nova é **maior** que a sua (`Main → Project Version`)
  para não arriscar brick à toa.
- **O firmware falha ao gravar variável UEFI em todo boot.** O log registra
  `Kernel-Boot Id=292: "Falha ao atualizar o valor SBAT no FW"` em 100% dos boots, bons e ruins.
  O Windows tenta escrever a variável SBAT na NVRAM e a placa recusa. É evidência independente de
  que o tratamento de variáveis UEFI aqui é frágil — e combina com a placa reportar NX errado
  depois de um corte de energia sujo.
- **A placa não suporta nenhum estado de baixo consumo.** O `powercfg /a` recusa S1, S2, S3,
  hibernação e S0-idle, todos com *"o firmware do sistema não oferece suporte"*. Consequências
  práticas: não adianta procurar bug de suspensão, e a única transição de energia que sobra com
  o PC ocioso é o monitor desligando — ver
  [Congelamento com o PC ocioso](#congelamento-com-o-pc-ocioso-tela-preta).
- **O NX quebrando após troca de CPU** é esperado: a troca reseta a BIOS aos defaults. Esse caso
  é real e o script vai acusar `[BIOS]` (porque o XMP cai junto). É diferente da quebra
  recorrente do dia a dia.
- ARGB (header JARGB): controlado pelo **software da SOYO** — OpenRGB/SignalRGB não reconhecem
  o controlador.

---

## Scripts

| Script | Altera o sistema? | Para quê |
|---|---|---|
| [`Check-VirtHealth.ps1`](scripts/Check-VirtHealth.ps1) | Não | Diagnóstico. Diz se é caso de ciclo de energia ou de BIOS; com `-History`, separa desligamento travado de queda em uso |

> **O `-History` não enxerga o [Problema 4](#o-boot-que-não-deixa-log-problema-4).** Ele lê o log
> de eventos, e um boot que falha antes do primeiro flush não deixa nada lá — nesta máquina são 52
> tentativas invisíveis contra 45 registradas. Para contá-las, use a consulta de `LastBootId` da
> seção do Problema 4.
| [`Enable-Diagnostics.ps1`](scripts/Enable-Diagnostics.ps1) | **Sim** (reversível com `-Revert`) | Liga `VerboseStatus`, retenção de log e, com `-FullDump`, dump de kernel com arquivo dedicado; com `-CrashKey`, o `CrashOnCtrlScroll` |

Ambos são escritos para Windows PowerShell 5.1 e detectam eventos por **ID + Provider**, nunca
por texto de mensagem — este Windows está em pt-BR e casar por string quebraria em outra
localização.

---

*Documento gerado a partir de sessões reais de troubleshooting. Ajuste conforme sua revisão de
BIOS/CPU mudar.*
