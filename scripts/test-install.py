#!/usr/bin/env python3
"""설치할 자리 고르기와, 켜져 있는 다른 레토 확인을 시험함. 실제 설치본은 건드리지 않음."""
import importlib.util
from pathlib import Path
import plistlib
import tempfile

spec = importlib.util.spec_from_file_location('build_public', Path(__file__).with_name('build-public.py'))
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)


def app(folder, bundle_id='a.retto'):
    contents = folder / 'Retto.app/Contents'
    contents.mkdir(parents=True)
    (contents / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': bundle_id}))
    return folder / 'Retto.app'


def refuses(work):
    try:
        work()
    except RuntimeError:
        return True
    return False


with tempfile.TemporaryDirectory() as root:
    root = Path(root)
    user, system = root / 'user', root / 'system'
    find = lambda: build.install_destination('a.retto', user, system)
    assert find() == user / 'Retto.app', '아무 데도 없으면 사용자 폴더'
    installed = app(system)
    assert find() == installed, '이미 깔린 자리를 그대로 씀'
    app(user)
    assert refuses(find), '두 곳에 있으면 멈춤'
    assert refuses(lambda: build.install_destination('a.retto', root / 'none', app(root / 'other', 'b.app').parent)), '다른 앱이면 멈춤'
    (root / 'link').mkdir()
    (root / 'link/Retto.app').symlink_to(installed)
    assert refuses(lambda: build.install_destination('a.retto', root / 'link', root / 'none')), '링크면 멈춤'

    running = str(installed / 'Contents/MacOS/Retto')
    build.own_processes = lambda: [('1', running)]
    build.is_diagnostic = lambda pid: False
    assert refuses(lambda: build.check_other_retto_processes('a.retto', set())), '다른 자리의 레토가 켜져 있으면 멈춤'
    build.check_other_retto_processes('a.retto', {running})
    build.check_other_retto_processes('b.app', set())
    build.is_diagnostic = lambda pid: True
    build.check_other_retto_processes('a.retto', set())

# 켰는데 바로 꺼졌으면 한 번 더 켜고, 그래도 없으면 알림.
opened = []
build.run = lambda args, **_: opened.append(args) or ''
build.running_install_processes = lambda _: ['1'] if len(opened) == 2 else []
build.launch_installed(Path('/none'), set(), wait=0)
assert len(opened) == 2
build.running_install_processes = lambda _: []
assert refuses(lambda: build.launch_installed(Path('/none'), set(), wait=0))
print('설치 자리 시험 통과')
