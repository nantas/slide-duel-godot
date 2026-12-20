"""受控子进程调用。"""

from __future__ import annotations

import math
import subprocess
from typing import Mapping, Sequence


def run_cmd(
    argv: Sequence[str],
    *,
    cwd=None,
    timeout_sec: float,
    check: bool = True,
    capture_output: bool = False,
    text: bool = True,
    env: Mapping[str, str] | None = None,
):
    """运行外部命令，要求调用方明确提供有限正数超时。"""
    if isinstance(timeout_sec, bool) or not isinstance(timeout_sec, (int, float)):
        raise ValueError("timeout_sec 必须是有限正数")
    if not math.isfinite(float(timeout_sec)) or timeout_sec <= 0:
        raise ValueError("timeout_sec 必须是有限正数")
    return subprocess.run(
        list(argv),
        cwd=cwd,
        timeout=float(timeout_sec),
        check=check,
        capture_output=capture_output,
        text=text,
        env=env,
    )
