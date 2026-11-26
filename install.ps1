# Instalador do Engrama para Windows (PowerShell 5.1 ou mais novo).
#
#   irm https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.ps1 | iex
#
# Instalação silenciosa: defina $env:ENGRAMA_ACESSO com o código de acesso antes de rodar.
#
# Etapas, nesta ordem (cada uma mostra uma linha; em falha, o que falhou, se algo mudou e como retomar):
#   1. Node.js 20 ou mais novo (instala pelo winget se faltar).
#   2. Código de acesso ENGA1 (de ENGRAMA_ACESSO ou digitado sem aparecer na tela).
#   3. Credencial de download num arquivo npm temporário (o .npmrc da pessoa não é tocado; apagado no fim).
#   4. Confere que cada pacote está acessível (npm view, anota a versão) e o acesso com o verificar-acesso dessa
#      versão. Até aqui nada na máquina muda.
#   5. Para os daemons e tira do npm global o pacote antigo que fornece os mesmos comandos (dados e Docker ficam).
#   6. Instala @sevinicius/engrama e @sevinicius/delegaai nas versões vistas na etapa 4.
#   7. engrama instalar-acesso: transfere a Mente antiga local, ativa a licença e conecta as IAs.
#
# O código vai para os comandos só pela entrada padrão: nunca como argumento (apareceria na lista de processos)
# nem na tela. Arquivo em UTF-8 sem BOM: com BOM, o irm | iex quebraria o primeiro comando.

$engramaResultado = & {
    $ErrorActionPreference = 'Stop'
    $COMANDO = 'irm https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.ps1 | iex'
    $PACOTES = @('@sevinicius/engrama', '@sevinicius/delegaai')

    # Trechos de Node (idênticos no install.sh; o teste do repositório confere). Sem aspas duplas: o PowerShell 5.1
    # as perde ao passar o argumento para o node.

    # Lê o código da entrada padrão, confere a credencial de distribuição contra a lista permitida (registro
    # https://npm.pkg.github.com, escopo @sevinicius, pacotes @sevinicius/nome, token só com letras, números, _ e -: a
    # mesma de scripts/licenca/acesso.cjs) e grava o npmrc em argv[1]. Pontas tiradas: as mesmas de formato.normalizarChave.
    # Sai 0 (gravou), 2 (código fora do formato), 3 (credencial inválida ou forjada) ou 4 (não gravou). Não imprime nada.
    $JsLerDist = @'
const fs = require('fs');
let texto = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (parte) => { texto += parte; });
process.stdin.on('end', () => {
  const REGISTRO = 'https://npm.pkg.github.com';
  const ESCOPO = '@sevinicius';
  const TOKEN = /^[A-Za-z0-9_-]+$/;
  const PACOTE = /^@sevinicius\/[a-z0-9][a-z0-9._-]*$/;
  const INVISIVEIS = /[\s\u200b-\u200d\ufeff]+/g;
  const ENVOLTURA = /^[\s\x22'\x60<>\u201c\u201d\u2018\u2019\u00ab\u00bb.,;:!?*()_[\]{}]+|[\s\x22'\x60<>\u201c\u201d\u2018\u2019\u00ab\u00bb.,;:!?*()_[\]{}]+$/g;
  const objeto = (x) => x !== null && typeof x === 'object' && !Array.isArray(x);
  const codigo = texto.replace(INVISIVEIS, '').replace(ENVOLTURA, '');
  const ponto = codigo.indexOf('.');
  const corpo = codigo.slice(ponto + 1);
  if (ponto < 0 || codigo.slice(0, ponto) !== 'ENGA1' || !/^[A-Za-z0-9_-]+$/.test(corpo)) process.exit(2);
  let carga = null;
  try { carga = JSON.parse(Buffer.from(corpo, 'base64url').toString('utf8')); } catch (_) { process.exit(2); }
  if (!objeto(carga) || carga.v !== 1 || !objeto(carga.dist)) process.exit(2);
  const { tipo, registro, escopo, token } = carga.dist;
  const pacotes = carga.pacotes;
  if (tipo !== 'npm' || registro !== REGISTRO || escopo !== ESCOPO) process.exit(3);
  if (typeof token !== 'string' || token.length > 1000 || !TOKEN.test(token)) process.exit(3);
  if (!Array.isArray(pacotes) || !pacotes.length || !pacotes.every((p) => typeof p === 'string' && PACOTE.test(p))) process.exit(3);
  try {
    fs.writeFileSync(process.argv[1], ESCOPO + ':registry=' + REGISTRO + '\n//npm.pkg.github.com/:_authToken=' + token + '\n', { mode: 0o600 });
  } catch (_) { process.exit(4); }
});
'@

    # Lê o JSON de `npm ls -g --json --depth=0` da entrada padrão e imprime, um por linha, os pacotes da pasta global
    # argv[1] (exceto @sevinicius/engrama) cujo package.json declara o comando mente-global ou engrama.
    $JsPacotesAntigos = @'
const fs = require('fs');
const path = require('path');
let texto = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (parte) => { texto += parte; });
process.stdin.on('end', () => {
  const NOME = /^(@[a-z0-9][a-z0-9._~-]*\/)?[a-z0-9][a-z0-9._~-]*$/;
  let dependencias = {};
  try { dependencias = JSON.parse(texto).dependencies; } catch (_) { dependencias = {}; }
  if (!dependencias || typeof dependencias !== 'object' || Array.isArray(dependencias)) dependencias = {};
  const antigos = [];
  for (const nome of Object.keys(dependencias)) {
    if (nome === '@sevinicius/engrama' || !NOME.test(nome)) continue;
    let pacote = null;
    try { pacote = JSON.parse(fs.readFileSync(path.join(process.argv[1], nome, 'package.json'), 'utf8')); } catch (_) { continue; }
    const bin = pacote && pacote.bin;
    const comandos = typeof bin === 'string' ? [nome.split('/').pop()] : (bin && typeof bin === 'object' ? Object.keys(bin) : []);
    if (comandos.includes('mente-global') || comandos.includes('engrama')) antigos.push(nome);
  }
  if (antigos.length) process.stdout.write(antigos.join('\n') + '\n');
});
'@

    function Write-Etapa([int]$Numero, [string]$Texto) {
        Write-Host ('[{0}/7] {1}' -f $Numero, $Texto) -ForegroundColor Cyan
    }

    function Write-Falha([string]$OQue, [string]$Situacao, [string]$Retomar) {
        Write-Host ''
        Write-Host ('Falhou: ' + $OQue) -ForegroundColor Red
        if ($Situacao) { Write-Host $Situacao -ForegroundColor Yellow }
        if ($Retomar) { Write-Host ('Para retomar: ' + $Retomar) }
    }

    # Roda um programa nativo. O PowerShell 5.1 não para em código de saída de programa nativo (nem com 'Stop') e,
    # com 'Stop', transforma stderr redirecionado em erro: por isso 'Continue' aqui e o código de saída devolvido.
    # -Entrada vai pela entrada padrão (nunca como argumento). Sem -Capturar a saída vai para a tela e volta só o código.
    function Invoke-Nativo {
        param([string]$Programa, [string[]]$Argumentos = @(), [string]$Entrada, [switch]$Capturar)
        $ErrorActionPreference = 'Continue'
        $temEntrada = $PSBoundParameters.ContainsKey('Entrada')
        if ($Capturar) {
            if ($temEntrada) { $saida = $Entrada | & $Programa @Argumentos 2>$null } else { $saida = & $Programa @Argumentos 2>$null }
            return [pscustomobject]@{ Codigo = $LASTEXITCODE; Saida = (@($saida) -join "`n") }
        }
        if ($temEntrada) { $Entrada | & $Programa @Argumentos | Out-Host } else { & $Programa @Argumentos | Out-Host }
        return $LASTEXITCODE
    }

    function Get-VersaoNode {
        $node = Get-Command 'node.exe' -ErrorAction SilentlyContinue
        if (-not $node) { return 0 }
        $r = Invoke-Nativo -Programa $node.Source -Argumentos @('-v') -Capturar
        if ($r.Codigo -eq 0 -and $r.Saida -match 'v(\d+)\.') { return [int]$Matches[1] }
        return 0
    }

    function Update-CaminhoDaSessao {
        $maquina = [Environment]::GetEnvironmentVariable('Path', 'Machine')
        $usuario = [Environment]::GetEnvironmentVariable('Path', 'User')
        $env:Path = (@($maquina, $usuario) | Where-Object { $_ }) -join ';'
    }

    # O código só existe em memória: SecureString -> BSTR -> texto, e o BSTR é zerado logo em seguida.
    function Read-CodigoAcesso {
        if ($env:ENGRAMA_ACESSO) { return $env:ENGRAMA_ACESSO }
        $seguro = Read-Host -Prompt 'Cole o código de acesso e tecle Enter (ele não aparece na tela)' -AsSecureString
        $ponteiro = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($seguro)
        try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ponteiro) }
        finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ponteiro)
            $seguro.Dispose()
        }
    }

    function Install-Engrama {
        Write-Host ''
        Write-Host 'Instalador do Engrama' -ForegroundColor Green
        Write-Host ''

        # 1. Node.js
        Write-Etapa 1 'Conferindo o Node.js (precisa da versão 20 ou mais nova)...'
        $maior = Get-VersaoNode
        if ($maior -lt 20) {
            $winget = Get-Command 'winget.exe' -ErrorAction SilentlyContinue
            if (-not $winget) {
                Write-Falha 'o Node.js 20 ou mais novo não foi encontrado e o winget não está disponível para instalá-lo.' 'Nada foi alterado.' ('instale o Node.js LTS por https://nodejs.org, abra um PowerShell novo e rode de novo: ' + $COMANDO)
                return 1
            }
            if ($maior -gt 0) { Write-Host ('  Node.js {0} é antigo demais; instalando a versão LTS pelo winget...' -f $maior) }
            else { Write-Host '  Node.js não encontrado; instalando a versão LTS pelo winget...' }
            $codigoWinget = Invoke-Nativo -Programa $winget.Source -Argumentos @('install', '-e', '--id', 'OpenJS.NodeJS.LTS', '--accept-source-agreements', '--accept-package-agreements')
            Update-CaminhoDaSessao
            $maior = Get-VersaoNode
            if ($maior -lt 20) {
                Write-Falha ('o winget não deixou o Node.js 20 pronto (código {0}).' -f $codigoWinget) 'Nada do Engrama foi alterado.' ('feche e abra o PowerShell e rode de novo: ' + $COMANDO + '  (ou instale o Node.js LTS por https://nodejs.org)')
                return 1
            }
        }
        $node = (Get-Command 'node.exe').Source
        $comandoNpm = Get-Command 'npm.cmd' -ErrorAction SilentlyContinue
        $comandoNpx = Get-Command 'npx.cmd' -ErrorAction SilentlyContinue
        if (-not $comandoNpm -or -not $comandoNpx) {
            Write-Falha 'o npm não foi encontrado junto do Node.js.' 'Nada foi alterado.' ('reinstale o Node.js LTS (ele traz o npm), abra um PowerShell novo e rode de novo: ' + $COMANDO)
            return 1
        }
        $npm = $comandoNpm.Source
        $npx = $comandoNpx.Source
        Write-Host ('  Node.js {0} pronto.' -f $maior)

        $codigo = $null
        $pastaNpmrc = $null
        $empurrou = $false
        $skipAntes = $env:MENTE_SKIP_POSTINSTALL
        try {
            # 2. Código de acesso
            Write-Etapa 2 'Lendo o código de acesso...'
            try { $codigo = Read-CodigoAcesso }
            catch {
                Write-Falha 'não consegui ler o código de acesso neste terminal.' 'Nada foi alterado.' ('defina o código em $env:ENGRAMA_ACESSO e rode de novo: ' + $COMANDO)
                return 1
            }
            if (-not $codigo -or $codigo -notmatch '^\W*ENGA1\.') {
                Write-Falha 'isto não parece um código de acesso do Engrama (ele começa com ENGA1).' 'Nada foi alterado.' ('copie o código inteiro da mensagem que você recebeu e rode de novo: ' + $COMANDO)
                return 1
            }

            # 3. npmrc temporário (fora do .npmrc da pessoa; apagado no finally)
            Write-Etapa 3 'Preparando a credencial de download (arquivo temporário, apagado no fim)...'
            $base = $env:TEMP
            if (-not $base) { $base = [IO.Path]::GetTempPath() }
            $pastaNpmrc = Join-Path $base ('engrama-instalador-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $pastaNpmrc | Out-Null
            $npmrc = Join-Path $pastaNpmrc 'npmrc'
            $lido = Invoke-Nativo -Programa $node -Argumentos @('-e', $JsLerDist, $npmrc) -Entrada $codigo -Capturar
            if ($lido.Codigo -eq 2) {
                Write-Falha 'o código de acesso está incompleto ou em formato inválido.' 'Nada foi alterado.' ('copie o código inteiro de novo e rode: ' + $COMANDO)
                return 1
            }
            if ($lido.Codigo -eq 3) {
                Write-Falha 'o código de acesso traz uma credencial de download inválida.' 'Nada foi alterado.' ('peça um código novo e rode de novo: ' + $COMANDO)
                return 1
            }
            if ($lido.Codigo -ne 0) {
                Write-Falha ('não consegui gravar o arquivo temporário em {0}.' -f $base) 'Nada foi alterado.' ('confira o espaço e a permissão da pasta temporária e rode de novo: ' + $COMANDO)
                return 1
            }

            # 4. Confere o acesso antes de mexer em qualquer coisa
            Write-Etapa 4 'Conferindo o acesso (nada na máquina muda nesta etapa)...'
            # Etapas 4 a 6 com a pasta do npmrc como pasta atual: um .npmrc de projeto na pasta da pessoa venceria o --userconfig.
            Push-Location -LiteralPath $pastaNpmrc
            $empurrou = $true
            # O npx também instala o pacote (no cache dele): sem isto, o postinstall criaria um banco e subiria daemons.
            $env:MENTE_SKIP_POSTINSTALL = '1'
            # Cada pacote tem de estar acessível ANTES de remover qualquer coisa; a versão vista aqui é a que o
            # verificar-acesso usa e a que a etapa 6 instala (nunca a mais nova do momento em que a etapa 6 rodar).
            $alvos = @()
            $versao = $null
            foreach ($pacote in $PACOTES) {
                $consulta = Invoke-Nativo -Programa $npm -Argumentos @('view', $pacote, 'version', '--userconfig', $npmrc) -Capturar
                $vista = @($consulta.Saida -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) | Select-Object -Last 1
                if ($consulta.Codigo -ne 0 -or -not $vista -or $vista -notmatch '^\d+\.\d+\.\d+([-+][0-9A-Za-z.-]+)?$') {
                    Write-Falha ('acesso inválido ou credencial trocada (o pacote {0} não está acessível); peça um código novo.' -f $pacote) 'Nada foi alterado.' ('com o código novo, rode de novo: ' + $COMANDO)
                    return 1
                }
                $alvos += ($pacote + '@' + $vista)
                if ($pacote -eq '@sevinicius/engrama') { $versao = $vista }
            }
            $verificado = Invoke-Nativo -Programa $npx -Argumentos @('--userconfig', $npmrc, '-y', '-p', ('@sevinicius/engrama@' + $versao), 'engrama', 'verificar-acesso') -Entrada $codigo
            if ($verificado -ne 0) {
                Write-Falha 'o acesso foi recusado (o motivo está na linha acima).' 'Nada foi alterado.' ('peça um código novo a quem enviou o seu acesso e rode de novo: ' + $COMANDO)
                return 1
            }

            # 5. Tira do caminho o que fornece os mesmos comandos (dados, pastas e Docker não são tocados)
            Write-Etapa 5 'Tirando do caminho a instalação anterior (dados, pastas e Docker não são tocados)...'
            foreach ($nomeComando in @('engrama.cmd', 'mente-global.cmd')) {
                $existente = Get-Command $nomeComando -ErrorAction SilentlyContinue
                if ($existente) { Invoke-Nativo -Programa $existente.Source -Argumentos @('daemons', 'down') -Capturar | Out-Null }
            }
            $raiz = (Invoke-Nativo -Programa $npm -Argumentos @('root', '-g') -Capturar).Saida.Trim()
            $prefixo = (Invoke-Nativo -Programa $npm -Argumentos @('prefix', '-g') -Capturar).Saida.Trim()
            if (-not $raiz -or -not $prefixo) {
                Write-Falha 'não consegui descobrir a pasta global do npm.' 'Nada foi removido; se havia uma Mente rodando, ela só foi pausada (religue com: engrama daemons up ou mente-global daemons up).' ('rode de novo: ' + $COMANDO)
                return 1
            }
            $lista = Invoke-Nativo -Programa $npm -Argumentos @('ls', '-g', '--json', '--depth=0') -Capturar
            $antigos = Invoke-Nativo -Programa $node -Argumentos @('-e', $JsPacotesAntigos, $raiz) -Entrada $lista.Saida -Capturar
            $nomesAntigos = @($antigos.Saida -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            foreach ($nome in $nomesAntigos) {
                Write-Host ('  Removendo do npm global: {0}' -f $nome)
                $removido = Invoke-Nativo -Programa $npm -Argumentos @('uninstall', '-g', $nome)
                if ($removido -ne 0) {
                    Write-Falha ('não consegui remover o pacote antigo {0}.' -f $nome) 'Seus dados não foram tocados; a Mente antiga ficou pausada.' ('feche os programas que usam a Mente e rode de novo: ' + $COMANDO)
                    return 1
                }
            }
            if (-not $nomesAntigos.Count) { Write-Host '  Nenhuma instalação anterior para remover.' }

            # 6. Instala os pacotes (sem o postinstall: a transferência e a ativação vêm na etapa 7)
            Write-Etapa 6 ('Instalando {0}...' -f ($alvos -join ' e '))
            $instalado = Invoke-Nativo -Programa $npm -Argumentos (@('install', '-g') + $alvos + @('--userconfig', $npmrc, '--prefix', $prefixo))
            if ($instalado -ne 0) {
                Write-Falha 'a instalação dos pacotes pelo npm falhou (detalhes acima).' 'A instalação anterior pode já ter sido removida; seus dados não foram tocados.' ('confira a internet e rode de novo: ' + $COMANDO)
                return 1
            }
            if ($null -eq $skipAntes) { Remove-Item Env:MENTE_SKIP_POSTINSTALL -ErrorAction SilentlyContinue } else { $env:MENTE_SKIP_POSTINSTALL = $skipAntes }

            # 7. Transferência da Mente antiga, licença, conexão das IAs e hooks: tudo no próprio Engrama
            # De volta à pasta da pessoa: os daemons que o instalar-acesso sobe não podem prender a pasta temporária.
            Pop-Location
            $empurrou = $false

            Write-Etapa 7 'Configurando: Mente antiga, licença e conexão das IAs...'
            $engrama = Join-Path $prefixo 'engrama.cmd'
            if (-not (Test-Path -LiteralPath $engrama)) {
                $achado = Get-Command 'engrama.cmd' -ErrorAction SilentlyContinue
                if (-not $achado) {
                    Write-Falha 'o comando engrama não apareceu depois da instalação.' 'Os pacotes foram instalados; seus dados não foram tocados.' ('abra um PowerShell novo e rode de novo: ' + $COMANDO)
                    return 1
                }
                $engrama = $achado.Source
            }
            $configurado = Invoke-Nativo -Programa $engrama -Argumentos @('instalar-acesso') -Entrada $codigo
            if ($configurado -ne 0) {
                Write-Falha 'a configuração terminou com erro (detalhes acima).' 'Os pacotes já estão instalados; seus dados não foram tocados.' ('rode de novo (repetir é seguro): ' + $COMANDO)
                return $configurado
            }
            Write-Host ''
            Write-Host 'Pronto. Abra um terminal novo para usar os comandos engrama e delegaai.' -ForegroundColor Green
            return 0
        }
        finally {
            if ($empurrou) { Pop-Location }
            if ($pastaNpmrc -and (Test-Path -LiteralPath $pastaNpmrc)) { Remove-Item -LiteralPath $pastaNpmrc -Recurse -Force -ErrorAction SilentlyContinue }
            if ($null -eq $skipAntes) { Remove-Item Env:MENTE_SKIP_POSTINSTALL -ErrorAction SilentlyContinue } else { $env:MENTE_SKIP_POSTINSTALL = $skipAntes }
            $codigo = $null
        }
    }

    # Saída do npm/node capturada em UTF-8 (caminhos com acento) e texto enviado aos programas também em UTF-8.
    $OutputEncoding = New-Object System.Text.UTF8Encoding $false
    $codificacaoAntes = $null
    try { $codificacaoAntes = [Console]::OutputEncoding; [Console]::OutputEncoding = $OutputEncoding } catch { $codificacaoAntes = $null }
    try { Install-Engrama }
    finally { if ($codificacaoAntes) { try { [Console]::OutputEncoding = $codificacaoAntes } catch { } } }
}

# Rodado como arquivo (powershell -File), sai com o código; pelo irm | iex, só deixa o código em $LASTEXITCODE
# (um exit fecharia a janela da pessoa).
$global:LASTEXITCODE = [int](@($engramaResultado)[-1])
Remove-Variable -Name engramaResultado -ErrorAction SilentlyContinue
if ($MyInvocation.MyCommand.CommandType -eq 'ExternalScript') { exit $global:LASTEXITCODE }
