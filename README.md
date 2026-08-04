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
| GPU | AMD RX 9060 XT (o guia também vale com NVIDIA — ver [suspeitos](#suspeitos-em-ordem)) |
| SO | Windows 11 Pro (25H2, build 26200.x) |

---

## São dois problemas diferentes

Este é o ponto que custou mais tempo para entender. Não confunda os dois:

**Problema 1 — configuração inicial.** Nesta placa o **NX Mode vem DESABILITADO de fábrica**.
Sem ele o hypervisor não sobe e o Docker falha com *"Virtualization support not detected"*,
mesmo com o SVM ligado. E ativar o NX com o VBS do Windows ainda ligado causa tela preta de
boot. Resolve-se uma vez, na ordem certa — é a seção [Setup do zero](#setup-do-zero-instalação-limpa).

**Problema 2 — a quebra que volta sempre.** Depois de configurado, o Docker morre de novo
periodicamente. **A causa não é o VBS ressuscitando, e quase nunca exige mexer na BIOS.**
É consequência de um desligamento que trava e é cortado na força. Ver
[Troubleshooting](#troubleshooting).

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

Use `-History` para ver quantos desligamentos travaram — é assim que se acompanha a causa raiz:

```powershell
.\scripts\Check-VirtHealth.ps1 -History
```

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

A correlação foi 100% consistente: todo Event 44 veio depois de um desligamento travado, e
nenhum desligamento limpo produziu Event 44.

</details>

### Travamento de desligamento (a causa raiz)

O gatilho de tudo. O Windows registra o pedido de desligamento (`Event 1074`) e nunca chega a
`109` + `13` — fica pendurado alguns minutos até você cortar na força. O próximo boot vem com
`Event 41` e, com frequência, `Event 44`.

Para medir:

```powershell
.\scripts\Check-VirtHealth.ps1 -History
```

Para investigar, ligue a instrumentação (exige Administrador):

```powershell
.\scripts\Enable-Diagnostics.ps1 -FullDump
```

Isso liga o `VerboseStatus` (a tela de desligamento passa a dizer **qual** componente está
segurando, em vez de só "Desligando..."), aumenta a retenção dos logs e muda o despejo para
dump de kernel.

#### Primeiro, elimine metade do espaço de busca

Antes de suspeitar de qualquer software, pergunte: **o problema sobreviveu a quê?**

Nesta máquina ele atravessou uma troca de GPU (NVIDIA RTX 5050 → AMD RX 9060 XT) e **duas
instalações limpas do Windows**. Isso descarta de uma vez o driver de vídeo, sujeira de driver,
deriva de registro e qualquer teoria de estado acumulado do sistema. Sobra o que não mudou:
placa-mãe e firmware, CPU, RAM, fonte, armazenamento, e o Hyper-V/WSL2 que você sempre instala.

Esse raciocínio vale mais que qualquer log. Faça-o primeiro.

#### Suspeitos, em ordem

1. **Instabilidade de RAM com o hypervisor ligado.** O suspeito mais forte, e o teste é grátis.

   Verifique o que a memória realmente é:

   ```powershell
   Get-CimInstance Win32_PhysicalMemory |
     Select-Object DeviceLocator, @{n='GB';e={$_.Capacity/1GB}},
       Speed, ConfiguredClockSpeed, Manufacturer, PartNumber
   ```

   `Speed` é a base JEDEC do SPD; `ConfiguredClockSpeed` é o que está rodando. Se o segundo é
   maior, você está em overclock — o XMP é overclock. Sinais de alerta: `Manufacturer` como
   `Unknown`, `PartNumber` vazio (SPD mal programado), ou módulos de 16 GB, que costumam ser
   dual-rank e são bem mais exigentes para o controlador do AM4 do que 8 GB.

   **Teste:** desligue o XMP, deixe em JEDEC, use a máquina alguns dias e compare o placar do
   `Check-VirtHealth.ps1 -History`. Se os travamentos zerarem, é a memória — e aí dá para
   recuperar frequência com calma via [ProcODT](#ram-não-fecha-3200-volta-pra-2667-ou-não-boota-com-xmp).

   > Ausência de erros em **WHEA não inocenta a RAM**: memória não-ECC de consumo não reporta
   > erro de bit por WHEA. Não conclua nada de um WHEA limpo.

2. **Teardown do WSL2/Hyper-V.** O outro grande constante de software. Teste `wsl --shutdown`
   antes de desligar. Faça isso **depois** do teste de RAM — os dois juntos se confundem.

3. **Fonte.** Uma fonte degradada explicaria travamento justamente na transição de energia.
   Só testável com uma sobressalente.

4. **Firmware da placa.** Esta BIOS falha em gravar a variável UEFI `SBAT` em *todo* boot
   (`Kernel-Boot Id=292`). É defeito real, mas não há utilitário de flash na interface — último
   recurso.

> **Não perca tempo com serviços de usuário.** O `WaitToKillServiceTimeout` desta máquina é de
> 5 segundos. Um travamento de vários minutos não pode ser um serviço em modo usuário — é
> driver ou hardware, em modo kernel.

> **Driver de vídeo: descartado aqui, mas verifique no seu caso.** Se os travamentos começaram
> logo depois de uma atualização de driver, o rollback (*Gerenciador de Dispositivos →
> Adaptadores de vídeo → Propriedades → Driver → Reverter Driver*) é um teste de um clique.
> Cuidado com um falso positivo: **numa instalação recente do Windows todos os drivers têm a
> mesma data**, então "o driver foi instalado pouco antes do problema" não significa nada. E ver
> dois pacotes do mesmo driver no DriverStore é normal — o Windows retém a versão anterior de
> propósito, para permitir o rollback.

5. **Bugcheck `0x133` (DPC_WATCHDOG_VIOLATION).** Se aparecer, é uma DPC que não completou.
   Precisa de WinDbg + `!analyze -v` sobre o dump para nomear o culpado — o minidump comum não
   guarda a lista de módulos em formato utilizável, por isso o `-FullDump`.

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
- **O NX quebrando após troca de CPU** é esperado: a troca reseta a BIOS aos defaults. Esse caso
  é real e o script vai acusar `[BIOS]` (porque o XMP cai junto). É diferente da quebra
  recorrente do dia a dia.
- ARGB (header JARGB): controlado pelo **software da SOYO** — OpenRGB/SignalRGB não reconhecem
  o controlador.

---

## Scripts

| Script | Altera o sistema? | Para quê |
|---|---|---|
| [`Check-VirtHealth.ps1`](scripts/Check-VirtHealth.ps1) | Não | Diagnóstico. Diz se é caso de ciclo de energia ou de BIOS |
| [`Enable-Diagnostics.ps1`](scripts/Enable-Diagnostics.ps1) | **Sim** (reversível com `-Revert`) | Liga `VerboseStatus`, retenção de log e dump de kernel |

Ambos são escritos para Windows PowerShell 5.1 e detectam eventos por **ID + Provider**, nunca
por texto de mensagem — este Windows está em pt-BR e casar por string quebraria em outra
localização.

---

*Documento gerado a partir de sessões reais de troubleshooting. Ajuste conforme sua revisão de
BIOS/CPU mudar.*
