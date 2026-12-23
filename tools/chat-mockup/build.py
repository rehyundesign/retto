#!/usr/bin/env python3
"""레토 대화 창의 상태별 화면을 한 장에 모은 목업을 만듦.

대화 화면은 macos/Sources/AssistantPage.swift 의 웹 화면을 그대로 꺼내 씀.
입력칸, 아래 줄, 스킬 목록, 모델 메뉴는 AssistantWindow.swift 의 맥 부품을 board.html 에 옮겨 그림.
사용: python3 tools/chat-mockup/build.py [나올 파일]
"""
import base64
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ICONS = {"pr": "pull-request", "list": "checklist", "find": "search"}


def page_html() -> str:
    source = (ROOT / "macos/Sources/AssistantPage.swift").read_text(encoding="utf-8")
    found = re.search(r'func assistantPageHTML\(\) -> String \{\s*#"""\n(.*?)\n"""#', source, re.S)
    if not found:
        sys.exit("AssistantPage.swift 에서 웹 화면을 찾지 못함")
    icons = {}
    for key, name in ICONS.items():
        svg = (ROOT / f"assets/assistant-icons/{name}.svg").read_text(encoding="utf-8")
        icons[key] = svg.replace("<svg ", '<svg aria-hidden="true" ')
    html = found.group(1)
    if "/*JUA*/" in html or r"\#(assistantJuaFontFace())" not in html:
        sys.exit("AssistantPage.swift 의 글꼴 자리가 바뀜. build.py 확인 필요")
    html = html.replace(r"\#(assistantJuaFontFace())", "/*JUA*/")
    html = html.replace(r"\#(assistantIconsJSON())", json.dumps(icons, ensure_ascii=False))
    if r"\#(" in html:
        sys.exit("AssistantPage.swift 에 목업이 모르는 끼움 자리가 생김. build.py 에 추가 필요")
    return html


def script_json(value) -> str:
    return json.dumps(value, ensure_ascii=False).replace("</", "<\\/").replace("<!--", "<\\!--")


def main() -> None:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE / "레토-대화-창-목업.html"
    jua = base64.b64encode((ROOT / "assets/Jua-Regular.ttf").read_bytes()).decode()
    board = (HERE / "board.html").read_text(encoding="utf-8")
    for slot in ("/*PAGE*/null", "/*JUA64*/"):
        if board.count(slot) != 1:
            sys.exit(f"board.html 에 {slot} 자리가 하나가 아님")
    board = board.replace("/*PAGE*/null", script_json(page_html())).replace("/*JUA64*/", jua)
    out.write_text(board, encoding="utf-8")
    print(out)


if __name__ == "__main__":
    main()
