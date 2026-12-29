#!/usr/bin/env python3
"""Build the downloadable Mac app using only versioned sources and artwork."""
import argparse
import concurrent.futures
import ctypes
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
VERSION = '0.12.3'
CHECKS = ['--transcript-stream-self-test', '--frame-cache-self-test', '--self-test', '--self-test-all-skins', '--self-test-slack', '--self-test-codex-input',
          '--self-test-status-rendering', '--amu-approved-self-test', '--amu-approved-state-test',
          '--amu-random-state-test', '--hachuping-self-test', '--hachuping-state-self-test',
          '--hana-self-test', '--hana-ground-self-test', '--hana-gaze-self-test',
          '--angel-self-test', '--angel-interactions-state-test', '--howl-state-self-test',
          '--jeanne-state-self-test', '--pichi-self-test', '--chocolat-self-test', '--classic-gaze-self-test',
          '--self-test-assistant', '--self-test-assistant-keys', '--self-test-assistant-terminal',
          '--self-test-assistant-fork', '--self-test-assistant-workbench']


def run(args, **kwargs):
    result = subprocess.run(list(map(str, args)), capture_output=True, text=True, **kwargs)
    if result.returncode:
        raise RuntimeError(f'{args[0]} failed\n{result.stdout[-4000:]}{result.stderr[-4000:]}')
    return result.stdout


def clone(source, target):
    """내용을 복사하지 않고 같은 디스크 조각을 가리키게 함(APFS). 그림이 1.5GB 라 빌드마다 그만큼 디스크를 더 썼음(2026-12-28).
    둘 중 하나를 고치면 고친 쪽만 따로 저장됨. 다른 디스크이거나 못 하면 그냥 복사함."""
    source, target = os.fspath(source), os.fspath(target)
    if os.path.islink(source) or ctypes.CDLL(None).clonefile(os.fsencode(source), os.fsencode(target), 0):
        return shutil.copy2(source, target, follow_symlinks=False)
    return target


def dev_version():
    # 공개판과 같은 번호를 쓰면 설치된 앱이 어느 쪽인지 알 수 없어, 이 맥에서 쓰는 빌드에는 -dev 를 붙임.
    return f'{VERSION}-dev'


def install_destination(bundle_id, user_apps, system_apps=Path('/Applications')):
    default = user_apps / 'Retto.app'
    installed = []
    for candidate in (default, system_apps / 'Retto.app'):
        if candidate.is_symlink():
            raise RuntimeError(f'Retto installation is a symbolic link: {candidate}')
        if not candidate.exists():
            continue
        try:
            current = plistlib.loads((candidate / 'Contents/Info.plist').read_bytes())
        except (OSError, ValueError) as error:
            raise RuntimeError(f'Could not verify the app at {candidate}') from error
        if not isinstance(current, dict) or current.get('CFBundleIdentifier') != bundle_id:
            raise RuntimeError(f'The app at {candidate} has a different bundle identifier')
        installed.append(candidate)
    if len(installed) > 1:
        raise RuntimeError('Retto is already installed at both paths: ' + ', '.join(map(str, installed)))
    return installed[0] if installed else default


def own_processes():
    for line in run(['ps', '-axo', 'uid=,pid=,comm=']).splitlines():
        parts = line.strip().split(None, 2)
        if len(parts) == 3 and parts[0] == str(os.getuid()):
            yield parts[1], parts[2]


def is_diagnostic(pid):
    """--self-test 처럼 옵션을 붙여 띄운 레토. 다른 작업 폴더의 검사가 도는 중이어도 설치를 막지 않게 함."""
    result = subprocess.run(['ps', '-p', pid, '-o', 'args='], capture_output=True, text=True)
    return result.returncode != 0 or '/Contents/MacOS/Retto --' in result.stdout


def check_other_retto_processes(bundle_id, executables):
    for pid, path in own_processes():
        if path in executables or not path.endswith('.app/Contents/MacOS/Retto') or is_diagnostic(pid):
            continue
        bundle = Path(path).parents[2]
        try:
            info = plistlib.loads((bundle / 'Contents/Info.plist').read_bytes())
        except (OSError, ValueError):
            continue
        if isinstance(info, dict) and info.get('CFBundleIdentifier') == bundle_id:
            raise RuntimeError(f'Quit the other running Retto before installing: {bundle}')


def running_install_processes(executables):
    return [pid for pid, path in own_processes() if path in executables]


def stop_install_processes(executables):
    for pid in running_install_processes(executables):
        run(['kill', '-TERM', pid])
    deadline = time.monotonic() + 5
    while running_install_processes(executables):
        if time.monotonic() >= deadline:
            raise RuntimeError('Retto did not exit before installation')
        time.sleep(0.05)


def launch_installed(destination, executables, wait=5):
    """켜고 나서 정말 떠 있는지 봄. 막 꺼진 레토를 켜져 있다고 보고 바로 꺼졌으면 한 번 더 켬."""
    for _ in range(2):
        run(['open', '-a', destination])
        time.sleep(wait)
        if running_install_processes(executables):
            return
    raise RuntimeError(f'Retto was installed but is not running: {destination}')


def sign_local(app, bundle_id):
    # 기본 ad hoc 서명은 빌드마다 신원이 바뀌어 macOS 폴더 접근 허용이 풀림. 이 맥에서만 쓰는 앱은 번들 ID로 고정함.
    run(['codesign', '--force', '--deep', '--sign', '-',
         f'-r=designated => identifier "{bundle_id}"', app])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app-only', action='store_true')
    parser.add_argument('--keep-build', action='store_true', help='Keep the full build directory after --install.')
    parser.add_argument('--install', action='store_true')
    args = parser.parse_args()
    info = plistlib.loads((ROOT / 'macos/Info.plist').read_bytes())
    user_apps = Path.home() / 'Applications'
    destination = install_destination(info['CFBundleIdentifier'], user_apps) if args.install else None
    if destination is not None:
        executables = {str(destination / 'Contents/MacOS/Retto'),
                       str(ROOT / 'macos/build/Retto.app/Contents/MacOS/Retto')}
        check_other_retto_processes(info['CFBundleIdentifier'], executables)
    work = Path(tempfile.mkdtemp(prefix='retto-public-')).resolve()
    app = work / 'Retto.app'
    contents = app / 'Contents'
    resources = contents / 'Resources'
    binary = contents / 'MacOS/Retto'
    binary.parent.mkdir(parents=True)
    resources.mkdir()
    manifest = json.loads((ROOT / 'macos/runtime-resources.json').read_text())['resources']
    for relative, item in manifest.items():
        source = (ROOT / item['source']).resolve()
        target = resources / relative
        if not source.is_relative_to(ROOT) or not target.resolve().is_relative_to(resources):
            raise ValueError('Resource path escapes project or bundle')
        if hashlib.sha256(source.read_bytes()).hexdigest() != item['sha256']:
            raise ValueError(f'Resource mismatch: {relative}')
        target.parent.mkdir(parents=True, exist_ok=True)
        clone(source, target)
    for name in ['spritesheet-rilakkuma.webp', 'spritesheet-rilakkuma-cape.webp']:
        assert (resources / name).is_file(), 'All fourteen approved skins must be included'
    # 복제는 내려받은 주소 같은 확장 속성까지 가져옴. 배포본과 서명에 섞이지 않게 지움. 원본 파일은 그대로임.
    run(['xattr', '-cr', resources])
    hook = resources / 'hook'
    hook.mkdir()
    for name in ['hook.cjs', 'hook.sh', 'install.cjs']:
        shutil.copy2(ROOT / 'hook' / name, hook / name)
    shutil.copytree(ROOT / 'hook/lib', hook / 'lib')
    (hook / 'hook.sh').chmod(0o755)
    revision = run(['git', '-C', ROOT, 'rev-parse', 'HEAD']).strip()
    version = dev_version() if args.app_only else VERSION
    info.update(CFBundleShortVersionString=version,
                CFBundleVersion=run(['git', '-C', ROOT, 'rev-list', '--count', 'HEAD']).strip(),
                RettoBuildStamp=f'{version} · {revision[:9]}')
    (contents / 'Info.plist').write_bytes(plistlib.dumps(info))
    print(f'Compiling Retto {VERSION}; build directory: {work}', flush=True)
    run(['swiftc', '-O', '-whole-module-optimization', '-module-name', 'Retto',
         '-module-cache-path', work / 'module-cache', '-target', 'arm64-apple-macos13.0',
         '-framework', 'AppKit', '-framework', 'ServiceManagement',
         *sorted((ROOT / 'macos/Sources').glob('*.swift')), '-o', binary])
    sign_local(app, info['CFBundleIdentifier'])
    run(['codesign', '--verify', '--deep', '--strict', app])

    def check(flag):
        output = run([binary, flag], timeout=240)
        (work / (flag[2:] + '.log')).write_text(output)
        print(flag + ' PASS', flush=True)

    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(check, CHECKS))
    for name in ['test-codex-status-stream.py', 'test-status-reliability.py', 'test-external-read.py']:
        output = run(['python3', ROOT / 'scripts' / name, binary], timeout=240)
        (work / (name + '.log')).write_text(output)
        print(name + ' PASS', flush=True)
    report = {'version': VERSION, 'revision': revision, 'app': str(app),
              'publicResources': len(manifest), 'checks': CHECKS, 'personalSkinsExcluded': False}
    if not args.app_only:
        stage = work / f'Retto {VERSION}'
        stage.mkdir()
        public = stage / 'Retto.app'
        shutil.copytree(app, public, copy_function=clone)
        # 배포본은 다른 앱이 허용을 물려받지 못하게 기본 ad hoc 서명으로 되돌림.
        run(['codesign', '--force', '--deep', '--sign', '-', public])
        run(['codesign', '--verify', '--deep', '--strict', public])
        (stage / 'Applications').symlink_to('/Applications')
        (stage / '먼저-읽어주세요.txt').write_text(
            (ROOT / 'scripts/beta-readme.txt').read_text().replace('__VERSION__', VERSION))
        shutil.copy2(ROOT / 'scripts/doctor.command', stage / '진단.command')
        output = ROOT / 'dist'
        output.mkdir(exist_ok=True)
        # hdiutil never changes the installed app or Finder preferences.
        dmg = output / f'Retto-{VERSION}.dmg'
        if dmg.exists():
            raise FileExistsError(f'Release artifact already exists: {dmg}')
        run(['hdiutil', 'create', '-volname', f'Retto {VERSION}', '-srcfolder', stage,
             '-format', 'UDZO', '-imagekey', 'zlib-level=9', dmg], timeout=600)
        report['dmg'] = str(dmg)
        report['sha256'] = hashlib.sha256(dmg.read_bytes()).hexdigest()
        print(f'DMG: {dmg}\nSHA256: {report["sha256"]}', flush=True)
    (work / 'verification.json').write_text(json.dumps(report, indent=2) + '\n')
    if destination is not None:
        if install_destination(info['CFBundleIdentifier'], user_apps) != destination:
            raise RuntimeError('The Retto installation path changed during the build')
        destination.parent.mkdir(parents=True, exist_ok=True)
        if not os.access(destination.parent, os.W_OK | os.X_OK):
            raise PermissionError(f'Cannot install Retto in {destination.parent}')
        backup = work / 'Retto-before.app'
        # Retain private art on the creator’s Mac; public artifacts stay unchanged.
        local = work / 'Retto-local.app'
        shutil.copytree(app, local, copy_function=clone)
        info.update(CFBundleShortVersionString=dev_version(), RettoBuildStamp=f'{dev_version()} · {revision[:9]}')
        (local / 'Contents/Info.plist').write_bytes(plistlib.dumps(info))
        for name in ['spritesheet-rilakkuma.webp', 'spritesheet-rilakkuma-cape.webp']:
            old = destination / 'Contents/Resources' / name
            if old.exists():
                shutil.copy2(old, local / 'Contents/Resources' / name)
        sign_local(local, info['CFBundleIdentifier'])
        run(['codesign', '--verify', '--deep', '--strict', local])
        check_other_retto_processes(info['CFBundleIdentifier'], executables)
        cleared = False
        try:
            stop_install_processes(executables)
            if destination.exists():
                os.replace(destination, backup)
            cleared = True
            shutil.move(local, destination)
            run(['codesign', '--verify', '--deep', '--strict', destination])
        except Exception:
            # 옛 앱을 치운 뒤에 있는 것은 덜 옮겨졌거나 서명이 틀린 새 앱임.
            if cleared and destination.exists():
                os.replace(destination, work / 'Retto-failed.app')
            if backup.exists():
                os.replace(backup, destination)
            # 옛 레토를 끈 뒤에 실패하면 꺼진 채 두지 않고 다시 켬.
            if destination.exists() and not running_install_processes(executables):
                run(['open', '-a', destination])
            raise
        launch_installed(destination, executables)
        if not args.keep_build:
            # 임시 폴더의 앱도 macOS 앱 목록에 올라가 레토가 여러 개로 보임. 직전 설치본만 앱이 아닌 이름으로 남김.
            shutil.rmtree(app)
            shutil.rmtree(work / 'module-cache', ignore_errors=True)
            shutil.rmtree(work / f'Retto {VERSION}', ignore_errors=True)
            if backup.exists():
                os.replace(backup, work / 'Retto-before.bak')
    print(f'VERIFIED: {work}', flush=True)


if __name__ == '__main__':
    main()
