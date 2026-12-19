"""检查 Git 跟踪的 Markdown 正文标点。

解析以仓内现有的 Markdown 写法为限，仅覆盖 CommonMark 的部分语法。
"""

import html
from html.entities import html5
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import unicodedata


SPEC = "specs/writing/punctuation.md"
EXCEPTIONS = "scripts/punctuation_exceptions.json"
WHITELIST_HEADING = "## 特殊符号白名单"
WHITELIST_COLUMNS = ("符号", "含义", "适用场景", "正例")
QUOTE_PREFIX = re.compile(r" {0,3}> ?")
LIST_PREFIX = re.compile(r" {0,3}(?:[-+*]|[0-9]{1,9}[.)])(?: {1,4}(?=\S)| |$)")
FENCE = re.compile(r" {0,3}(`{3,}|~{3,})(.*)")
ATX_HEADING = re.compile(r" {0,3}#{1,6}(?:[ \t]|$)")
BLOCK_SEPARATOR = re.compile(r" {0,3}(?:=+|-+|(?:\* *){3,}|(?:- *){3,}|(?:_ *){3,}) *")
BACKTICKS = re.compile(r"`+")
ASCII_ESCAPE = r"\\[!-/:-@\[-`{-~]"
BRACKET = re.compile(rf"{ASCII_ESCAPE}|[\[\]]")
ANGLE_DESTINATION = re.compile(rf"<(?:{ASCII_ESCAPE}|[^<>\\])*>")
REFERENCE_PREFIX = re.compile(rf" {{0,3}}\[(?:{ASCII_ESCAPE}|[^\[\]\\])+\]:[ \t]*")
LINK_TITLE = rf'''(?:"(?:{ASCII_ESCAPE}|[^"\\])*"|'(?:{ASCII_ESCAPE}|[^'\\])*'|\((?:{ASCII_ESCAPE}|[^()\\])*\))'''
LINK_END = re.compile(rf"(?:[ \t]+{LINK_TITLE})?[ \t]*\)")
REFERENCE_END = re.compile(rf"(?:[ \t]+{LINK_TITLE})?[ \t]*$")
ENTITY = re.compile(rf"{ASCII_ESCAPE}|&(?:#[0-9]{{1,7}}|#[xX][0-9A-Fa-f]{{1,6}}|[A-Za-z][A-Za-z0-9]{{1,31}});")
# Emoji=Yes 的非 ASCII、非 S 类码位及 Unicode 17 新增的图形码位。
# 数据来源：https://www.unicode.org/Public/17.0.0/ucd/emoji/emoji-data.txt
# Unicode License V3 见仓库根目录 LICENSE 的 Unicode Emoji Data 一节。
EMOJI_OUTSIDE_SYMBOL_CATEGORIES = frozenset(
    "\u203c\u2049\u2139\u3030\u303d"
    "\U0001f6d8\U0001fa8a\U0001fa8e\U0001fac8\U0001facd\U0001faea\U0001faef"
)


def git(*args):
    return subprocess.check_output(["git", *args], timeout=15)


def tracked_markdown():
    entries = git("ls-files", "--stage", "-z", "--", ":(top,glob)**/*.md",
                  ":(top,exclude)CHANGELOG.md", ":(top,glob,exclude)game/addons/**",
                  ":(top,glob,exclude)game/.godot/**", ":(top,glob,exclude)game/reports/**")
    for entry in entries.split(b"\0"):
        if not entry:
            continue
        metadata, path = entry.split(b"\t", 1)
        mode, _, stage = metadata.split()
        if mode in (b"100644", b"100755") and stage == b"0":
            yield os.fsdecode(path)


def read_file(path, *, staged):
    if staged:
        return git("show", f":{path}").decode("utf-8")
    return Path(path).read_text(encoding="utf-8")


def table_cells(line):
    """按未转义的竖线拆分表格单元格。"""
    line = line.strip()
    boundaries = [index for index, char in enumerate(line) if char == "|" and not is_escaped(line, index)]
    if not boundaries:
        return [line]
    start = 1 if boundaries[0] == 0 else 0
    end = len(line) - 1 if boundaries[-1] == len(line) - 1 else len(line)
    separators = [start - 1, *(index for index in boundaries if start <= index < end), end]
    return [line[left + 1:right].strip() for left, right in zip(separators, separators[1:])]


def load_whitelist(spec):
    lines = spec.splitlines()
    try:
        heading = lines.index(WHITELIST_HEADING)
    except ValueError as error:
        raise ValueError(f"Missing symbol whitelist heading in {SPEC}.") from error

    header = heading + 1
    while header < len(lines) and not lines[header].lstrip().startswith(("|", "#")):
        header += 1
    if header == len(lines) or tuple(table_cells(lines[header])) != WHITELIST_COLUMNS:
        raise ValueError(f"{SPEC}:{header + 1}: Missing or malformed symbol whitelist table header.")
    delimiter = table_cells(lines[header + 1]) if header + 1 < len(lines) else []
    if len(delimiter) != len(WHITELIST_COLUMNS) or not all(re.fullmatch(r":?-{3,}:?", cell) for cell in delimiter):
        raise ValueError(f"{SPEC}:{header + 2}: Missing or malformed symbol whitelist table separator.")

    symbols = set()
    for index, line in enumerate(lines[header + 2:], header + 3):
        if not line.lstrip().startswith("|"):
            break
        cells = table_cells(line)
        if not line.rstrip().endswith("|") or len(cells) != len(WHITELIST_COLUMNS):
            raise ValueError(f"{SPEC}:{index}: Expected {len(WHITELIST_COLUMNS)} columns in symbol whitelist row.")
        for symbol in cells[0].split("、"):
            symbol = symbol.strip().strip("`")
            if len(symbol) != 1:
                raise ValueError(f"{SPEC}:{index}: Invalid whitelist symbol: {cells[0]}")
            symbols.add(symbol)
    if not symbols:
        raise ValueError(f"{SPEC}:{header + 3}: Missing symbol whitelist table rows.")
    return symbols


def load_exceptions(config):
    entries = json.loads(config)
    if not isinstance(entries, dict) or any(
        not literal.strip() or not isinstance(source, str) or not source.strip()
        for literal, source in entries.items()
    ):
        raise ValueError(f"Expected fixed names with source references in {EXCEPTIONS}.")
    if not entries:
        return None
    literals = sorted(entries, key=len, reverse=True)
    return re.compile("|".join(map(re.escape, literals)))


def is_escaped(text, index):
    start = index
    while start > 0 and text[start - 1] == "\\":
        start -= 1
    return (index - start) % 2 == 1


def continue_containers(line, containers):
    """沿已打开的引用和列表逐层消费前缀，直至第一处不匹配。"""
    position = 0
    for depth, indent in enumerate(containers):
        if indent is None:
            quote = QUOTE_PREFIX.match(line, position)
            if not quote:
                return depth, position
            position = quote.end()
        elif line.startswith(" " * indent, position):
            position += indent
        else:
            return depth, position
    return len(containers), position


def open_containers(line, position, containers):
    """列表的续行按标记列宽缩进，引用的续行保留引用标记。"""
    while True:
        quote = QUOTE_PREFIX.match(line, position)
        if quote:
            containers.append(None)
            position = quote.end()
            continue
        item = LIST_PREFIX.match(line, position)
        if not item:
            return position
        containers.append(item.end() - position)
        position = item.end()


def mask_comments(line, in_comment):
    # 保留注释两侧的文字，并让注释内的反引号失去分隔符作用。
    masked = []
    position = 0
    while position < len(line):
        if in_comment:
            end = line.find("-->", position)
            if end == -1:
                return "".join(masked) + " " * (len(line) - position), True
            end += len("-->")
            masked.append(" " * (end - position))
            position = end
            in_comment = False
            continue
        prose = mask_inline_code(line[position:])
        openings = re.finditer(r"<!--", prose)
        start = next((position + match.start() for match in openings
                      if not is_escaped(line, position + match.start())), len(line))
        masked.append(line[position:start])
        position = start
        in_comment = start != len(line)
    return "".join(masked), in_comment


def markdown_blocks(text):
    """产出正文块的起始行和内容，保留块内换行。"""
    block = []
    containers = []
    fence = None
    in_comment = False
    for number, raw_line in enumerate(text.split("\n"), 1):
        line = raw_line.removesuffix("\r").expandtabs(4)
        depth, position = continue_containers(line, containers)
        if fence and depth == len(containers):
            closing = FENCE.fullmatch(line[position:])
            if closing and closing[1].startswith(fence) and not closing[2].strip():
                fence = None
            continue
        if fence and not line.strip() and all(indent is not None for indent in containers[depth:]):
            continue
        fence = None

        old_containers = len(containers)
        blank = not line[position:].strip()
        if not blank or depth == old_containers:
            del containers[depth:]
        body_start = position if in_comment or blank else open_containers(line, position, containers)
        body = line[body_start:]
        marker = None if in_comment else FENCE.fullmatch(body)
        opening_fence = marker and (marker[1][0] == "~" or "`" not in marker[2])
        if not opening_fence:
            body, in_comment = mask_comments(body, in_comment)
        single_line_block = ATX_HEADING.match(body) or BLOCK_SEPARATOR.fullmatch(body) or reference_destination(body)
        if block and (depth != old_containers or body_start != position
                      or opening_fence or single_line_block or not body.strip()):
            yield start, "\n".join(block)
            block = []
        if opening_fence:
            fence = marker[1]
        elif single_line_block:
            yield number, body
        elif body.strip():
            if not block:
                start = number
            block.append(body)
    if block:
        yield start, "\n".join(block)


def prose_lines(start, block):
    lines = block.split("\n")
    if len(lines) >= 2 and "|" in lines[0]:
        header = table_cells(lines[0])
        delimiter = table_cells(lines[1])
        if len(header) == len(delimiter) and all(re.fullmatch(r":?-+:?", cell) for cell in delimiter):
            for number, row in enumerate(lines, start):
                if number != start + 1:
                    for cell in table_cells(row):
                        yield number, mask_inline_code(cell)
            return
    yield from enumerate(mask_inline_code(block).split("\n"), start)


def mask_inline_code(text):
    runs = list(BACKTICKS.finditer(text))
    # 每种长度只与下一个等长的反引号串配对。
    next_run = {}
    closers = {}
    for run in reversed(runs):
        length = len(run[0])
        if length in next_run:
            closers[run.start()] = next_run[length]
        next_run[length] = run

    parts = []
    end = 0
    for run in runs:
        if run.start() < end:
            continue
        if is_escaped(text, run.start()):
            continue
        closing = closers.get(run.start())
        if closing:
            parts.append(text[end:run.start()])
            parts.append(re.sub(r"[^\n]", " ", text[run.start():closing.end()]))
            end = closing.end()
    parts.append(text[end:])
    return "".join(parts)


def destination_end(text, start):
    if text.startswith("<", start):
        match = ANGLE_DESTINATION.match(text, start)
        return match.end() if match else None
    unmatched = 0
    end = start
    while end < len(text) and not text[end].isspace():
        char = text[end]
        if char in "()" and not is_escaped(text, end):
            if char == ")" and not unmatched:
                break
            unmatched += 1 if char == "(" else -1
        end += 1
    return None if unmatched else end


def reference_destination(line):
    prefix = REFERENCE_PREFIX.match(line)
    if not prefix:
        return None
    start = prefix.end()
    end = destination_end(line, start)
    if end is not None and end > start and REFERENCE_END.fullmatch(line, end):
        return start, end
    return None


def mask_link_destinations(line):
    reference = reference_destination(line)
    if reference:
        start, end = reference
        return line[:start] + " " * (end - start) + line[end:]

    opens = []
    masked = []
    previous_end = 0
    for token in BRACKET.finditer(line):
        if token.start() < previous_end:
            continue
        if token[0] == "[":
            opens.append(token.start())
        elif token[0] == "]" and opens:
            opens.pop()
            if not line.startswith("(", token.end()):
                continue
            start = token.end() + 1
            while start < len(line) and line[start] in " \t":
                start += 1
            end = destination_end(line, start)
            if end is not None and LINK_END.match(line, end):
                masked.append(line[previous_end:start])
                masked.append(" " * (end - start))
                previous_end = end
    masked.append(line[previous_end:])
    return "".join(masked)


def decode_entities(line):
    def decode(match):
        value = match[0]
        if value.startswith("&#"):
            return html.unescape(value)
        if value.startswith("&"):
            return html5.get(value[1:], value)
        return value

    return ENTITY.sub(decode, line)


def violations(line, whitelist):
    for column, char in enumerate(line):
        if char.isascii():
            continue
        if char == "\u2026":
            yield column, char, "Use ... instead of U+2026."
        elif char in "‘’“”‚„‛‟":
            yield column, char, "Use corner quotation marks."
        elif char == "／":
            yield column, char, "Use an ASCII slash in prose."
        elif char.isnumeric() and "CIRCLED" in unicodedata.name(char, ""):
            yield column, char, "Use Arabic numerals without circles."
        elif char not in whitelist and (unicodedata.category(char).startswith("S")
                                        or char in EMOJI_OUTSIDE_SYMBOL_CATEGORIES or char in "\ufe0f\u20e3"):
            yield column, char, "Emoji or special symbol is outside the whitelist."


def check_file(path, text, whitelist, exceptions):
    found = False
    for start, block in markdown_blocks(text):
        for number, line in prose_lines(start, block):
            line = decode_entities(mask_link_destinations(line))
            if exceptions:
                line = exceptions.sub(" ", line)
            for _, char, rule in sorted(violations(line, whitelist)):
                print(f"{path}:{number}: {char} (U+{ord(char):04X}): {rule}", file=sys.stderr)
                found = True
    return found


def main():
    staged = os.environ.get("GODOT_PUNCTUATION_STAGED") == "1"
    try:
        root = os.fsdecode(git("rev-parse", "--show-toplevel").removesuffix(b"\n"))
        os.chdir(root)
        whitelist = load_whitelist(read_file(SPEC, staged=staged))
        exceptions = load_exceptions(read_file(EXCEPTIONS, staged=staged))
        checked = 0
        violations_found = False
        for path in tracked_markdown():
            if not staged and (Path(path).is_symlink() or not Path(path).is_file()):
                continue
            if check_file(path, read_file(path, staged=staged), whitelist, exceptions):
                violations_found = True
            checked += 1
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Punctuation check failed: {error}", file=sys.stderr)
        return 1
    if violations_found:
        return 1
    print(f"Punctuation check passed ({checked} Markdown files).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
