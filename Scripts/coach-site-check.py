#!/usr/bin/env python3
"""coach-site-check.py — the rules every page in CoachSite/ must keep. No Xcode, no network.

The Coach site workflow runs this before it deploys; run it by hand after editing a page.

1. Nothing loads from another origin, and there is no script at all: every page carries the exact
   Content-Security-Policy below, and has no <script>, <iframe>, <form> or inline style.
2. Every link is a path on this site, a mailto to the support address, or a plain link to fernlet.com.
3. Every file a page names exists.
4. Fernlet Coach is NOT released. Until it is, every page says "not available yet" and no page names
   a store, TestFlight or a download. When the app ships, change RELEASED below in the same commit
   as the pages (CoachSite/README.md lists what else changes).
"""
import pathlib
import re
import sys

SITE = pathlib.Path(__file__).resolve().parent.parent / "CoachSite"
CSP = "default-src 'none'; style-src 'self'; img-src 'self'; base-uri 'none'; form-action 'none'"
RELEASED = False
ALLOWED_OUT = re.compile(r"^(https://fernlet\.com/|https://coach\.fernlet\.com/[^\"]*|mailto:fernletapp@gmail\.com)$")
FORBIDDEN_TAGS = re.compile(r"<(script|iframe|form|object|embed|style)\b|\sstyle=|\son[a-z]+=", re.I)
STORE_WORDS = re.compile(r"app store|testflight|apps\.apple\.com|download (it|the app|fernlet coach) (now|today)", re.I)


def main() -> int:
    problems = []
    pages = sorted(SITE.rglob("*.html"))
    if not pages:
        problems.append("CoachSite/ has no pages")
    for page in pages:
        name = page.relative_to(SITE)
        text = page.read_text(encoding="utf-8")
        if f'<meta http-equiv="Content-Security-Policy" content="{CSP}">' not in text:
            problems.append(f"{name}: the Content-Security-Policy meta tag is missing or changed")
        found = FORBIDDEN_TAGS.search(text)
        if found:
            problems.append(f"{name}: not allowed on this site: {found[0].strip()}")
        for target in re.findall(r'(?:href|src)="([^"]*)"', text):
            if target.startswith("#"):
                continue
            if target.startswith("/"):
                local = SITE / target.lstrip("/").split("#")[0]
                if not (local.is_file() or (local / "index.html").is_file()):
                    problems.append(f"{name}: {target} does not exist")
            elif not ALLOWED_OUT.match(target):
                problems.append(f"{name}: {target} is not a path on this site or an allowed link")
        if not RELEASED:
            if "not available yet" not in text.lower():
                problems.append(f"{name}: must say the app is not available yet")
            found = STORE_WORDS.search(text)
            if found:
                problems.append(f'{name}: names a store or a download before release: "{found[0]}"')
    css = (SITE / "style.css").read_text(encoding="utf-8")
    if re.search(r"@import|url\(", css):
        problems.append("style.css: no @import or url() — the site loads nothing but its own pages, pictures and this file")
    headers = (SITE / "_headers").read_text(encoding="utf-8")
    if CSP not in headers:
        problems.append("_headers: its Content-Security-Policy no longer matches the pages'")
    for problem in problems:
        print(f"::error::{problem}")
    if not problems:
        print(f"Coach site: {len(pages)} pages checked, nothing wrong.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
