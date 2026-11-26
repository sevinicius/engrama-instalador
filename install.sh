#!/usr/bin/env bash
# Instalador do Engrama para macOS e Linux.
#
#   curl -fsSL https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.sh | bash
#
# Instalação silenciosa: exporte ENGRAMA_ACESSO com o código de acesso antes de rodar.
#
# Mesmas etapas do install.ps1 (cada uma mostra uma linha; em falha, o que falhou, se algo mudou e como retomar):
#   1. Node.js 20 ou mais novo (aqui não é instalado: se faltar, explica e para).
#   2. Código de acesso ENGA1 (de ENGRAMA_ACESSO ou digitado sem aparecer na tela).
#   3. Credencial de download num arquivo npm temporário (o ~/.npmrc não é tocado; apagado no fim).
#   4. Confere que cada pacote está acessível (npm view, anota a versão) e o acesso com o verificar-acesso dessa
#      versão. Até aqui nada na máquina muda.
#   5. Para os daemons e tira do npm global o pacote antigo que fornece os mesmos comandos (dados e Docker ficam).
#   6. Instala @sevinicius/engrama e @sevinicius/delegaai nas versões vistas na etapa 4.
#   7. engrama instalar-acesso: transfere a Mente antiga local, ativa a licença e conecta as IAs.
#
# O código vai para os comandos só pela entrada padrão (printf é embutido do bash: não aparece na lista de processos).

set -u

COMANDO='curl -fsSL https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.sh | bash'
PACOTES=('@sevinicius/engrama' '@sevinicius/delegaai')

# Trechos de Node idênticos aos do install.ps1 (o teste do repositório confere).

# Lê o código da entrada padrão, confere a credencial de distribuição contra a lista permitida (registro
# https://npm.pkg.github.com, escopo @sevinicius, pacotes @sevinicius/nome, token só com letras, números, _ e -: a
# mesma de scripts/licenca/acesso.cjs) e grava o npmrc em argv[1]. Pontas tiradas: as mesmas de formato.normalizarChave.
# Sai 0 (gravou), 2 (código fora do formato), 3 (credencial inválida ou forjada) ou 4 (não gravou). Não imprime nada.
IFS= read -r -d '' JS_LER_DIST <<'FIM_JS' || true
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
FIM_JS

# Lê o JSON de `npm ls -g --json --depth=0` da entrada padrão e imprime, um por linha, os pacotes da pasta global
# argv[1] (exceto @sevinicius/engrama) cujo package.json declara o comando mente-global ou engrama.
IFS= read -r -d '' JS_PACOTES_ANTIGOS <<'FIM_JS' || true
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
FIM_JS

codigo=''
pasta_npmrc=''

limpar() {
  if [ -n "$pasta_npmrc" ]; then rm -rf "$pasta_npmrc"; fi
  codigo=''
}
trap limpar EXIT
trap 'limpar; exit 130' INT TERM

etapa() { printf '[%s/7] %s\n' "$1" "$2"; }

falha() {
  printf '\nFalhou: %s\n' "$1" >&2
  if [ -n "${2:-}" ]; then printf '%s\n' "$2" >&2; fi
  if [ -n "${3:-}" ]; then printf 'Para retomar: %s\n' "$3" >&2; fi
}

entregar_codigo() { printf '%s\n' "$codigo"; }

principal() {
  printf '\nInstalador do Engrama\n\n'

  # 1. Node.js
  etapa 1 'Conferindo o Node.js (precisa da versão 20 ou mais nova)...'
  local maior=0
  if command -v node >/dev/null 2>&1; then
    maior=$(node -v 2>/dev/null)
    maior=${maior#v}
    maior=${maior%%.*}
    case "$maior" in '' | *[!0-9]*) maior=0 ;; esac
  fi
  if [ "$maior" -lt 20 ]; then
    falha 'o Node.js 20 ou mais novo não foi encontrado.' 'Nada foi alterado.' \
      "instale o Node.js LTS (https://nodejs.org, o nvm ou o gerenciador de pacotes do sistema) e rode de novo: $COMANDO"
    return 1
  fi
  if ! command -v npm >/dev/null 2>&1 || ! command -v npx >/dev/null 2>&1; then
    falha 'o npm não foi encontrado junto do Node.js.' 'Nada foi alterado.' "instale o npm e rode de novo: $COMANDO"
    return 1
  fi
  printf '  Node.js %s pronto.\n' "$maior"

  # 2. Código de acesso
  etapa 2 'Lendo o código de acesso...'
  codigo="${ENGRAMA_ACESSO:-}"
  if [ -z "$codigo" ]; then
    if ! { printf 'Cole o código de acesso e tecle Enter (ele não aparece na tela): ' > /dev/tty; } 2>/dev/null; then
      falha 'não há um terminal para digitar o código.' 'Nada foi alterado.' "exporte ENGRAMA_ACESSO com o código e rode de novo: $COMANDO"
      return 1
    fi
    IFS= read -rs codigo < /dev/tty || true
    printf '\n' > /dev/tty
  fi
  case "$codigo" in
    *ENGA1.*) ;;
    *)
      falha 'isto não parece um código de acesso do Engrama (ele começa com ENGA1).' 'Nada foi alterado.' \
        "copie o código inteiro da mensagem que você recebeu e rode de novo: $COMANDO"
      return 1
      ;;
  esac

  # 3. npmrc temporário (fora do ~/.npmrc; apagado pelo trap)
  etapa 3 'Preparando a credencial de download (arquivo temporário, apagado no fim)...'
  if ! pasta_npmrc=$(mktemp -d "${TMPDIR:-/tmp}/engrama-instalador.XXXXXX"); then
    pasta_npmrc=''
    falha 'não consegui criar a pasta temporária.' 'Nada foi alterado.' "confira o espaço em ${TMPDIR:-/tmp} e rode de novo: $COMANDO"
    return 1
  fi
  chmod 700 "$pasta_npmrc"
  local npmrc="$pasta_npmrc/npmrc"
  entregar_codigo | node -e "$JS_LER_DIST" "$npmrc"
  case $? in
    0) ;;
    2)
      falha 'o código de acesso está incompleto ou em formato inválido.' 'Nada foi alterado.' "copie o código inteiro de novo e rode: $COMANDO"
      return 1
      ;;
    3)
      falha 'o código de acesso traz uma credencial de download inválida.' 'Nada foi alterado.' "peça um código novo e rode de novo: $COMANDO"
      return 1
      ;;
    *)
      falha 'não consegui gravar o arquivo temporário.' 'Nada foi alterado.' "confira a pasta temporária e rode de novo: $COMANDO"
      return 1
      ;;
  esac

  # 4. Confere o acesso antes de mexer em qualquer coisa
  etapa 4 'Conferindo o acesso (nada na máquina muda nesta etapa)...'
  # O npx também instala o pacote (no cache dele): sem isto, o postinstall criaria um banco e subiria daemons.
  export MENTE_SKIP_POSTINSTALL=1
  # Etapas 4 a 6 com a pasta do npmrc como pasta atual: um .npmrc de projeto na pasta da pessoa venceria o --userconfig.
  local pasta_inicial
  pasta_inicial=$(pwd)
  cd "$pasta_npmrc" || { falha 'não consegui entrar na pasta temporária.' 'Nada foi alterado.' "rode de novo: $COMANDO"; return 1; }
  # Cada pacote tem de estar acessível ANTES de remover qualquer coisa; a versão vista aqui é a que o verificar-acesso
  # usa e a que a etapa 6 instala (nunca a mais nova do momento em que a etapa 6 rodar).
  local versao='' pacote vista
  local alvos=()
  for pacote in "${PACOTES[@]}"; do
    vista=$(npm view "$pacote" version --userconfig "$npmrc" 2>/dev/null) || vista=''
    vista=$(printf '%s\n' "$vista" | sed '/^[[:space:]]*$/d' | tail -n 1 | tr -d '[:space:]')
    if ! [[ "$vista" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
      falha "acesso inválido ou credencial trocada (o pacote $pacote não está acessível); peça um código novo." 'Nada foi alterado.' \
        "com o código novo, rode de novo: $COMANDO"
      return 1
    fi
    alvos+=("$pacote@$vista")
    if [ "$pacote" = '@sevinicius/engrama' ]; then versao="$vista"; fi
  done
  if ! entregar_codigo | npx --userconfig "$npmrc" -y -p "@sevinicius/engrama@$versao" engrama verificar-acesso; then
    falha 'o acesso foi recusado (o motivo está na linha acima).' 'Nada foi alterado.' \
      "peça um código novo a quem enviou o seu acesso e rode de novo: $COMANDO"
    return 1
  fi

  # 5. Tira do caminho o que fornece os mesmos comandos (dados, pastas e Docker não são tocados)
  etapa 5 'Tirando do caminho a instalação anterior (dados, pastas e Docker não são tocados)...'
  local comando
  for comando in engrama mente-global; do
    if command -v "$comando" >/dev/null 2>&1; then "$comando" daemons down >/dev/null 2>&1 || true; fi
  done
  local raiz prefixo antigos nome removidos=0
  raiz=$(npm root -g 2>/dev/null) || raiz=''
  prefixo=$(npm prefix -g 2>/dev/null) || prefixo=''
  if [ -z "$raiz" ] || [ -z "$prefixo" ]; then
    falha 'não consegui descobrir a pasta global do npm.' \
      'Nada foi removido; se havia uma Mente rodando, ela só foi pausada (religue com: engrama daemons up ou mente-global daemons up).' \
      "rode de novo: $COMANDO"
    return 1
  fi
  antigos=$(npm ls -g --json --depth=0 2>/dev/null | node -e "$JS_PACOTES_ANTIGOS" "$raiz")
  while IFS= read -r nome; do
    [ -z "$nome" ] && continue
    printf '  Removendo do npm global: %s\n' "$nome"
    if ! npm uninstall -g "$nome"; then
      falha "não consegui remover o pacote antigo $nome." 'Seus dados não foram tocados; a Mente antiga ficou pausada.' \
        "se o erro for de permissão (EACCES), use o Node do nvm ou um prefixo do npm na sua pasta; depois rode de novo: $COMANDO"
      return 1
    fi
    removidos=$((removidos + 1))
  done <<< "$antigos"
  if [ "$removidos" -eq 0 ]; then printf '  Nenhuma instalação anterior para remover.\n'; fi

  # 6. Instala os pacotes (sem o postinstall: a transferência e a ativação vêm na etapa 7)
  etapa 6 "Instalando ${alvos[*]}..."
  if ! npm install -g "${alvos[@]}" --userconfig "$npmrc" --prefix "$prefixo"; then
    falha 'a instalação dos pacotes pelo npm falhou (detalhes acima).' \
      'A instalação anterior pode já ter sido removida; seus dados não foram tocados.' \
      "confira a internet (e, se o erro for de permissão, use o Node do nvm) e rode de novo: $COMANDO"
    return 1
  fi
  unset MENTE_SKIP_POSTINSTALL
  # De volta à pasta da pessoa: os daemons que o instalar-acesso sobe não podem ficar presos na pasta temporária.
  cd "$pasta_inicial" 2>/dev/null || cd "$HOME" || true

  # 7. Transferência da Mente antiga, licença, conexão das IAs e hooks: tudo no próprio Engrama
  etapa 7 'Configurando: Mente antiga, licença e conexão das IAs...'
  local engrama="$prefixo/bin/engrama"
  if [ ! -x "$engrama" ]; then
    engrama=$(command -v engrama 2>/dev/null) || engrama=''
    if [ -z "$engrama" ]; then
      falha 'o comando engrama não apareceu depois da instalação.' 'Os pacotes foram instalados; seus dados não foram tocados.' \
        "abra um terminal novo e rode de novo: $COMANDO"
      return 1
    fi
  fi
  entregar_codigo | "$engrama" instalar-acesso
  local configurado=$?
  if [ "$configurado" -ne 0 ]; then
    falha 'a configuração terminou com erro (detalhes acima).' 'Os pacotes já estão instalados; seus dados não foram tocados.' \
      "rode de novo (repetir é seguro): $COMANDO"
    return "$configurado"
  fi
  printf '\nPronto. Abra um terminal novo para usar os comandos engrama e delegaai.\n'
  return 0
}

# Tudo dentro de uma função chamada só na última linha: um download pela metade (curl | bash) não executa nada.
principal "$@"
