# Guia: Docker + Virtualização + RAM 3200 na SOYO SY-YL B550M ARGB

![Motherboard](https://img.shields.io/badge/Motherboard-SOYO_SY--YL_B550M_ARGB-blue)
![OS](https://img.shields.io/badge/OS-Windows_11-0078D4)
![License](https://img.shields.io/badge/License-MIT-yellow.svg)

Guia de configuração para habilitar Docker Desktop (WSL2 / Hyper-V), virtualização (SVM),
NX Mode e memória a 3200 MHz nesta placa-mãe específica. Escrito depois de resolver, na
marra, o problema de "Falha na inicialização do hipervisor" (Event ID 44).

> **Se você só quer resolver rápido:** pule para [Setup do zero (instalação limpa)](#setup-do-zero-instalação-limpa).
>
> **Se o Docker parou de funcionar depois de trocar peça ou resetar a BIOS:** vá direto para
> [Troubleshooting](#troubleshooting) → "Docker quebrou após troca de hardware / reset de BIOS".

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
| RAM | 2×8 GB DDR4, perfil XMP 3200 MHz (16-18-18-38, 1.35V) |
| SO | Windows 11 Pro (25H2, build 26200.x) |

---

## O problema, em uma frase

Nesta placa, o **NX Mode vem DESABILITADO de fábrica**. Sem ele, o hypervisor do Windows
não sobe, e o Docker Desktop falha com *"Virtualization support not detected"* — mesmo com
o SVM (virtualização AMD) já ligado.

O log do Windows mostra o sintoma exato:

```
Event ID 44 (Microsoft-Windows-Hyper-V-Hypervisor):
"Falha na inicialização do hipervisor; O recurso Sem Execução (NX)
 não está presente ou não está habilitado no BIOS."
```

Ao contrário do que muita gente diz, **esta placa AMD TEM sim um toggle de NX** na BIOS.
Fica escondido em `Advanced → CPU Configuration → NX Mode`.

Mas ativar o NX sozinho não basta: com o NX ligado, o hypervisor finalmente sobe e colide
com o **VBS / Integridade de Memória** do Windows, causando tela preta de boot
(*"Seu dispositivo encontrou um problema e não pôde ser reparado"* → `SrtTrail.txt`).
Por isso o VBS precisa ser desligado **antes** de ativar o NX.

---

## Ordem correta (importante)

A sequência importa. Fazer fora de ordem é o que causa a tela preta de boot:

1. Desligar o **VBS / Integridade de Memória** no Windows (com o NX ainda desligado).
2. Desligar hibernação / Fast Startup (`powercfg /h off`).
3. **Desligamento frio** (não reiniciar).
4. Só então ligar o **NX Mode** na BIOS.
5. Boot frio → testar Docker.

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

Espere ~10 segundos com a fonte ligada e ligue no botão.

> **Por que frio e não reiniciar?** A redetecção do NX pelo hypervisor exige um POST completo.
> "Reiniciar" preserva estado da plataforma e **não** funciona aqui. `shutdown /s /t 0` com o
> Fast Startup já desligado (`powercfg /h off`) faz o desligamento real.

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

Isto trava o VBS desligado pela interface gráfica. Sem isso, o Windows **reativa o VBS sozinho**
após troca de hardware ou grandes updates, e o NX quebra de novo.

### Etapa 6 — Verificação

```powershell
# Deve mostrar "Um hipervisor foi detectado" (e NÃO a lista de requisitos do Hyper-V)
systeminfo | Select-String "Hipervisor"

# Confirma que o VBS está off
bcdedit /enum '{current}' | Select-String "vsm"

# Confirma NX e hypervisor
bcdedit /enum '{current}' | Select-String "nx|hypervisor"

# Teste final
docker run hello-world
```

No Docker Desktop, confirme em **Settings → General** que **"Use WSL 2 based engine"** está marcado.

---

## Bloco único (copiar e colar)

Para instalação limpa, com o VBS/NX já entendidos, este é o bloco completo de comandos do
Windows (PowerShell **Administrador**). Rode, depois faça `shutdown /s /t 0` e ligue o NX na BIOS.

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

## Troubleshooting

### Docker quebrou após troca de hardware / reset de BIOS

**Sintoma:** tudo funcionava, você trocou o CPU (ou resetou a BIOS / F9 Optimized Defaults), e
agora com o NX ligado o Windows dá tela preta de boot. Sem o NX, boota mas o Docker não funciona.

**Causa:** o reset/troca de peça reativa o **VBS** e o **Fast Startup**. É o VBS ressuscitando,
não o CPU novo.

**Correção (ciclo de recuperação):**

1. BIOS → `Advanced → CPU Configuration → NX Mode → **Disabled**` → F10.
2. Se cair no WinRE: **Continuar → Windows 11** (NÃO deixe o Reparo automático mexer).
3. No Windows, PowerShell Administrador:
   ```powershell
   reg add "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" /v Enabled /t REG_DWORD /d 0 /f
   bcdedit /set vsmlaunchtype off
   powercfg /h off
   ```
4. `shutdown /s /t 0` (frio).
5. BIOS → `NX Mode → Enabled` (+ confirme SVM e XMP) → boot frio.
6. Aplique a [blindagem permanente](#etapa-5--blindagem-permanente-faça-uma-vez) para não repetir.

### Tela preta de boot: "Seu dispositivo encontrou um problema" (SrtTrail.txt)

É quase sempre VBS ativo colidindo com o NX recém-ligado. Siga o ciclo de recuperação acima.
Se aparecer o **Reparo de Inicialização**, recuse — ele já falhou e só pode piorar; escolha
continuar para o Windows.

### RAM não fecha 3200 (volta pra 2667) ou não boota com XMP

Nesta placa o XMP às vezes não "treina" sozinho (o SPD do kit traz um `tRC 74` inflado). Se o
XMP Profile 1 não estabilizar:

- **Não insista em subir voltagem** — falha de treino não se resolve com voltagem de DRAM.
- Vá em `OC → AMD Overclocking → DDR and Infinity Fabric Frequency/Timings` e ajuste **ProcODT**
  (`DRAM Controller Configuration → ProcODT`), testando um por vez: **40 → 43.6 → 36.9 → 48 ohm**.
  Isto resolve a maioria dos "3200 não treina" em AM4.
- Mantenha **Memory Voltage 1.35V**.
- Se nada resolver, aceite **3000 ou 2933** manual — de 2667 pra 2933 já se pega a maior parte do
  ganho, com FCLK 1:1. Não vale ter travamento aleatório por 2% de FPS.

> **Atenção:** com o hypervisor/VBS ligado, a RAM fica **muito** menos tolerante a instabilidade.
> Uma config de RAM "quase estável" que rodava sem Docker pode dar tela preta com o NX ligado.
> Se travar só depois de ligar o NX, teste com a RAM em 2667 para isolar.

### `systeminfo` ainda lista requisitos do Hyper-V

Se aparece o bloco "Requisitos do Hyper-V" com uma lista, o hypervisor **não** subiu. Quando ele
sobe, esse bloco vira a linha "Um hipervisor foi detectado". Verifique NX na BIOS e se o
desligamento foi frio de verdade (`powercfg /h off` aplicado).

### Onde fica cada coisa nesta BIOS (mapa rápido)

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
- **Não existe utilitário de flash de BIOS na interface gráfica** (nem em Advanced, nem em
  Save & Exit). O flash, se necessário, é feito por método externo — procure o vídeo/tutorial
  específico da SOYO B550M ARGB antes de tentar, e confirme que a versão nova é **maior** que a
  sua (`Main → Project Version`) para não arriscar brick à toa.
- O **NX quebrando após troca de CPU** é comportamento esperado aqui: a troca reseta a BIOS aos
  defaults (NX volta a Disabled) e o Windows reavalia o Device Guard (VBS volta). Guarde este
  documento justamente para esses momentos.
- ARGB (header JARGB): nesta placa, controlado pelo **software da SOYO** — não precisa de flash
  de BIOS, e OpenRGB/SignalRGB não reconhecem o controlador.

---

*Documento gerado a partir de uma sessão real de troubleshooting. Ajuste conforme sua revisão de
BIOS/CPU mudar.*