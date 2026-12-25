#!/usr/bin/env bash
# Instalador do DelegaAí + Engrama para macOS e Linux.
#
#   curl -fsSL https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.sh | bash
#
# Só instala com o código de acesso (ENGA1.…) gerado no portal de licenças: os pacotes ficam num registro PRIVADO
# (GitHub Packages) e a credencial que os baixa vem dentro do código. Este script não tem link de pacote nem
# credencial: lido ou editado, não serve para baixar nada sem um código válido.
#
# Instalação silenciosa: exporte ENGRAMA_ACESSO com o código de acesso antes de rodar.
# Opções: DELEGAAI_INSTALAR_IA=claude,codex,gemini,opencode instala essas IAs; DELEGAAI_SEM_CLAUDE=1 não instala o
#   Claude Code quando não há nenhuma IA; DELEGAAI_SEM_AUTOSTART=1 não registra a memória para ligar sozinha.
# Mente remota extra (opcional, além da Mente local): ENGRAMA_MENTE_EXTRA_URL (http(s)://servidor[:porta]) e
#   ENGRAMA_MENTE_EXTRA_TOKEN (o acesso da pessoa nessa Mente), e ENGRAMA_MENTE_EXTRA_NOME (nome do servidor MCP nas IAs;
#   padrão mente-extra). Conferidas antes de tudo; na etapa 7 as IAs encontradas ganham esse servidor.
# Teste: ENGRAMA_INSTALADOR_SO_CONFERIR=1 para depois da etapa 2 (Node, git, código e licença; e responde se a Mente
#   extra está no ar) sem instalar nada do produto.
#
# Etapas (cada uma mostra uma linha; em falha, o que falhou, se algo mudou e como retomar):
#   1. Node.js 20 ou mais novo e git que funcione (`git --version`: no macOS o /usr/bin/git existe sem as Command Line
#      Tools da Apple; aí o instalador abre a instalação delas com xcode-select --install e espera). Fora isso, Node e
#      git não são instalados aqui: se faltar, explica e para.
#   2. Código de acesso (de ENGRAMA_ACESSO ou digitado sem aparecer na tela): credencial num arquivo npm temporário
#      (o ~/.npmrc não é tocado; apagado no fim), as versões fixadas abaixo no registro e a licença com o
#      verificar-acesso dessa versão. Até aqui nada na máquina muda. Limite: depois de um código recusado espera 2 s,
#      depois do 2º 10 s; no 3º seguido, bloqueia por 15 minutos (arquivo de tentativas na pasta do usuário).
#   3. A IA da pessoa: Claude Code, Codex, Gemini CLI, OpenCode ou Cursor (sem nenhuma, instala o Claude Code).
#   4. Para os daemons e tira do npm global o pacote antigo que fornece os mesmos comandos (dados e Docker ficam).
#   5. Instala @sevinicius/engrama e @sevinicius/delegaai nas versões fixadas, só do registro privado. No npm 11.16 ou
#      mais novo (Node 26), libera só os scripts de instalação de SCRIPTS_PERMITIDOS (o npm 12 bloqueia os outros).
#   6. engrama instalar-acesso: transfere a Mente antiga local, ativa a licença, sobe a memória (banco embutido) e
#      conecta as IAs; registra a memória para religar sozinha depois de reiniciar (crontab do engrama autostart).
#   7. delegaai instalar (o DelegaAí dentro das IAs, inclusive nos perfis do Claude Code dos workers do Orca) e a
#      conferência da máquina: as linhas de máquina do delegaai doctor e o religamento automático registrado.
#
# O código vai para os comandos só pela entrada padrão (printf é embutido do bash: não aparece na lista de processos).

set -u

COMANDO="${ENGRAMA_INSTALADOR_COMANDO:-curl -fsSL https://raw.githubusercontent.com/sevinicius/engrama-instalador/main/install.sh | bash}"
# Versões fixadas desta edição do instalador (as mesmas do install.ps1; o teste do repositório confere).
PACOTES=('@sevinicius/engrama@0.14.0-alpha.8' '@sevinicius/delegaai@0.6.0')
# Scripts de instalação liberados no npm 11.16+ (o mesmo no install.ps1). O npm 12 bloqueia os que não estão aqui e o
# 11 roda com aviso. sharp: baixa o binário que o modelo de embeddings usa (sem ele a memória não carrega o modelo);
# protobufjs: só confere a versão; @sevinicius/engrama: o postinstall, que o instalador pula (MENTE_SKIP_POSTINSTALL).
SCRIPTS_PERMITIDOS='@sevinicius/engrama,sharp,protobufjs'
# Quanto esperar (s) as Command Line Tools da Apple depois de abrir a instalação delas.
ESPERA_GIT_S="${ENGRAMA_INSTALADOR_ESPERA_GIT:-1800}"
# Limite de tentativas (a mesma regra do install.ps1 e de scripts/licenca/limite-tentativas.cjs).
ESPERAS=(2 10)
MAX_FALHAS=3
BLOQUEIO_S=900
ESQUECE_S=900
ARQ_TENTATIVAS="${ENGRAMA_INSTALADOR_ESTADO:-${XDG_STATE_HOME:-$HOME/.local/state}/engrama/instalador-tentativas}"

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

# Lê da entrada padrão a saída do `delegaai doctor` e imprime, recuadas, só as linhas de item (marca de ok, de falta ou de
# aviso) da parte da máquina: as do projeto (depois de "Projeto:") ficam de fora, porque no fim da instalação não há
# projeto aberto. Sai 0 (tudo certo), 1 (falta algo) ou 2 (nenhum item: o doctor não rodou).
IFS= read -r -d '' JS_DOCTOR_MAQUINA <<'FIM_JS' || true
let texto = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (parte) => { texto += parte; });
process.stdin.on('end', () => {
  const itens = [];
  for (const linha of texto.split(/\r?\n/)) {
    const l = linha.trim();
    if (/^Projeto:/.test(l)) break;
    if (/^[\u2713\u2717\u26a0]/.test(l)) itens.push(l);
  }
  if (itens.length) process.stdout.write(itens.map((l) => '  ' + l).join('\n') + '\n');
  process.exit(!itens.length ? 2 : itens.some((l) => l.startsWith('\u2717')) ? 1 : 0);
});
FIM_JS

# Abre o arquivo do pacote baixado pelo npm pack (argv[1], tar com gzip) na pasta argv[2]: só os arquivos de package/ (nada fora da pasta, nada com
# .. no caminho), sem dependências nem scripts. Sai 0 (abriu e tem o bin do Engrama), 2 (não é gzip), 3 (tar
# inválido ou sem o bin) ou 4 (não conseguiu gravar). Não imprime nada.
IFS= read -r -d '' JS_EXTRAIR_PACOTE <<'FIM_JS' || true
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const destino = path.resolve(process.argv[2]);
const barra = String.fromCharCode(92);
let dados;
try { dados = zlib.gunzipSync(fs.readFileSync(process.argv[1])); } catch (_) { process.exit(2); }
const texto = (b) => b.toString('utf8').replace(/\0[\s\S]*$/, '');
let pos = 0;
let longo = null;
let gravados = 0;
try {
  while (pos + 512 <= dados.length) {
    const cab = dados.subarray(pos, pos + 512);
    if (cab.every((b) => b === 0)) break;
    const tamanho = parseInt(texto(cab.subarray(124, 136)).trim() || '0', 8);
    if (!Number.isFinite(tamanho) || tamanho < 0) process.exit(3);
    const tipo = cab[156] === 0 ? '0' : String.fromCharCode(cab[156]);
    const corpo = dados.subarray(pos + 512, pos + 512 + tamanho);
    pos += 512 + Math.ceil(tamanho / 512) * 512;
    if (tipo === 'x') {
      const m = /(?:^|\n)\d+ path=([^\n]*)\n/.exec(corpo.toString('utf8'));
      if (m) longo = m[1];
      continue;
    }
    if (tipo === 'L') { longo = texto(corpo); continue; }
    const prefixo = texto(cab.subarray(345, 500));
    const nome = longo || (prefixo ? prefixo + '/' : '') + texto(cab.subarray(0, 100));
    longo = null;
    if (tipo !== '0' && tipo !== '5') continue;
    const partes = nome.split('/').filter((p) => p && p !== '.');
    if (partes[0] !== 'package' || partes.some((p) => p === '..' || p.includes(':') || p.includes(barra))) continue;
    const alvo = path.join(destino, ...partes);
    if (!alvo.startsWith(destino + path.sep)) continue;
    if (tipo === '5') { fs.mkdirSync(alvo, { recursive: true }); continue; }
    fs.mkdirSync(path.dirname(alvo), { recursive: true });
    fs.writeFileSync(alvo, corpo);
    gravados++;
  }
} catch (_) { process.exit(4); }
process.exit(gravados && fs.existsSync(path.join(destino, 'package', 'bin', 'mente-global.cjs')) ? 0 : 3);
FIM_JS

# Liga as IAs da pessoa a uma Mente remota extra (além da local), com o nome de servidor MCP próprio: usa os leitores de
# config do pacote instalado em argv[1] (JSON com BOM, recuo e números preservados; bloco com marcadores no TOML do
# Codex). Endereço, token e nome vêm do ambiente (ENGRAMA_MENTE_EXTRA_URL, _TOKEN, _NOME): o token nunca é argumento
# nem aparece na tela. Faz cópia <arquivo>.bak-mente-extra-<data> antes de mudar um arquivo que existia e grava com
# permissão 0600. Imprime uma linha por IA presente: <ia> ok|ilegivel|erro. Sai 0 (todas ok), 1 (alguma falhou), 2
# (endereço, token ou nome inválidos; nada mudou) ou 3 (nenhuma IA presente).
IFS= read -r -d '' JS_MENTE_EXTRA <<'FIM_JS' || true
const fs = require('fs');
const os = require('os');
const path = require('path');
const pacote = process.argv[1];
const env = process.env;
const nome = String(env.ENGRAMA_MENTE_EXTRA_NOME || 'mente-extra').trim();
const token = String(env.ENGRAMA_MENTE_EXTRA_TOKEN || '').trim();
const base = String(env.ENGRAMA_MENTE_EXTRA_URL || '').trim().replace(/\/+$/, '').replace(/\/mcp$/, '');
let valida = false;
try {
  const u = new URL(base);
  valida = (u.protocol === 'http:' || u.protocol === 'https:') && !!u.hostname && !u.username && !u.password && !u.search && !u.hash;
} catch (_) { valida = false; }
if (!valida || !/^[a-z0-9][a-z0-9_-]{0,39}$/.test(nome) || nome === 'engrama' || !/^[A-Za-z0-9._~+\/=-]{8,500}$/.test(token)) process.exit(2);
const { lerJson, escreverJson } = require(path.join(pacote, 'scripts', 'conectar', 'adaptadores.cjs'));
const { aplicarBloco, removerBloco } = require(path.join(pacote, 'scripts', 'conectar', 'regras.cjs'));
const mcp = base + '/mcp';
const cabecalho = { Authorization: 'Bearer ' + token };
const casa = os.homedir();
const existe = (p) => { try { return fs.existsSync(p); } catch (_) { return false; } };
const ler = (arquivo) => { try { return fs.readFileSync(arquivo, 'utf8'); } catch (e) { if (e.code === 'ENOENT') return null; throw e; } };
const carimbo = new Date().toISOString().replace(/[-:]/g, '').replace('T', '-').slice(0, 15);
function gravar(arquivo, original, novo) {
  if (original === novo) return;
  fs.mkdirSync(path.dirname(arquivo), { recursive: true });
  if (original !== null) fs.copyFileSync(arquivo, arquivo + '.bak-mente-extra-' + carimbo);
  const temporario = arquivo + '.tmp-mente-extra-' + process.pid;
  fs.writeFileSync(temporario, novo, { mode: 0o600 });
  fs.renameSync(temporario, arquivo);
  if (process.platform !== 'win32') fs.chmodSync(arquivo, 0o600);
}
function emJson(arquivo, chave, entrada) {
  const original = ler(arquivo);
  const lido = lerJson(original);
  if (!lido.ok) return 'ilegivel';
  let alvo = lido.dados;
  for (const parte of chave.split('.')) {
    if (alvo[parte] === undefined) alvo[parte] = {};
    if (!alvo[parte] || typeof alvo[parte] !== 'object' || Array.isArray(alvo[parte])) return 'ilegivel';
    alvo = alvo[parte];
  }
  alvo[nome] = entrada;
  gravar(arquivo, original, escreverJson(lido));
  return 'ok';
}
function emToml(arquivo) {
  const original = ler(arquivo);
  const marcas = { inicio: '# engrama-mente-extra:' + nome + ':start', fim: '# engrama-mente-extra:' + nome + ':end' };
  const fora = original === null ? '' : removerBloco(original, marcas).texto;
  const manual = fora.split(/\r?\n/).some((linha) => {
    const l = linha.replace(/[\s\x22\x27]/g, '');
    return ['[mcp_servers.' + nome + ']', '[mcp_servers.' + nome + '.', 'mcp_servers.' + nome + '=', 'mcp_servers.' + nome + '.'].some((p) => l.startsWith(p));
  });
  if (manual) return 'ilegivel';
  const q = (s) => JSON.stringify(String(s));
  const linhas = ['[mcp_servers.' + nome + ']', 'command = ' + q(process.execPath),
    'args = [' + q(path.join(pacote, 'scripts', 'memory-mcp-remote.cjs')) + ']', '', '[mcp_servers.' + nome + '.env]',
    'IA_MENTE_MEMORY_URL = ' + q(base), 'IA_MENTE_MEMORY_TOKEN = ' + q(token), 'ENGRAMA_IA = ' + q('codex')];
  gravar(arquivo, original, aplicarBloco(original, linhas.join('\n'), marcas));
  return 'ok';
}
const dirClaude = env.CLAUDE_CONFIG_DIR || '';
const dirCodex = env.CODEX_HOME || path.join(casa, '.codex');
const dirOpencode = env.XDG_CONFIG_HOME ? path.join(env.XDG_CONFIG_HOME, 'opencode') : path.join(casa, '.config', 'opencode');
const arqOpencode = existe(path.join(dirOpencode, 'opencode.json')) || !existe(path.join(dirOpencode, 'opencode.jsonc')) ? 'opencode.json' : 'opencode.jsonc';
const ias = [
  ['claude', dirClaude ? existe(dirClaude) : existe(path.join(casa, '.claude.json')) || existe(path.join(casa, '.claude')),
    () => emJson(path.join(dirClaude || casa, '.claude.json'), 'mcpServers', { type: 'http', url: mcp, headers: cabecalho })],
  ['codex', existe(dirCodex), () => emToml(path.join(dirCodex, 'config.toml'))],
  ['gemini', existe(path.join(casa, '.gemini')), () => emJson(path.join(casa, '.gemini', 'settings.json'), 'mcpServers', { httpUrl: mcp, headers: cabecalho })],
  ['cursor', existe(path.join(casa, '.cursor')), () => emJson(path.join(casa, '.cursor', 'mcp.json'), 'mcpServers', { url: mcp, headers: cabecalho })],
  ['opencode', existe(dirOpencode), () => emJson(path.join(dirOpencode, arqOpencode), 'mcp.servers', { type: 'remote', url: mcp, headers: cabecalho, oauth: false, codemode: false })],
];
let presentes = 0;
let falhou = false;
for (const [ia, presente, aplicar] of ias) {
  if (!presente) continue;
  presentes++;
  let r = 'erro';
  try { r = aplicar(); } catch (_) { r = 'erro'; }
  if (r !== 'ok') falhou = true;
  process.stdout.write(ia + ' ' + r + '\n');
}
process.exit(!presentes ? 3 : falhou ? 1 : 0);
FIM_JS

codigo=''
pasta_npmrc=''
npmrc=''

limpar() {
  if [ -n "$pasta_npmrc" ]; then rm -rf "$pasta_npmrc"; fi
  codigo=''
}
trap limpar EXIT
trap 'limpar; exit 130' INT TERM

etapa() { printf '[%s/7] %s\n' "$1" "$2"; }
aviso() { printf '  Aviso: %s\n' "$1"; }
tem() { command -v "$1" >/dev/null 2>&1; }
# Mente remota extra (opcional): ENGRAMA_MENTE_EXTRA_URL e ENGRAMA_MENTE_EXTRA_TOKEN, e o nome do servidor MCP em
# ENGRAMA_MENTE_EXTRA_NOME (padrão mente-extra). As mesmas regras do install.ps1. Imprime o problema (vazio = em ordem);
# em ordem, deixa MENTE_EXTRA_URL (sem / no fim nem /mcp) e MENTE_EXTRA_NOME (MENTE_EXTRA_URL vazia = não configurada).
# Chame sem $(...) (num subshell as variáveis se perderiam): a mensagem vai para MENTE_EXTRA_PROBLEMA.
MENTE_EXTRA_URL=''
MENTE_EXTRA_NOME=''
MENTE_EXTRA_PROBLEMA=''
conferir_mente_extra() {
  local url="${ENGRAMA_MENTE_EXTRA_URL:-}" token="${ENGRAMA_MENTE_EXTRA_TOKEN:-}" nome="${ENGRAMA_MENTE_EXTRA_NOME:-mente-extra}"
  url=$(printf '%s' "$url" | tr -d '[:space:]')
  token=$(printf '%s' "$token" | tr -d '[:space:]')
  nome=$(printf '%s' "$nome" | tr -d '[:space:]')
  if [ -z "$url" ] && [ -z "$token" ]; then return 0; fi
  if [ -z "$url" ]; then MENTE_EXTRA_PROBLEMA='ENGRAMA_MENTE_EXTRA_TOKEN foi definido sem ENGRAMA_MENTE_EXTRA_URL.'; return 0; fi
  if [ -z "$token" ]; then MENTE_EXTRA_PROBLEMA='ENGRAMA_MENTE_EXTRA_URL foi definido sem ENGRAMA_MENTE_EXTRA_TOKEN.'; return 0; fi
  while [ "${url%/}" != "$url" ]; do url=${url%/}; done
  url=${url%/mcp}
  while [ "${url%/}" != "$url" ]; do url=${url%/}; done
  if ! [[ "$url" =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$ ]]; then
    MENTE_EXTRA_PROBLEMA='ENGRAMA_MENTE_EXTRA_URL não é um endereço http(s)://servidor[:porta] válido.'; return 0
  fi
  if ! [[ "$token" =~ ^[A-Za-z0-9._~+/=-]{8,500}$ ]]; then MENTE_EXTRA_PROBLEMA='ENGRAMA_MENTE_EXTRA_TOKEN não tem o formato de um token.'; return 0; fi
  if ! [[ "$nome" =~ ^[a-z0-9][a-z0-9_-]{0,39}$ ]] || [ "$nome" = 'engrama' ]; then
    MENTE_EXTRA_PROBLEMA='ENGRAMA_MENTE_EXTRA_NOME só aceita letras minúsculas, números, - e _ (e não pode ser engrama).'; return 0
  fi
  MENTE_EXTRA_URL=$url
  MENTE_EXTRA_NOME=$nome
}
# A Mente extra responde? Só /healthz, pelo node (sem o token; nada é baixado): 2xx, ou 401/403 de um servidor que quer
# token até no /healthz, conta como no ar.
mente_extra_responde() {
  MENTE_EXTRA_HEALTHZ="$MENTE_EXTRA_URL/healthz" node -e '
const url = process.env.MENTE_EXTRA_HEALTHZ;
const cliente = require(url.startsWith("https:") ? "https" : "http");
const pedido = cliente.get(url, { timeout: 20000 }, (r) => {
  r.resume();
  process.exit((r.statusCode >= 200 && r.statusCode < 300) || r.statusCode === 401 || r.statusCode === 403 ? 0 : 1);
});
pedido.on("timeout", () => pedido.destroy());
pedido.on("error", () => process.exit(1));
' >/dev/null 2>&1
}

# O git existe E roda: no macOS o /usr/bin/git é só um atalho que falha sem as Command Line Tools da Apple.
git_funciona() { tem git && git --version >/dev/null 2>&1; }

# npm 11.16 ou mais novo conhece --allow-scripts (num npm antigo a opção seria só um aviso de opção desconhecida).
npm_tem_allow_scripts() {
  local v maior menor
  v=$(npm -v 2>/dev/null | tail -n 1 | tr -d '[:space:]')
  maior=${v%%.*}
  menor=${v#*.}
  menor=${menor%%.*}
  case "$maior" in '' | *[!0-9]*) return 1 ;; esac
  case "$menor" in '' | *[!0-9]*) return 1 ;; esac
  [ "$maior" -gt 11 ] || { [ "$maior" -eq 11 ] && [ "$menor" -ge 16 ]; }
}
# Vazio num npm sem a opção; senão, --allow-scripts=<SCRIPTS_PERMITIDOS> (preenchido em conferir_acesso).
PERMITIR=()
npm_visto=0

# macOS sem as Command Line Tools: abre a instalação delas (a janela da Apple) e espera o git funcionar.
instalar_ferramentas_apple() {
  printf '  O git do macOS precisa das Ferramentas de Linha de Comando da Apple (Command Line Tools).\n'
  xcode-select --install >/dev/null 2>&1 || true
  printf '  Abri a instalação delas: na janela da Apple, clique em "Instalar" e aceite a licença (leva alguns minutos).\n'
  printf '  Se a janela não aparecer, rode em outro terminal: xcode-select --install\n'
  local esperou=0
  while [ "$esperou" -lt "$ESPERA_GIT_S" ]; do
    if git_funciona; then printf '  Command Line Tools instaladas.\n'; return 0; fi
    if [ $((esperou % 60)) -eq 0 ]; then printf '  Aguardando a instalação terminar... (Ctrl+C cancela; nada foi alterado)\n'; fi
    sleep 5
    esperou=$((esperou + 5))
  done
  git_funciona
}

falha() {
  printf '\nFalhou: %s\n' "$1" >&2
  if [ -n "${2:-}" ]; then printf '%s\n' "$2" >&2; fi
  if [ -n "${3:-}" ]; then printf 'Para retomar: %s\n' "$3" >&2; fi
}

entregar_codigo() { printf '%s\n' "$codigo"; }

# ── Tentativas: uma linha "v1 <falhas> <última falha> <bloqueado até>" (segundos desde 1970) ────────────────────────
agora() { date +%s; }
ler_tentativas() {
  t_falhas=0; t_ultima=0; t_ate=0
  local v='' a='' b='' c=''
  if [ -r "$ARQ_TENTATIVAS" ]; then
    # sem quebra de linha no fim o read sai com erro, mas lê os campos
    read -r v a b c < "$ARQ_TENTATIVAS" 2>/dev/null || true
    if [ "$v" = 'v1' ] && [[ "$a" =~ ^[0-9]+$ && "$b" =~ ^[0-9]+$ && "$c" =~ ^[0-9]+$ ]]; then t_falhas=$a; t_ultima=$b; t_ate=$c; fi
  fi
}
gravar_tentativas() {
  mkdir -p "$(dirname "$ARQ_TENTATIVAS")" 2>/dev/null || true
  printf 'v1 %s %s %s\n' "$1" "$2" "$3" > "$ARQ_TENTATIVAS" 2>/dev/null || true
}
# Imprime os segundos até poder tentar: 0 = agora; positivo = espera curta; negativo = bloqueado (o que falta).
espera_tentativa() {
  ler_tentativas
  local t
  t=$(agora)
  if [ "$t_ate" -gt "$t" ]; then printf '%s\n' "$((t - t_ate))"; return; fi
  if [ "$t_falhas" -le 0 ] || [ $((t - t_ultima)) -ge "$ESQUECE_S" ]; then printf '0\n'; return; fi
  local i=$((t_falhas - 1))
  if [ "$i" -ge "${#ESPERAS[@]}" ]; then i=$((${#ESPERAS[@]} - 1)); fi
  local falta=$((t_ultima + ESPERAS[i] - t))
  if [ "$falta" -gt 0 ]; then printf '%s\n' "$falta"; else printf '0\n'; fi
}
# Registra uma recusa. Imprime a espera antes da próxima tentativa ou -1 quando acabou de bloquear.
registrar_falha() {
  ler_tentativas
  local t falhas=1
  t=$(agora)
  if [ "$t_falhas" -gt 0 ] && [ $((t - t_ultima)) -lt "$ESQUECE_S" ]; then falhas=$((t_falhas + 1)); fi
  if [ "$falhas" -ge "$MAX_FALHAS" ]; then
    gravar_tentativas 0 "$t" $((t + BLOQUEIO_S))
    printf -- '-1\n'
    return
  fi
  gravar_tentativas "$falhas" "$t" 0
  printf '%s\n' "${ESPERAS[$((falhas - 1))]}"
}
limpar_tentativas() { rm -f "$ARQ_TENTATIVAS" 2>/dev/null || true; }

ler_codigo() {
  codigo="${ENGRAMA_ACESSO:-}"
  if [ -n "$codigo" ]; then return 0; fi
  if ! { printf 'Cole o código de acesso e tecle Enter (ele não aparece na tela): ' > /dev/tty; } 2>/dev/null; then
    falha 'não há um terminal para digitar o código.' 'Nada foi alterado.' "exporte ENGRAMA_ACESSO com o código e rode de novo: $COMANDO"
    return 1
  fi
  IFS= read -rs codigo < /dev/tty || true
  printf '\n' > /dev/tty
  return 0
}

# Confere o código: 0 = aceito; 10 formato; 11 credencial; 12 acesso negado no registro; 13 sem rede;
# 14 versão fixada ausente; 15 pasta temporária; 16 licença recusada pelo verificar-acesso. Deixa a pasta atual na
# pasta do npmrc (um .npmrc de projeto na pasta da pessoa venceria o --userconfig).
conferir_acesso() {
  case "$codigo" in *ENGA1.*) ;; *) return 10 ;; esac
  if [ -z "$pasta_npmrc" ]; then
    if ! pasta_npmrc=$(mktemp -d "${TMPDIR:-/tmp}/engrama-instalador.XXXXXX"); then pasta_npmrc=''; return 15; fi
    chmod 700 "$pasta_npmrc"
    npmrc="$pasta_npmrc/npmrc"
  fi
  rm -f "$npmrc"
  entregar_codigo | node -e "$JS_LER_DIST" "$npmrc"
  case $? in 0) ;; 2) return 10 ;; 3) return 11 ;; *) return 15 ;; esac
  cd "$pasta_npmrc" || return 15
  local alvo vista erro="$pasta_npmrc/erro"
  for alvo in "${PACOTES[@]}"; do
    vista=$(npm view "$alvo" version --userconfig "$npmrc" 2>"$erro") || vista=''
    vista=$(printf '%s\n' "$vista" | sed '/^[[:space:]]*$/d' | tail -n 1 | tr -d '[:space:]')
    if [ -z "$vista" ]; then
      if grep -Eq 'E40[134]|40[134] ' "$erro" 2>/dev/null; then return 12; fi
      return 13
    fi
    if [ "$vista" != "${alvo##*@}" ]; then return 14; fi
  done
  # Aqui (e não na etapa 1): até o código ser aceito o npm não roda, e o npm -v já grava o cache dele no temporário.
  if [ "$npm_visto" = 0 ]; then
    npm_visto=1
    if npm_tem_allow_scripts; then PERMITIR=("--allow-scripts=$SCRIPTS_PERMITIDOS"); fi
  fi
  # Licença: o verificar-acesso da versão fixada, rodado do próprio pacote (npm pack: só o arquivo do pacote, sem as dependências nem
  # scripts, num cache do npm dentro da pasta temporária). Sai 1 só quando recusa; outra falha não é recusa (17).
  rm -rf "$pasta_npmrc/pacote" "$pasta_npmrc/baixado"
  mkdir -p "$pasta_npmrc/baixado" || return 17
  npm pack "${PACOTES[0]}" --userconfig "$npmrc" --cache "$pasta_npmrc/cache" --pack-destination "$pasta_npmrc/baixado" --ignore-scripts --loglevel=error >/dev/null || return 17
  local tgz
  tgz=$(ls -d "$pasta_npmrc/baixado"/* 2>/dev/null | head -n 1)
  if [ -z "$tgz" ]; then return 17; fi
  node -e "$JS_EXTRAIR_PACOTE" "$tgz" "$pasta_npmrc/pacote" || return 17
  entregar_codigo | node "$pasta_npmrc/pacote/package/bin/mente-global.cjs" verificar-acesso
  case $? in 0) return 0 ;; 1) return 16 ;; *) return 17 ;; esac
}

principal() {
  printf '\nInstalador do DelegaAí + Engrama\n\n'
  local pasta_inicial
  pasta_inicial=$(pwd)
  # Mente remota extra: conferida antes de tudo (um endereço ou token errado no arquivo não instala pela metade).
  conferir_mente_extra
  if [ -n "$MENTE_EXTRA_PROBLEMA" ]; then
    falha "a Mente extra está mal configurada: $MENTE_EXTRA_PROBLEMA" 'Nada foi alterado.' \
      "corrija as variáveis ENGRAMA_MENTE_EXTRA_* e rode de novo: $COMANDO"
    return 1
  fi

  # 1. Node.js e git (só confere)
  etapa 1 'Conferindo o Node.js (versão 20 ou mais nova) e o git...'
  local maior=0
  if tem node; then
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
  if ! tem npm; then
    falha 'o npm não foi encontrado junto do Node.js.' 'Nada foi alterado.' "instale o npm e rode de novo: $COMANDO"
    return 1
  fi
  if ! git_funciona; then
    if [ "$(uname -s 2>/dev/null)" = 'Darwin' ]; then
      if ! instalar_ferramentas_apple; then
        falha 'o git ainda não funciona (faltam as Command Line Tools da Apple).' 'Nada foi alterado.' \
          "rode xcode-select --install, termine a instalação na janela da Apple e rode de novo: $COMANDO"
        return 1
      fi
    else
      falha 'o git não foi encontrado (ou não funciona).' 'Nada foi alterado.' \
        "instale o git (Debian/Ubuntu: sudo apt install git; Fedora: sudo dnf install git) e rode de novo: $COMANDO"
      return 1
    fi
  fi
  printf '  Node.js %s e git prontos.\n' "$maior"

  # 2. Código de acesso e licença, conferidos antes de qualquer mudança
  etapa 2 'Conferindo o código de acesso e a licença (nada na máquina muda nesta etapa)...'
  # A instalação da etapa 5 não roda o postinstall (criaria um banco e subiria daemons): a configuração é a etapa 6.
  export MENTE_SKIP_POSTINSTALL=1
  local espera motivo texto proxima
  while :; do
    espera=$(espera_tentativa)
    if [ "$espera" -lt 0 ]; then
      falha "muitos códigos recusados seguidos. Por segurança, o instalador fica bloqueado por mais $(((59 - espera) / 60)) minuto(s)." \
        'Nada foi alterado.' "confira o código que você recebeu e, passado esse tempo, rode de novo: $COMANDO"
      return 1
    fi
    if [ "$espera" -gt 0 ]; then
      printf '  Aguardando %s s antes de conferir outro código...\n' "$espera"
      sleep "$espera"
    fi
    ler_codigo || return 1
    conferir_acesso
    motivo=$?
    case $motivo in
      0) break ;;
      13)
        falha 'não consegui falar com o registro de pacotes (https://npm.pkg.github.com).' 'Nada foi alterado.' \
          "confira a internet (e o proxy, se houver) e rode de novo: $COMANDO"
        return 1
        ;;
      14)
        falha 'o código foi aceito, mas a versão que este instalador fixa não está no registro.' 'Nada foi alterado.' \
          "avise quem enviou o seu acesso; depois rode de novo: $COMANDO"
        return 1
        ;;
      17)
        falha 'não consegui baixar ou abrir o pacote do Engrama para conferir a licença (o código não foi recusado; detalhes acima).' 'Nada foi alterado.' \
          "confira a internet (e o proxy, se houver) e rode de novo: $COMANDO"
        return 1
        ;;
      15)
        falha 'não consegui usar a pasta temporária.' 'Nada foi alterado.' "confira o espaço em ${TMPDIR:-/tmp} e rode de novo: $COMANDO"
        return 1
        ;;
      11) texto='o código de acesso traz uma credencial de download inválida. Peça um código novo.' ;;
      12) texto='acesso inválido ou credencial trocada. Peça um código novo a quem enviou o seu acesso.' ;;
      16) texto='a licença foi recusada (o motivo está na linha acima).' ;;
      *) texto='isto não é um código de acesso válido (ele começa com ENGA1). Copie o código inteiro da mensagem que você recebeu.' ;;
    esac
    codigo=''
    proxima=$(registrar_falha)
    if [ "$proxima" -lt 0 ]; then
      falha "$texto Foram 3 códigos recusados seguidos: o instalador fica bloqueado por 15 minutos." 'Nada foi alterado.' \
        "com o código certo, depois de 15 minutos, rode de novo: $COMANDO"
      return 1
    fi
    if [ -n "${ENGRAMA_ACESSO:-}" ]; then
      falha "$texto" 'Nada foi alterado.' "com o código certo, rode de novo: $COMANDO"
      return 1
    fi
    printf '  %s\n  Tente de novo.\n' "$texto"
  done
  limpar_tentativas
  printf '  Código aceito.\n'
  if [ "${ENGRAMA_INSTALADOR_SO_CONFERIR:-}" = '1' ]; then
    # Modo de teste: Node, git, código e licença conferidos; nada do produto é instalado.
    if [ -n "$MENTE_EXTRA_URL" ]; then
      if mente_extra_responde; then printf '  Mente extra (%s): respondeu em %s.\n' "$MENTE_EXTRA_NOME" "$MENTE_EXTRA_URL"
      else aviso "a Mente extra ($MENTE_EXTRA_NOME) não respondeu em $MENTE_EXTRA_URL."; fi
    fi
    printf '\nConferência pronta (ENGRAMA_INSTALADOR_SO_CONFERIR=1): Node.js, git, código e licença em ordem. Nada foi instalado.\n'
    return 0
  fi

  # npm global sem sudo: se a pasta global não é gravável, usa ~/.npm-global (e avisa para pôr no PATH).
  local prefixo raiz
  prefixo=$(npm prefix -g 2>/dev/null) || prefixo=''
  if [ -n "$prefixo" ] && [ ! -w "$prefixo/lib" ] && [ ! -w "$prefixo" ]; then
    prefixo="$HOME/.npm-global"
    mkdir -p "$prefixo"
    npm config set prefix "$prefixo" --location=user >/dev/null 2>&1 || true
    export PATH="$prefixo/bin:$PATH"
    aviso "pacotes globais do npm em $prefixo: acrescente  export PATH=\"$prefixo/bin:\$PATH\"  ao seu ~/.bashrc ou ~/.zshrc"
  fi

  # 3. A IA da pessoa
  etapa 3 'Procurando a sua IA (Claude Code, Codex, Gemini CLI, OpenCode ou Cursor)...'
  local ia pkg achadas=''
  pacote_da_ia() {
    case "$1" in
      claude) printf '@anthropic-ai/claude-code' ;;
      codex) printf '@openai/codex' ;;
      gemini) printf '@google/gemini-cli' ;;
      opencode) printf 'opencode-ai' ;;
    esac
  }
  for ia in $(printf '%s' "${DELEGAAI_INSTALAR_IA:-}" | tr ',' ' ' | tr '[:upper:]' '[:lower:]'); do
    pkg=$(pacote_da_ia "$ia")
    if [ -z "$pkg" ]; then aviso "IA desconhecida em DELEGAAI_INSTALAR_IA: $ia (use claude, codex, gemini ou opencode)"; continue; fi
    if tem "$ia"; then continue; fi
    npm install -g "$pkg" --prefix "$prefixo" --no-audit --no-fund --loglevel=error ${PERMITIR[@]+"--allow-scripts=$pkg"} || aviso "não consegui instalar $pkg; instale depois e rode: delegaai instalar"
  done
  for ia in claude codex gemini opencode cursor; do if tem "$ia"; then achadas="$achadas $ia"; fi; done
  if [ -z "$achadas" ]; then
    if [ "${DELEGAAI_SEM_CLAUDE:-}" = '1' ]; then
      aviso 'nenhuma IA encontrada; instale uma depois e rode: delegaai instalar'
    else
      # Nenhuma IA na máquina: o Claude Code é a que tem a integração mais completa.
      printf '  Nenhuma IA encontrada; instalando o Claude Code...\n'
      if npm install -g @anthropic-ai/claude-code --prefix "$prefixo" --no-audit --no-fund --loglevel=error ${PERMITIR[@]+--allow-scripts=@anthropic-ai/claude-code}; then achadas=' claude'
      else aviso 'não consegui instalar o Claude Code; instale uma IA depois e rode: delegaai instalar'; fi
    fi
  fi
  if [ -n "$achadas" ]; then printf '  IAs nesta máquina:%s (na primeira vez, abra e faça o login).\n' "$achadas"; fi

  # 4. Tira do caminho o que fornece os mesmos comandos (dados, pastas e Docker não são tocados)
  etapa 4 'Tirando do caminho a instalação anterior (dados, pastas e Docker não são tocados)...'
  local comando
  for comando in engrama mente-global; do
    if tem "$comando"; then "$comando" daemons down >/dev/null 2>&1 || true; fi
  done
  local antigos nome removidos=0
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

  # 5. Instala os pacotes, só do registro privado (sem o postinstall: a configuração vem na etapa 6)
  etapa 5 "Instalando ${PACOTES[*]}..."
  if ! npm install -g "${PACOTES[@]}" --userconfig "$npmrc" --prefix "$prefixo" --no-audit --no-fund ${PERMITIR[@]+"${PERMITIR[@]}"}; then
    falha 'a instalação dos pacotes pelo npm falhou (detalhes acima).' \
      'A instalação anterior pode já ter sido removida; seus dados não foram tocados.' \
      "confira a internet (e, se o erro for de permissão, use o Node do nvm) e rode de novo: $COMANDO"
    return 1
  fi
  unset MENTE_SKIP_POSTINSTALL
  # De volta à pasta da pessoa: os daemons que o instalar-acesso sobe não podem ficar presos na pasta temporária.
  cd "$pasta_inicial" 2>/dev/null || cd "$HOME" || true

  # 6. Mente antiga, licença, memória e conexão das IAs: tudo no próprio Engrama
  etapa 6 'Configurando: Mente antiga, licença, memória e conexão das IAs...'
  local engrama="$prefixo/bin/engrama" delegaai="$prefixo/bin/delegaai"
  if [ ! -x "$engrama" ] || [ ! -x "$delegaai" ]; then
    falha 'os comandos engrama e delegaai não apareceram depois da instalação.' 'Os pacotes foram instalados; seus dados não foram tocados.' \
      "abra um terminal novo e rode de novo: $COMANDO"
    return 1
  fi
  # IA recém-instalada só cria a pasta de config na 1ª execução (sem ela o connect acha que não está instalada); o
  # DelegaAí instalado tem a pasta dele, que liga a extensão da esteira na memória.
  if tem claude; then mkdir -p "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; fi
  if tem codex; then mkdir -p "${CODEX_HOME:-$HOME/.codex}"; fi
  if tem gemini; then mkdir -p "$HOME/.gemini"; fi
  if tem opencode; then mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/opencode"; fi
  mkdir -p "${DELEGAAI_HOME:-$HOME/.delegaai}"
  entregar_codigo | "$engrama" instalar-acesso
  local configurado=$?
  codigo=''
  if [ "$configurado" -ne 0 ]; then
    falha 'a configuração terminou com erro (detalhes acima).' 'Os pacotes já estão instalados; seus dados não foram tocados.' \
      "rode de novo (repetir é seguro): $COMANDO"
    return "$configurado"
  fi
  # Religar sozinha depois de reiniciar: uma forma só, o crontab do autostart (ao ligar e a cada 5 min), em silêncio.
  # Conferido no fim da etapa 7.
  if [ "${DELEGAAI_SEM_AUTOSTART:-}" != '1' ]; then "$engrama" autostart install >/dev/null 2>&1 || true; fi

  # 7. DelegaAí nas IAs e conferência da máquina
  etapa 7 'Colocando o DelegaAí nas suas IAs e conferindo a máquina...'
  "$delegaai" instalar || aviso 'não consegui colocar o DelegaAí nas IAs; rode depois: delegaai instalar'
  local pendente=0 conferencia
  if [ -n "$MENTE_EXTRA_URL" ]; then
    # Mente remota extra nas IAs (o token vai pelo ambiente que o node herda, nunca como argumento).
    mente_extra_responde || aviso "a Mente extra ($MENTE_EXTRA_NOME) não respondeu agora em $MENTE_EXTRA_URL; as IAs ficam ligadas a ela mesmo assim."
    local extra codigo_extra ligadas='' ia resultado nome_ia
    extra=$(node -e "$JS_MENTE_EXTRA" "$raiz/@sevinicius/engrama" 2>/dev/null)
    codigo_extra=$?
    while read -r ia resultado; do
      case "$ia" in
        claude) nome_ia='Claude Code' ;; codex) nome_ia='Codex' ;; gemini) nome_ia='Gemini CLI' ;; cursor) nome_ia='Cursor' ;;
        opencode) nome_ia='OpenCode' ;; *) continue ;;
      esac
      case "$resultado" in
        ok) ligadas="${ligadas:+$ligadas, }$nome_ia" ;;
        ilegivel) aviso "$nome_ia: a configuração não pôde ser lida (JSON/TOML com comentários ou entrada $MENTE_EXTRA_NOME escrita à mão); a Mente extra não foi ligada nela." ;;
        *) aviso "$nome_ia: não consegui gravar a configuração da Mente extra." ;;
      esac
    done <<< "$extra"
    if [ -n "$ligadas" ]; then printf '  \342\234\223 Mente extra (%s, %s): ligada em %s\n' "$MENTE_EXTRA_NOME" "$MENTE_EXTRA_URL" "$ligadas"; fi
    if [ "$codigo_extra" -eq 3 ]; then aviso 'nenhuma IA encontrada para ligar a Mente extra; instale uma IA e rode o instalador de novo.'; fi
    if [ "$codigo_extra" -ne 0 ]; then pendente=1; fi
  fi
  # O doctor roda na pasta do usuário e só a parte da máquina aparece (no fim da instalação não há projeto aberto).
  conferencia=$(cd "$HOME" 2>/dev/null && "$delegaai" doctor 2>&1)
  printf '%s\n' "$conferencia" | node -e "$JS_DOCTOR_MAQUINA"
  case $? in
    0) ;;
    1) pendente=1 ;;
    *) pendente=1; aviso 'não consegui conferir o DelegaAí; rode depois: delegaai doctor' ;;
  esac
  if [ "${DELEGAAI_SEM_AUTOSTART:-}" = '1' ]; then
    printf '  - Religar sozinha: pulado (DELEGAAI_SEM_AUTOSTART=1); depois de reiniciar, ligue a memória com: engrama daemons up\n'
  elif "$engrama" autostart status 2>/dev/null | grep -q '"installed": true'; then
    printf '  \342\234\223 Memória: religa sozinha depois de reiniciar (crontab: ao ligar e a cada 5 min)\n'
  else
    pendente=1
    printf '  \342\234\227 Memória: não ficou registrada para religar sozinha; rode engrama autostart install (até lá, depois de reiniciar: engrama daemons up)\n'
  fi

  if [ "$pendente" -ne 0 ]; then
    printf '\nInstalado, mas falta o que está marcado acima: resolva e confira com delegaai doctor.\n'
  else
    printf '\nPronto.\n'
  fi
  printf 'Abra um terminal novo e a sua IA em qualquer projeto (uma pasta com git) e peça o que quer.\n'
  printf 'Painel da memória: http://127.0.0.1:7474/painel  -  ajuda: delegaai ajuda e engrama help\n'
  return 0
}

# Tudo dentro de uma função chamada só na última linha: um download pela metade (curl | bash) não executa nada.
principal "$@"
