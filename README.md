# Instalador do Engrama

O Engrama é uma memória persistente para qualquer IA. Este repositório tem só o instalador: o produto é distribuído
para quem tem um **código de acesso** (começa com `ENGA1`), enviado junto com a licença.

## Windows

Abra o PowerShell (não precisa ser como administrador) e rode:

```powershell
irm https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.ps1 | iex
```

Quando ele pedir, cole o código de acesso e tecle Enter. O código não aparece na tela.

## macOS e Linux

Precisa do Node.js 20 ou mais novo (por exemplo, pelo [nvm](https://github.com/nvm-sh/nvm)). Depois:

```bash
curl -fsSL https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.sh | bash
```

## O que o instalador faz

1. Confere o Node.js 20 ou mais novo. No Windows, se faltar, instala a versão LTS pelo `winget`.
2. Pede o código de acesso (sem mostrar na tela).
3. Guarda a credencial de download num arquivo temporário, que é apagado no fim, com ou sem erro. O seu `.npmrc`
   não é tocado.
4. Confere que cada pacote está acessível (e anota a versão de cada um) e confere o acesso e a licença com essa versão,
   antes de mexer em qualquer coisa. Se o acesso for recusado, nada na máquina mudou.
5. Para a Mente anterior, se houver, e remove do npm global o pacote antigo que fornece os mesmos comandos. Os seus
   dados, pastas e o Docker não são tocados.
6. Instala o Engrama e o DelegaAí nas versões conferidas no passo 4.
7. Traz as memórias da Mente anterior (quando ela é local), ativa a licença e conecta as suas IAs.

Repetir o comando é seguro: ele atualiza os pacotes e reconecta, sem copiar as memórias de novo.

## Instalação silenciosa (scripts e ferramentas de implantação)

Para instalar à mão, use o comando normal acima: o código é pedido sem aparecer na tela e não fica guardado em lugar
nenhum. A variável `ENGRAMA_ACESSO` existe para scripts e ferramentas de implantação, que a recebem do cofre de
segredos delas.

**Nunca digite o código numa linha de comando**, nem para preencher a variável: o PowerShell guarda tudo o que você
digita no arquivo de histórico (`ConsoleHost_history.txt`, do PSReadLine) e o bash guarda em `~/.bash_history`, em
texto puro.

No bash, a variável pode ser preenchida sem eco e sem passar pelo histórico:

```bash
read -rs ENGRAMA_ACESSO; export ENGRAMA_ACESSO
curl -fsSL https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.sh | bash
unset ENGRAMA_ACESSO
```

No PowerShell, leia o código de um arquivo protegido (só o seu usuário tem acesso, por exemplo salvo pelo Bloco de
Notas na sua pasta) e apague o arquivo depois:

```powershell
$env:ENGRAMA_ACESSO = (Get-Content -Raw 'C:\caminho\protegido\acesso.txt').Trim()
irm https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.ps1 | iex
Remove-Item Env:ENGRAMA_ACESSO
```

Se o código já foi digitado num prompt, ele ficou no histórico. Para tirar de lá:

- PowerShell: abra o arquivo indicado por `(Get-PSReadLineOption).HistorySavePath`, apague a linha com o código e
  salve; depois rode `Clear-History`.
- bash: `history -c` limpa a sessão atual; depois apague a linha do arquivo `~/.bash_history`.

O código de acesso é pessoal: não o publique nem o cole em lugares compartilhados.

## Depois de instalar

- Atualizar: `engrama atualizar`.
- Em cada projeto, rode `delegaai init` na pasta do projeto.
- O painel fica em http://127.0.0.1:7474/painel.

## Se algo der errado

Cada etapa mostra uma linha. Em caso de falha, o instalador diz o que falhou, se algo mudou e como retomar; na maioria
das vezes basta rodar o mesmo comando de novo. Se ele disser "acesso inválido ou credencial trocada", peça um código
novo.

Para ler o script antes de rodar (recomendado), abra o `install.ps1` ou o `install.sh` deste repositório. Para rodar
uma cópia baixada no Windows PowerShell 5.1, use `Get-Content -Raw -Encoding UTF8 .\install.ps1 | iex` (assim os
acentos das mensagens aparecem certos).
