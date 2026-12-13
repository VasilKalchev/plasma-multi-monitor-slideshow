#!/usr/bin/env python3
"""Prints the KDE Store description, in BBCode, made from README.md.

The store page and the README say the same thing, so the README is the
source. Parts between <!-- github-only --> and <!-- /github-only --> are
left out. The rest may use headings, paragraphs, bullet and numbered
lists (one level), **bold**, `code`, links and pictures: no tables or
code blocks.

Pictures point to the small crops in docs/images/store/, because the
store and Discover don't scale pictures down to their columns (720 px, and
about 650 px in a Discover window 940 px wide). Their links are to
the release's tag (v and the version in metadata.json), so later changes
to the pictures can't break the store page; they work once the tag is on
GitHub. To fix a picture after the release, link them at a later commit
with --pictures. Relative links point to the file on GitHub. The store joins
single line breaks, so every block is followed by an empty line. A list is
one line: the store's API, which Discover reads, turns every line break into
a <br>, also inside lists, and Discover shows those as gaps between the items.

Usage: utils/make-store-description.py [--pictures COMMIT] [README.md] > description.bbcode
"""

import argparse
import json
import os
import re
import sys

RAW = "https://raw.githubusercontent.com/VasilKalchev/plasma-multi-monitor-slideshow/"
REPO = "https://github.com/VasilKalchev/plasma-multi-monitor-slideshow/blob/main/"


def picture(path):
    name = os.path.basename(path)
    if not os.path.exists(os.path.join(ROOT, "docs/images/store", name)):
        sys.exit(f"docs/images/store/{name} is missing: make a small crop of {path}")
    return f"[img]{RAW}{PICTURES}/docs/images/store/{name}[/img]"


def link(url):
    if re.match(r"[a-z]+:", url):
        return url
    if url.startswith("#"):
        sys.exit(f"anchor link {url} has no target on the store: put it in a github-only part")
    return REPO + url


def inline(text):
    text = re.sub(r"!\[[^\]]*\]\(([^)]+)\)", lambda m: picture(m.group(1)), text)
    text = re.sub(r"\[([^\]]+)\]\(([^)]+)\)",
                  lambda m: f"[url={link(m.group(2))}]{m.group(1)}[/url]", text)
    text = re.sub(r"\*\*(.+?)\*\*", r"[b]\1[/b]", text)
    text = re.sub(r"`([^`]+)`", r"\1", text)
    return text


def blocks(lines):
    """Splits the lines into blocks: paragraphs, list items, headings."""
    block = []
    for line in lines:
        starts_item = re.match(r"(- |\d+\. )", line)
        if not line.strip() or line.startswith("#") or starts_item:
            if block:
                yield block
            block = []
        if line.startswith("#"):
            yield [line]
        elif line.strip():
            block.append(line.strip())
    if block:
        yield block


def convert(text):
    text = re.sub(r"<!-- github-only -->.*?<!-- /github-only -->\n?", "", text, flags=re.S)
    if "```" in text or re.search(r"^\|", text, re.M):
        sys.exit("code blocks and tables can't go on the store: put them in a github-only part")
    out = []
    in_list = False
    for block in blocks(text.splitlines()):
        first = block[0]
        bullet = first.startswith("- ")
        if in_list and not bullet:
            out.append("[/list]\n\n")
            in_list = False
        if first.startswith("# "):
            continue  # the store shows the product's name already
        if first.startswith("#"):
            out.append(f"[b]{inline(first.lstrip('# '))}[/b]\n\n")
        elif bullet:
            if not in_list:
                out.append("[list]")
                in_list = True
            out.append("[*]" + inline(" ".join(block)[2:]))
        else:
            out.append(inline(" ".join(block)) + "\n\n")
    if in_list:
        out.append("[/list]")
    return "".join(out).strip() + "\n"


ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with open(os.path.join(ROOT, "metadata.json"), encoding="utf-8") as f:
    TAG = "v" + json.load(f)["KPlugin"]["Version"]
parser = argparse.ArgumentParser(description="Prints the KDE Store description, made from README.md.")
parser.add_argument("--pictures", metavar="COMMIT", default=TAG,
                    help="the commit or tag to link the pictures at (default: %(default)s)")
parser.add_argument("readme", nargs="?", default=os.path.join(ROOT, "README.md"))
args = parser.parse_args()
PICTURES = args.pictures
with open(args.readme, encoding="utf-8") as f:
    sys.stdout.write(convert(f.read()))
