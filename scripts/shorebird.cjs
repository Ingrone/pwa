const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const [action, target, ...options] = process.argv.slice(2);
const publishingRelease = action === 'release';
const platform = target === 'apk' ? 'android' : target;
const dryRun = options.includes('--dry-run');
const staging = options.includes('--staging');

function fail(message) {
  console.error(message);
  process.exit(1);
}

if (!['release', 'patch'].includes(action) ||
    !['android', 'ios'].includes(platform) ||
    (target === 'apk' && !publishingRelease) ||
    (staging && publishingRelease) ||
    options.some(option => !['--staging', '--dry-run'].includes(option))) {
  fail('Use --dry-run for validation or --staging for test patches.');
}

const pubspec = fs.readFileSync(path.join(root, 'pubspec.yaml'), 'utf8');
const version = pubspec.match(/^version:[ \t]*(\d+\.\d+\.\d+\+\d+)[ \t]*$/m)?.[1];
if (!version) fail('Expected a client version like 1.0.51+71 in pubspec.yaml.');

const args = [action, platform];
if (publishingRelease) {
  args.push('--flutter-version=3.47.9');
  if (platform === 'android') {
    if (!dryRun && !fs.existsSync(path.join(root, 'android/key.properties'))) {
      fail('Configure android/key.properties with the Client release signing key.');
    }
    args.push(target === 'apk' ? '--artifact=apk' : '--artifact=aab');
  }
} else {
  // Pin the installed binary, even when another release was updated more recently.
  args.push('--release-version=' + version, '--track=' + (staging ? 'staging' : 'stable'));
}
if (dryRun) args.push('--dry-run');
// Keep all icon glyphs available for subsequent Dart-only UI patches.
args.push('--', '--no-tree-shake-icons');
console.log('PPC TODA Client', version, '• shorebird', ...args);
const result = spawnSync('shorebird', args, { cwd: root, stdio: 'inherit' });
if (result.error) fail(result.error.message);
process.exitCode = result.status ?? 1;
