"""订书机：底座与防滑垫、铁砧、铰链座和销轴，以及前倾 5° 的订书槽、钳口和上下压臂。

前端钳口朝 -Y，铰链在 +Y。各部件只保留不与其他部件重叠的体积。
"""

from __future__ import annotations

from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, cylinder, export, material, solid_part


TILT = -5.0


def block(size, bevel, position, tilt=0.0):
    return box(*size).bevel('all', bevel).rot(tilt, 0, 0).move(*position)


def build(parts):
    pad = box(0.080, 0.264, 0.007).bevel('all', 0.002).align('z', 'min', -0.056)
    base = box(0.090, 0.280, 0.021).bevel('all', 0.004).align('z', 'min', -0.050)
    anvil = block((0.052, 0.078, 0.007), 0.002, (0, -0.084, -0.0265))
    hinge_block = block((0.064, 0.062, 0.044), 0.004, (0, 0.088, -0.010))
    hinge_pin = cylinder(0.007, 0.068, 8).rot(0, 90, 0).move(0, 0.094, -0.014)
    channel = block((0.054, 0.192, 0.016), 0.0025, (0, -0.015, 0.003), TILT)
    jaw_core = block((0.042, 0.032, 0.018), 0.002, (0, -0.100, 0.008), TILT)
    jaw_left = block((0.018, 0.036, 0.020), 0.002, (-0.015, -0.104, 0.008), TILT)
    jaw_right = block((0.018, 0.036, 0.020), 0.002, (0.015, -0.104, 0.008), TILT)
    arm_lower = block((0.074, 0.232, 0.025), 0.0045, (0, -0.008, 0.021), TILT)
    arm_upper = block((0.064, 0.204, 0.019), 0.005, (0, -0.018, 0.035), TILT).align('z', 'max', 0.054)
    jaw = material('jaw', (0.796, 0.835, 0.882), 0.88)
    solid_part('pad', pad.cut(base), material('rubber_pad', (0.102, 0.133, 0.192), 0.95))
    solid_part('base', base, material('base', (0.180, 0.231, 0.318), 0.92))
    solid_part('anvil', anvil.cut(base), material('anvil', (0.796, 0.835, 0.882), 0.88))
    solid_part('hinge_block', hinge_block.cut(base).cut(hinge_pin).cut(arm_lower),
               material('hinge_block', (0.141, 0.188, 0.267), 0.92))
    solid_part('hinge_pin', hinge_pin, material('hinge_pin', (0.580, 0.639, 0.722), 0.88))
    solid_part('channel', channel.cut(hinge_block).cut(jaw_left).cut(jaw_right).cut(arm_lower),
               material('channel', (0.620, 0.682, 0.757), 0.88))
    solid_part('jaw_core', jaw_core.cut(channel).cut(jaw_left).cut(jaw_right).cut(arm_lower),
               material('jaw_core', (0.380, 0.443, 0.525), 0.90))
    solid_part('jaw_left', jaw_left.cut(arm_lower), jaw)
    solid_part('jaw_right', jaw_right.cut(arm_lower), jaw)
    solid_part('arm_lower', arm_lower, material('arm_lower', (0.200, 0.259, 0.349), 0.92))
    solid_part('arm_upper', arm_upper.cut(arm_lower), material('arm_upper', (0.255, 0.325, 0.427), 0.91))


if __name__ == '__main__':
    export(build)
