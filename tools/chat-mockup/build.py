#!/usr/bin/env python3
"""레토 대화 창을 앱처럼 눌러 보는 목업을 만듦.

대화 화면은 macos/Sources/AssistantPage.swift 의 웹 화면을 그대로 꺼내 씀.
입력칸, 메뉴, 설정 값은 AssistantWindow.swift 의 맥 부품을 board.html 에 옮겨 그림.
옆 보기, 바뀐 파일 카드, 허락 카드처럼 앱에 아직 없는 기능의 디자인도 board.html 에 있음.
사용: python3 tools/chat-mockup/build.py [나올 파일] [--page <다른 작업 폴더의 AssistantPage.swift>]
새 대화 아이콘 시안: python3 tools/chat-mockup/build.py --forest-home
"""
import base64
import json
import re
import sys
from pathlib import Path
from urllib.parse import quote

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ICONS = {"pr": "pull-request", "list": "checklist", "find": "search"}


def page_html(page: Path) -> str:
    if not page.is_file():
        sys.exit(f"파일이 없음: {page}")
    source = page.read_text(encoding="utf-8")
    if "data-sw" not in source:
        sys.exit(f"{page} 가 새 설정 화면 전 버전이라 목업과 안 맞음. --page 로 새 버전 파일을 넘겨야 함")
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


def replace_once(source: str, before: str, after: str) -> str:
    if source.count(before) != 1:
        sys.exit(f"목업에서 바꿀 자리가 하나가 아님: {before}")
    return source.replace(before, after, 1)


def forest_home_page(html: str) -> str:
    search_svg = (ROOT / "assets/assistant-icons/search.svg").read_text(encoding="utf-8")
    search_url = quote(search_svg.strip(), safe="")
    css = (HERE / "icon-preview.css").read_text(encoding="utf-8")
    search_style = f':root{{--search-art:url("data:image/svg+xml,{search_url}")}}'
    return replace_once(html, "</style>", f"{search_style}\n{css}\n</style>")


def main() -> None:
    args = sys.argv[1:]
    forest_home = "--forest-home" in args
    if forest_home:
        args.remove("--forest-home")
    page = ROOT / "macos/Sources/AssistantPage.swift"
    if "--page" in args:
        at = args.index("--page")
        if at + 1 >= len(args):
            sys.exit("--page 뒤에 파일 경로가 필요함")
        page = Path(args[at + 1])
        del args[at:at + 2]
    default_name = "레토-새-대화-아이콘-목업.html" if forest_home else "레토-대화-창-목업.html"
    out = Path(args[0]) if args else HERE / default_name
    jua = base64.b64encode((ROOT / "assets/Jua-Regular.ttf").read_bytes()).decode()
    board = (HERE / "board.html").read_text(encoding="utf-8")
    for slot in ("/*PAGE*/null", "/*JUA64*/"):
        if board.count(slot) != 1:
            sys.exit(f"board.html 에 {slot} 자리가 하나가 아님")
    html = page_html(page)
    if forest_home:
        html = forest_home_page(html)
        board = replace_once(board, "let cur=convs[0].id,", "let cur=null,")
    board = board.replace("/*PAGE*/null", script_json(html)).replace("/*JUA64*/", jua)
    out.write_text(board, encoding="utf-8")
    print(out)


if __name__ == "__main__":
    main()
