"""马桶搋子：十二边橡胶吸盘带密封唇和阶梯颈，木柄插入颈部的部分已切除。"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import export, material, revolve, solid_part


CUP = [
    (0, -0.126), (0.027, -0.126), (0.047, -0.137), (0.066, -0.154),
    (0.079, -0.178), (0.084, -0.203), (0.087, -0.210), (0.091, -0.210),
    (0.095, -0.206), (0.095, -0.197), (0.091, -0.191), (0.087, -0.190),
    (0.087, -0.176), (0.081, -0.157), (0.068, -0.141), (0.051, -0.130),
    (0.029, -0.123), (0.026, -0.118), (0.026, -0.104), (0.028, -0.101),
    (0.026, -0.095), (0, -0.095),
]
HANDLE = [(0, -0.109), (0.0165, -0.109), (0.017, -0.089), (0.017, 0.203), (0.0155, 0.208), (0.012, 0.210), (0, 0.210)]


def build(parts):
    cup = revolve(CUP, 12)
    solid_part('rubber_cup', cup, material('rubber_cup', (0.62, 0.27, 0.16), 0.88))
    solid_part('handle', revolve(HANDLE, 12).cut(cup), material('handle', (0.89, 0.78, 0.60), 0.91))


if __name__ == '__main__':
    export(build)
