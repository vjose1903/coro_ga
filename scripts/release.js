#!/usr/bin/env node

// Uso: node scripts/release.js
const fs = require('node:fs');
const path = require('node:path');
const readline = require('node:readline/promises');
const { execFileSync, spawnSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const pubspec = path.join(root, 'pubspec.yaml');

function run(command, args) {
  const result = spawnSync(command, args, { cwd: root, stdio: 'inherit' });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(`${command} terminó con error.`);
}

function git(...args) {
  return execFileSync('git', args, {
    cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
  }).trim();
}

async function ask(rl, prompt, validate, fallback = '') {
  while (true) {
    const answer = (await rl.question(prompt)).trim() || fallback;
    if (validate(answer)) return answer;
    console.log('Valor no válido. Inténtalo de nuevo.');
  }
}

async function yes(rl, prompt) {
  return (await ask(rl, `${prompt} [s/N]: `, s => /^(s|n|si|sí|no)?$/i.test(s))).toLowerCase().startsWith('s');
}

async function askVersion(rl, current) {
  const [major, minor, patch] = current.split('.').map(Number);
  const versions = {
    1: `${major + 1}.0.0`,
    2: `${major}.${minor + 1}.0`,
    3: `${major}.${minor}.${patch + 1}`,
  };
  console.log('\n¿Qué versión deseas actualizar?');
  console.log(`  1) Mayor   → ${versions[1]}`);
  console.log(`  2) Menor   → ${versions[2]}`);
  console.log(`  3) Parche  → ${versions[3]}`);
  console.log(`  4) Conservar versión → ${current} (reintentar release)`);
  const choice = await ask(rl, 'Elige 1, 2, 3 o 4: ', s => /^[1-4]$/.test(s));
  return choice === '4' ? current : versions[choice];
}

function checkAndroidSigning() {
  const propertiesFile = path.join(root, 'android/key.properties');
  if (!fs.existsSync(propertiesFile)) {
    throw new Error('Falta android/key.properties para firmar el AAB.');
  }
  const properties = fs.readFileSync(propertiesFile, 'utf8');
  const storeFile = /^\s*storeFile\s*[=:]\s*(.+?)\s*$/m.exec(properties)?.[1];
  if (!storeFile) throw new Error('Falta storeFile en android/key.properties.');
  // Gradle resuelve file(...) respecto de android/app.
  const keystore = path.resolve(root, 'android/app', storeFile);
  if (!fs.existsSync(keystore) || !fs.statSync(keystore).isFile()) {
    throw new Error(`No se encontró el keystore de firma: ${keystore}. Revisa storeFile en android/key.properties.`);
  }
}

function copy(source, destination) {
  if (!fs.existsSync(source)) throw new Error(`No se encontró ${source}.`);
  fs.mkdirSync(path.dirname(destination), { recursive: true });
  fs.copyFileSync(source, destination);
}

function buildAndroid(output) {
  if (!fs.existsSync(path.join(root, 'android/key.properties'))) {
    throw new Error('Falta android/key.properties para firmar el AAB.');
  }
  const symbols = path.join(output, 'debug-info/android-bundle');
  fs.mkdirSync(symbols, { recursive: true });
  run('flutter', ['build', 'appbundle', '--release', '--obfuscate', '--tree-shake-icons', `--split-debug-info=${symbols}`]);
  const destination = path.join(output, 'android/app-release.aab');
  copy(path.join(root, 'build/app/outputs/bundle/release/app-release.aab'), destination);
  console.log(`AAB: ${destination}`);
  if (process.platform === 'darwin') {
    const opened = spawnSync('open', [path.dirname(destination)], { cwd: root, stdio: 'ignore' });
    if (opened.error || opened.status !== 0) {
      console.warn('No se pudo abrir la carpeta del AAB.');
    }
  }
}

function buildIos(output) {
  const symbols = path.join(output, 'debug-info/ios');
  fs.mkdirSync(symbols, { recursive: true });
  run('flutter', ['build', 'ipa', '--release', '--obfuscate', '--tree-shake-icons', `--split-debug-info=${symbols}`]);
  const dir = path.join(root, 'build/ios/ipa');
  const files = fs.readdirSync(dir).filter(file => file.endsWith('.ipa'));
  if (files.length !== 1) throw new Error('Se esperaba un único IPA en build/ios/ipa.');
  const destination = path.join(output, 'ios', files[0]);
  copy(path.join(dir, files[0]), destination);
  console.log(`IPA: ${destination}`);
  return destination;
}

function uploadIos(ipa) {
  // upload-app puede ser una función de la configuración interactiva de zsh.
  const direct = spawnSync('which', ['upload-app'], { cwd: root, stdio: 'ignore' });
  if (direct.status === 0) run('upload-app', [ipa]);
  else run('zsh', ['-ic', 'upload-app "$1"', '_', ipa]);
}

async function main() {
  if (process.argv.includes('--help')) {
    console.log('Uso: node scripts/release.js');
    return;
  }
  git('rev-parse', '--show-toplevel');
  const original = fs.readFileSync(pubspec, 'utf8');
  const match = /^version:\s*(\d+\.\d+\.\d+)\+(\d+)[ \t]*$/m.exec(original);
  if (!match) throw new Error('Se esperaba version: mayor.menor.parche+compilacion en pubspec.yaml.');

  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  try {
    console.log(`Versión actual: ${match[1]}+${match[2]}`);
    const version = await askVersion(rl, match[1]);
    const keepingVersion = version === match[1];
    const nextBuild = keepingVersion ? match[2] : String(Number(match[2]) + 1);
    const build = await ask(rl, `Número de compilación [${nextBuild}]: `,
      s => /^\d+$/.test(s) && Number.isSafeInteger(Number(s)) &&
        (keepingVersion ? Number(s) >= Number(match[2]) : Number(s) > Number(match[2])), nextBuild);
    console.log('\n1) Android (AAB)\n2) iOS (IPA)\n3) Ambos\n4) Solo commit');
    const platform = await ask(rl, 'Selecciona una opción [3]: ', s => /^[1-4]$/.test(s), '3');
    const message = await ask(rl, 'Mensaje del commit: ', s => s.length > 0);
    const tag = `v${version}+${build}`;
    console.log('\nCambios actuales:');
    console.log(git('status', '--short') || '(sin cambios pendientes)');
    if (!await yes(rl, `Actualizar a ${version}+${build} y preparar el release`)) return;

    if (platform === '1' || platform === '3') {
      checkAndroidSigning();
    }
    if ((platform === '2' || platform === '3') && process.platform !== 'darwin') {
      throw new Error('La compilación iOS requiere macOS y Xcode.');
    }
    fs.writeFileSync(pubspec, original.replace(match[0], `version: ${version}+${build}`));

    const output = path.join(root, 'release_builds', `${version}+${build}`);
    let ipa;
    if (platform !== '4') {
      run('flutter', ['clean']);
      run('flutter', ['pub', 'get']);
      if (platform === '1' || platform === '3') buildAndroid(output);
      if (platform === '2' || platform === '3') ipa = buildIos(output);
    }

    // Incluye cambios preparados, sin preparar y archivos nuevos no ignorados.
    run('git', ['add', '-A']);
    run('git', ['commit', '-m', message]);

    if (ipa && await yes(rl, '¿Subir el IPA a App Store Connect con upload-app?')) {
      uploadIos(ipa);
    }
    if (await yes(rl, '¿Enviar el commit y crear/enviar el tag al remoto origin?')) {
      const branch = git('branch', '--show-current');
      if (!branch) throw new Error('No hay una rama activa para enviar.');
      const existing = spawnSync('git', ['rev-parse', '--verify', '--quiet', `refs/tags/${tag}`], {
        cwd: root, stdio: 'ignore',
      });
      if (existing.status === 0) throw new Error(`El tag ${tag} ya existe.`);
      run('git', ['tag', tag]);
      run('git', ['push', 'origin', branch]);
      run('git', ['push', 'origin', tag]);
    }
    console.log('\nRelease terminado.');
  } finally {
    rl.close();
  }
}

main().catch(error => {
  console.error(`Error: ${error.message}`);
  process.exitCode = 1;
});
