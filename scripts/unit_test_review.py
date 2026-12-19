#!/usr/bin/env python3
"""Show the versioned Git evidence for a Godot unit-test review."""

import argparse
import subprocess
import sys


TEST_PATH = "game/tests/unit/"


def git_output(*args):
    return subprocess.check_output(["git", *args], text=True, timeout=30).strip()


def resolve_commit(revision):
    return git_output("rev-parse", "--verify", "--end-of-options", f"{revision}^{{commit}}")


def main():
    parser = argparse.ArgumentParser(prog="just check unit-review")
    parser.add_argument("--base", help="Compare directly against this commit.")
    candidate = parser.add_mutually_exclusive_group()
    candidate.add_argument("--head", help="Candidate commit, defaults to HEAD.")
    candidate.add_argument("--staged", action="store_true", help="Compare the staged tree.")
    args = parser.parse_args()

    try:
        head = resolve_commit(args.head or "HEAD")
        base = resolve_commit(args.base) if args.base else git_output("merge-base", "refs/heads/main", head)
        version = git_output("write-tree") if args.staged else head
        print(f"Base: {base}\nCandidate {'tree' if args.staged else 'commit'}: {version}", flush=True)
        for output in ("--name-status", "--patch"):
            subprocess.run(
                ["git", "--no-pager", "diff", "--no-ext-diff", "--no-textconv", "--find-renames",
                 output, base, version, "--", TEST_PATH], check=True, timeout=30,
            )
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"Unit-test comparison failed: {error}.\nSee `just help check unit-review`.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
