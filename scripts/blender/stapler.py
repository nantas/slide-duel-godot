"""订书机：长平底座、银色钳口和向后收窄的深蓝压臂。前端朝 -Y。"""

from __future__ import annotations

from math import radians
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
from _export_lib import box, cylinder, export, extrude2d, material, solid_part


TILT = -6.5
ARM_TOP = 0.054


def rounded_plate(width, length, height, radius, rim):
    plate = box(width, length, height).bevel('vertical', radius, 3)
    return plate.bevel('top_rim', rim).bevel('bottom_rim', rim)


def shell(front, rear, length, height, radius):
    # 上下壳分别从前端宽面收至铰链，长边之间只留一道接缝。
    outline = [(-front, -length), (front, -length), (rear, length), (-rear, length)]
    return extrude2d(outline, 0, height).bevel('vertical', radius, 3)


def build(parts):
    pad = rounded_plate(0.080, 0.264, 0.006, 0.014, 0.0015).move(0, 0, -0.053)
    base = rounded_plate(0.090, 0.280, 0.021, 0.018, 0.004).move(0, 0, -0.0395)
    anvil = rounded_plate(0.054, 0.072, 0.006, 0.010, 0.0015).move(0, -0.092, -0.026)
    hinge_block = rounded_plate(0.064, 0.066, 0.042, 0.012, 0.004).move(0, 0.092, -0.008)
    # 与开场动画记录的销轴重合，六个活动部件共用这个转心。
    hinge_pin = cylinder(0.009, 0.072, 12, axis='x').move(0, 0.094, -0.014)

    # 以压臂底面为装配基准，钳口、订书槽和两层外壳共用倾角。
    lower = shell(0.037, 0.032, 0.122, 0.019, 0.018).bevel('bottom_rim', 0.004).bevel('top_rim', 0.003)
    upper = shell(0.033, 0.028, 0.114, 0.013, 0.022).bevel('top_rim', 0.009, 2).move(0, 0, 0.019)
    lift = ARM_TOP - upper.rot(TILT, 0, 0).bounds()[1][2]

    def tilted(shape):
        return shape.rot(TILT, 0, 0).move(0, -0.010, lift)

    arm_lower, arm_upper = tilted(lower), tilted(upper)
    channel = tilted(box(0.054, 0.170, 0.016).bevel('all', 0.002).move(0, 0.001, -0.008))
    jaw_core = tilted(box(0.024, 0.032, 0.020).bevel('all', 0.002).move(0, -0.100, -0.010))
    jaw_side = box(0.016, 0.036, 0.022).bevel('all', 0.0025)
    jaw_left, jaw_right = (tilted(jaw_side.move(x, -0.102, -0.011)) for x in (-0.020, 0.020))

    def smooth(name, shape, mat):
        mesh = solid_part(name, shape, mat).data
        mesh.shade_smooth()
        mesh.set_sharp_from_angle(angle=radians(35))

    silver = (0.83, 0.89, 0.96)
    jaw = material('jaw', silver, 0.28, 0.45)
    smooth('pad', pad, material('rubber_pad', (0.08, 0.11, 0.18), 0.78))
    smooth('base', base, material('base', (0.12, 0.24, 0.47), 0.38))
    smooth('anvil', anvil, material('anvil', silver, 0.29, 0.45))
    smooth('hinge_block', hinge_block.cut(hinge_pin).cut(arm_lower),
           material('hinge_block', (0.10, 0.17, 0.31), 0.44))
    smooth('hinge_pin', hinge_pin, material('hinge_pin', silver, 0.27, 0.52))
    solid_part('channel', channel.cut(hinge_block), material('channel', (0.64, 0.74, 0.84), 0.34, 0.40))
    solid_part('jaw_core', jaw_core, material('jaw_core', (0.25, 0.32, 0.41), 0.46, 0.26))
    solid_part('jaw_left', jaw_left, jaw)
    solid_part('jaw_right', jaw_right, jaw)
    smooth('arm_lower', arm_lower, material('arm_lower', (0.10, 0.20, 0.40), 0.42))
    smooth('arm_upper', arm_upper, material('arm_upper', (0.18, 0.36, 0.67), 0.34))


if __name__ == '__main__':
    export(build)
