"""从 just 配方的摘要和元数据生成项目帮助。"""

import json
import os
import subprocess
import sys


def print_rows(rows):
    width = max((length for length, _, _ in rows), default=0)
    for length, label, description in rows:
        padding = " " * (width - length + 2)
        print(f"  {label}{padding}{description}".rstrip())


def read_metadata(recipe):
    value_counts = {"usage": (1,), "argument": (2,), "option": (2,), "example": (1, 2)}
    sections = {category: [] for category in value_counts}
    name = recipe["namepath"].replace("::", " ")
    for attribute in recipe["attributes"]:
        if not isinstance(attribute, dict) or "metadata" not in attribute:
            continue
        category, *values = attribute["metadata"]
        if category not in value_counts:
            raise ValueError(f"Unknown help metadata category '{category}' for `just {name}`.")
        counts = value_counts[category]
        if len(values) not in counts:
            expected = " or ".join(map(str, counts))
            raise ValueError(
                f"Invalid '{category}' help metadata for `just {name}`. "
                f"Expected {expected} value(s), got {len(values)}."
            )
        sections[category].append(values)
    if len(sections["usage"]) > 1:
        raise ValueError(f"Multiple help usage entries for `just {name}`.")
    return sections


def command_signature(name, sections):
    parts = [name]
    if sections["option"]:
        parts.append("[OPTIONS]")
    if sections["usage"]:
        parts.append(sections["usage"][0][0])
    return " ".join(parts)


def print_recipe(invocation, recipe, sections, blue, foreground):
    print(recipe["doc"] or "")
    print(f"\nUsage: {command_signature(invocation, sections)}")
    options = [*sections["option"], ("-h, --help", "显示用法。")]
    for heading, rows in (("Arguments", sections["argument"]), ("Options", options)):
        if rows:
            print(f"\n{heading}:")
            print_rows([(len(label), f"{blue}{label}{foreground}", description) for label, description in rows])
    if sections["example"]:
        print("\nExamples:")
        print_rows([
            (len(command), command, description[0] if description else "")
            for command, *description in sections["example"]
        ])


def print_overview_section(heading, entries, yellow, blue, foreground):
    print(f"\n{heading}:")
    rows = []
    for signature, summary in entries:
        name, space, argument = signature.partition(" ")
        label = f"{yellow}{name}{foreground}"
        if argument:
            label += f"{space}{blue}{argument}{foreground}"
        rows.append((len(signature), label, summary))
    print_rows(rows)


def main():
    path = sys.argv[1:]
    if path in (["-h"], ["--help"]):
        path = ["help"]
    result = subprocess.run(["just", "--dump", "--dump-format", "json"], stdout=subprocess.PIPE, text=True, timeout=30)
    if result.returncode:
        return result.returncode

    module = json.loads(result.stdout)
    groups = []
    while len(groups) < len(path) and path[len(groups)] in module["modules"]:
        groups.append(path[len(groups)])
        module = module["modules"][groups[-1]]
    remaining = path[len(groups):]
    help_path = " ".join(["just help", *groups])
    invocation = " ".join(["just", *path])
    use_color = sys.stdout.isatty() and not os.environ.get("NO_COLOR") and os.environ.get("TERM") != "dumb"
    yellow, blue, foreground = ("\033[33m", "\033[34m", "\033[39m") if use_color else ("", "", "")

    if remaining:
        recipe = module["recipes"].get(remaining[0])
        if len(remaining) != 1 or not recipe or recipe["private"]:
            print(f"Unknown command: `{invocation}`.\nSee `{help_path}`.", file=sys.stderr)
            return 1

    try:
        if remaining:
            sections = read_metadata(recipe)
        else:
            commands = [
                (command_signature(name, read_metadata(recipe)), recipe["doc"] or "")
                for name, recipe in sorted(module["recipes"].items())
                if not recipe["private"]
            ]
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1

    if remaining:
        print_recipe(invocation, recipe, sections, blue, foreground)
        return 0

    if module["doc"]:
        print(f"{module['doc']}\n")
    print(f"Usage: {invocation} [CMD]")
    print_overview_section("Commands", commands, yellow, blue, foreground)
    if not path and module["modules"]:
        entries = [(f"{name} <CMD>", child["doc"] or "") for name, child in sorted(module["modules"].items())]
        print_overview_section("Groups", entries, yellow, blue, foreground)
    print(f"\n查看单个命令的用法：{help_path} <CMD>")
    return 0


if __name__ == "__main__":
    sys.exit(main())
