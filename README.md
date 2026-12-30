# 🛡️ Doutor PC 🇵🇹

![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE) ![Licença](https://img.shields.io/badge/Licen%C3%A7a-MIT-34D399)

**PT** | [EN](#english)

Otimização simples e transparente, adaptada ao seu PC. **Não apaga fotos, vídeos nem documentos.** Na limpeza, só remove ficheiros com mais de 2 dias nas pastas temporárias (não guarde lá nada importante).

| Perfil | O que faz |
|---|---|
| 🐢 Portátil antigo / HDD | Privacidade, menos serviços e efeitos, limpeza |
| ⚖️ Uso diário | Privacidade e limpeza |
| 🎮 Jogos | O anterior e Alto Desempenho (só em desktop) |
| 🧹 Limpar | Apenas temporários |

```mermaid
flowchart LR
A[Detetar PC] --> B[Confirmar] --> C[Ponto de restauro] --> D[Aplicar] --> E[Antes vs. depois]
E -.-> F[Desfazer]
```

## Testar no seu PC
Comece pela simulação, que não altera nada no sistema (só escreve o registo de texto):

    powershell -ExecutionPolicy Bypass -File .\DoutorPC.ps1 -DryRun

Sem `-DryRun`, o Windows pede permissão de administrador. Se o SmartScreen ou o bloqueio de scripts avisar, confirme primeiro a origem e leia o código.

## Publicar no GitHub
1. Em github.com escolha **New repository**, nome `DoutorPC`, **Public**.
2. **Add file → Upload files**: envie o `.ps1`, o `README.md` e o `LICENSE`; depois **Commit changes**.
3. Abra o `.ps1`, carregue em **Raw** e copie o endereço.

Executar (PowerShell como administrador):

    iex ((irm https://raw.githubusercontent.com/<UTILIZADOR>/<REPOSITORIO>/main/DoutorPC.ps1).TrimStart([char]0xFEFF))

Para atualizar, substitua o ficheiro no GitHub. O comando descarrega a versão mais recente (a cache pode demorar alguns minutos).

## Estrutura
    DoutorPC/
    ├── DoutorPC.ps1
    ├── README.md
    └── LICENSE

## Créditos
Inspirado na transparência do [WinUtil](https://github.com/ChrisTitusTech/winutil), de Chris Titus Tech. Projeto independente.

## English
Simple, transparent Windows 10/11 tuning (interface in European Portuguese). It does **not** delete photos, videos or documents; cleanup only removes files older than 2 days from temp folders.

- **Test:** run with `-DryRun` first.
- **Publish:** create a public repository, upload the three files, copy the **Raw** link.
- **Run:** use the `iex` command above in an administrator PowerShell.
- **Update:** replace the file on GitHub.
- **SmartScreen:** check the source and read the code before allowing it.

MIT License. Inspired by Chris Titus Tech’s WinUtil.
