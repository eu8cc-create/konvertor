import json
import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / 'src'


def read(path):
    return path.read_text(encoding='utf-8')


def app_version():
    return re.search(r"const APP_VERSION = '([^']+)'", read(SRC / 'index.html')).group(1)


def manifest_version():
    text = read(ROOT / 'android' / 'AndroidManifest.xml')
    code = int(re.search(r'android:versionCode="(\d+)"', text).group(1))
    name = re.search(r'android:versionName="([^"]+)"', text).group(1)
    return code, name


def test_project_layout():
    for path in (
        SRC / 'index.html',
        SRC / 'manifest.json',
        SRC / 'sw.js',
        SRC / 'ico.png',
        ROOT / 'android' / 'AndroidManifest.xml',
        ROOT / 'android' / 'java' / 'ru' / 'konvertor' / 'rubyn' / 'MainActivity.java',
        ROOT / 'docs' / 'CHANGELOG.md',
        ROOT / 'docs' / 'PLAY.md',
        ROOT / 'docs' / 'TEST-ANDROID15.md',
        ROOT / 'scripts' / 'build.ps1',
        ROOT / 'scripts' / 'version.ps1',
        ROOT / 'scripts' / 'snapshot.ps1',
        ROOT / 'scripts' / 'restore.ps1',
        ROOT / 'tests' / 'test_app.py',
    ):
        assert path.exists(), f'missing {path}'


def test_versions_consistent():
    version = (ROOT / 'VERSION').read_text(encoding='utf-8').strip()
    assert re.fullmatch(r'\d+\.\d+\.\d+', version)
    assert app_version() == version
    code, name = manifest_version()
    assert name == version
    assert code >= 2
    assert version in read(ROOT / 'docs' / 'CHANGELOG.md')


def test_manifest_icons_exist():
    manifest = json.loads(read(SRC / 'manifest.json'))
    assert 'RUB' in manifest['name'] and 'CNY' in manifest['name']
    sizes = {icon['sizes'] for icon in manifest['icons']}
    purposes = {icon.get('purpose') for icon in manifest['icons']}
    assert '192x192' in sizes and '512x512' in sizes
    assert 'maskable' in purposes
    for icon in manifest['icons']:
        assert (SRC / icon['src']).exists(), icon['src']


def test_index_integrity():
    text = read(SRC / 'index.html')
    scripts = re.findall(r'(?s)<script>(.*?)</script>', text)
    styles = re.findall(r'(?s)<style>(.*?)</style>', text)
    assert scripts and styles
    js = scripts[-1]
    assert js.count('{') == js.count('}')
    assert js.count('(') == js.count(')')
    assert styles[-1].count('{') == styles[-1].count('}')
    assert not re.search(r'\basync\b|\bawait\b', js), 'async/await is not supported on Android 7'
    assert '?.' not in text, 'optional chaining is not supported on Android 7'
    assert 'window.appBack' in js
    assert 'serviceWorker' in text

    funcs = re.findall(r'function\s+([A-Za-z_$][A-Za-z0-9_$]*)\s*\(', js)
    assert len(funcs) == len(set(funcs)), 'duplicate function declarations'

    ids = set(re.findall(r'id="([^"]+)"', text))
    refs = set(re.findall(r"getElementById\('([^']+)'", js))
    assert refs - {'amt_'} <= ids


def test_service_worker_cache_is_versioned():
    sw = read(SRC / 'sw.js')
    assert re.search(r"const CACHE = 'conv-v\d+'", sw)
    assert "req.mode === 'navigate'" in sw
    assert "cache: 'no-cache'" in sw


def test_no_legacy_numbered_snapshots():
    legacy = [p.name for p in ROOT.iterdir() if p.is_dir() and re.fullmatch(r'\d+', p.name)]
    assert legacy == [], f'legacy snapshot dirs must be removed: {legacy}'


def test_no_build_artifacts_in_root():
    artifacts = [p.name for p in ROOT.iterdir() if p.suffix.lower() in {'.apk', '.aab'}]
    assert artifacts == [], f'build artifacts belong to dist/: {artifacts}'


def test_snapshots_are_tracked_with_metadata():
    snapshots = [p for p in (ROOT / 'snapshots').glob('v*') if p.is_dir()]
    assert snapshots, 'at least one snapshot is required'
    for snap in snapshots:
        meta_path = snap / 'snapshot.json'
        assert meta_path.exists(), f'{snap.name} has no snapshot.json'
        meta = json.loads(read(meta_path))
        assert re.fullmatch(r'\d+\.\d+\.\d+', meta['version'])
        assert meta['version'] == snap.name[1:]
        assert (snap / 'src' / 'index.html').exists()
        assert (snap / 'android' / 'AndroidManifest.xml').exists()
        assert not (snap / 'dist').exists()
        assert not (snap / 'snapshots').exists()


def test_current_version_has_snapshot():
    version = (ROOT / 'VERSION').read_text(encoding='utf-8').strip()
    snapshot = ROOT / 'snapshots' / f'v{version}'
    assert snapshot.exists(), f'run scripts/snapshot.ps1 for v{version}'
    meta = json.loads(read(snapshot / 'snapshot.json'))
    assert meta['version'] == version


def test_no_secrets_in_docs():
    secret = '123' + '456'
    for path in list((ROOT / 'docs').glob('*.md')) + [ROOT / 'README.md']:
        if path.exists():
            assert secret not in read(path), f'keystore password leaked in {path.name}'
