#!/usr/bin/env node

// Uso: node scripts/release.js
const fs = require('node:fs');
const path = require('node:path');
const readline = require('node:readline/promises');
const { execFileSync, spawnSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const pubspec = path.join(root, 'pubspec.yaml');

function git(...args) {
  return execFileSync('git', args, { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
}

async function release() {
  if (process.argv.includes('--help')) {
    console.log('Uso: node scripts/release.js');
    return;
  }
  if (git('branch', '--show-current') !== 'main') throw new Error('Publica desde main.');
  const head = git('rev-parse', 'HEAD');
  const source = fs.readFileSync(pubspec, 'utf8');
  const pattern = /^(version:[ \t]*)(\d+\.\d+\.\d+\+[1-9]\d*)/m;
  const match = pattern.exec(source);
  if (!match) throw new Error('Se esperaba version: X.Y.Z+N en pubspec.yaml.');
  const [major, minor, patch, build] = match[2].split(/[.+]/).map(Number);
  const versions = [
    `${major + 1}.0.0+${build + 1}`,
    `${major}.${minor + 1}.0+${build + 1}`,
    `${major}.${minor}.${patch + 1}+${build + 1}`,
    match[2],
  ];
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  try {
    console.log(`Versión actual: ${match[2]}`);
    console.log('1) Mayor  ' + versions[0]);
    console.log('2) Menor  ' + versions[1]);
    console.log('3) Parche ' + versions[2]);
    console.log('4) Conservar ' + versions[3]);
    const choice = (await rl.question('Elige 1, 2, 3 o 4: ')).trim();
    if (!/^[1-4]$/.test(choice)) throw new Error('Opción inválida.');
    const version = versions[Number(choice) - 1];
    console.log('\n1) Ambos\n2) Android\n3) iOS');
    const platformChoice = (await rl.question('Elige 1, 2 o 3: ')).trim();
    if (!/^[1-3]$/.test(platformChoice)) throw new Error('Plataforma inválida.');
    const platform = ['all', 'android', 'ios'][Number(platformChoice) - 1];
    const tag = platform === 'all' ? version : `${version}-${platform}`;
    const notes = (await rl.question('Mensaje del commit / notas: ')).trim();
    if (!notes) throw new Error('Escribe un mensaje.');
    console.log(`\nTag: ${tag}. El workflow publicará las plataformas elegidas al enviarlo a GitHub.`);
    if (!/^(s|si|sí)$/i.test((await rl.question('¿Continuar? [s/N]: ')).trim())) return;

    git('fetch', 'origin', 'main');
    if (git('merge-base', 'FETCH_HEAD', 'HEAD') !== git('rev-parse', 'FETCH_HEAD')) {
      throw new Error('Integra origin/main antes de publicar.');
    }
    if (git('tag', '--list', tag) || git('ls-remote', '--tags', 'origin', `refs/tags/${tag}`)) {
      throw new Error(`El tag ${tag} ya existe. Reintenta el workflow existente en GitHub.`);
    }
    if (git('branch', '--show-current') !== 'main' || git('rev-parse', 'HEAD') !== head ||
        fs.readFileSync(pubspec, 'utf8') !== source) {
      throw new Error('Cambió el proyecto durante la preparación del release.');
    }
    fs.writeFileSync(pubspec, source.replace(pattern, () => `version: ${version}`));
    git('add', '-A');
    if (git('diff', '--cached', '--name-only')) git('commit', '-m', notes);
    const committed = /^(?:version:[ \t]*)(\d+\.\d+\.\d+\+[1-9]\d*)/m.exec(git('show', 'HEAD:pubspec.yaml'))?.[1];
    if (committed !== version) throw new Error('La versión del commit no coincide.');
    git('tag', '-a', tag, '-m', notes);
    try {
      git('push', '--atomic', 'origin', 'HEAD:refs/heads/main', `refs/tags/${tag}`);
    } catch (error) {
      console.error(`Commit y tag locales. Para reintentar: git push --atomic origin main refs/tags/${tag}`);
      throw error;
    }
    console.log(`\nTag ${tag} enviado. Sigue la publicación en GitHub → Actions → Publicar Coro Games.`);
  } finally {
    rl.close();
  }
}

release().catch(error => {
  console.error(`Error: ${error.message}`);
  process.exitCode = 1;
});
