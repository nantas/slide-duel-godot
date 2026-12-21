# Blender 开场试镜与演示视频

需要比较物品动作、俯冲机位或读尺节奏时，用本试验流程。先确定一个能从画面回答的问题，再固定运动数据比较机位。试验结束时交付能播放的对照视频、关键帧、输入来源和待实机确认项。

## 从干净检出拍摄

按 [Blender 预演工作流](../workflows/blender-preview.md)运行单件、[热身](duel-opening/warmup.json)和[比赛](duel-opening/race.json)示例。新生成的视频无声，两版共用简化场景。下面的原试拍保留当时的布景和音效，可独立复核。

## 修改镜头清单

字段见[镜头清单规范](../specs/assets.md#镜头清单)。换物品、改动作和安排切镜见[调整清单](../workflows/blender-preview.md#调整清单)。

## 复核已有试镜

1. **下载样片**：在[PR #40 的运行记录](https://github.com/nantas/slide-duel-godot/pull/40)中播放三段视频。需要同屏对照时，将附件下载到仓库外的空目录，按下表命名，设置 `src` 指向该目录。三段视频均为 504×936、30 帧/秒。

   | 附件 | 本地文件名 | 观察点 |
   | --- | --- | --- |
   | 选手热身 | `warm-up.mp4` | 96 帧，无声。观察小猪垫步、虚晃与企鹅侧闪、回正能否体现不同性格 |
   | 随球升降 | `follow.mp4` | 241 帧。相机随球体升降，记录原始跟拍效果 |
   | 贴地追球 | `rush.mp4` | 241 帧。球弹起时机位继续沿弧面走，进入平段并持续减速后才拉远 |

   在仓库根目录运行以下命令。三项均为 `OK` 后再合成。若附件不可用，联系 PR 作者补传，不要把视频放回仓库。

   ```bash
   (cd "${src:?请先设置附件下载目录}" && shasum -a 256 -c - <<'SUMS'
   55fcca63152f58a57ede8271b8200004258a1a36ddf5c308e9be2fddc34946cf  warm-up.mp4
   5eb0f2b48261259f90a2006f34db64a674cf0aedf8e7f29b9996a580ae745309  follow.mp4
   26bf3cead50333236943bf84b97500c37ab0c654a30fbe318abb5b7fde01e2d1  rush.mp4
   SUMS
   )
   ```

2. **核对输入**：两版比赛共用[双轨位姿](duel-opening/ball.json)。以下命令检查输入并打印停稳读数。预期为 `rubber_ball 23.8` 和 `soap 19.5`。

   ```bash
   python3 - <<'PY'
   import json
   from pathlib import Path
   data = json.loads(Path('experimental/duel-opening/ball.json').read_text())
   frames = data['frames']
   assert data['ids'] == ['rubber_ball', 'soap'] and data['fps'] == 60
   assert len(frames) == 460 and all(len(pair) == 2 for pair in frames)
   for name, lane in zip(data['ids'], frames[-1]):
       print(name, round(lane[7], 1))
   PY
   ```

3. **生成同屏对照**：需要 FFmpeg 和 `libx264`。左边是随球升降，右边是贴地追球，共用右侧音轨。比较机位时先静音，再打开声音核对开闸、落地和读数。输出目录由 `mktemp` 创建。

   ```bash
   out=$(mktemp -d)
   ffmpeg -v error -i "$src/follow.mp4" -i "$src/rush.mp4" \
     -filter_complex '[0:v]pad=512:936:0:0:white[left];[left][1:v]hstack=inputs=2[v]' \
     -map '[v]' -map 1:a -c:v libx264 -crf 16 -c:a copy -movflags +faststart "$out/compare.mp4"
   ffprobe -v error -select_streams v:0 -show_entries stream=width,height,r_frame_rate,nb_frames "$out/compare.mp4"
   printf '%s\n' "$out/compare.mp4"
   ```

4. **验片**：对照应为 1016×936、241 帧。视频帧和物理步均从 0 开始。第 25 帧开闸，第 63 帧对应物理步 52，处于高速段。第 97 帧才开始拉远。第 157 帧到达双方停稳的第 459 步，第 159 帧开始转侧面，第 184 帧进入共尺读数。末尾停留在同一物理步。
5. **记录取舍**：对照[关键帧](duel-opening/board.jpg)和动态画面。选用贴地机位表现球与地面的高差。贴地版也增加了近景立柱、边缘模糊和临时音效，不能把全部差异归因于机位高度。这些装饰不是正式美术要求。

## 制作新的试镜

1. **确定观察点**。选定要比较的动作、机位高度或读尺节奏。确认简化桌面和赛道与 [Godot 舞台](../game/levels/duel/duel_arena.gd)、[桌面槽位](../game/systems/input/duel_tabletop_controller.gd)和[赛道弧面](../game/systems/physics/duel_track.gd)的差异。
2. **复拍并对照**。按[预演工作流](../workflows/blender-preview.md)调整清单并出片。记录主体是否被遮挡、弹跳高差能否辨认、停稳后能否看清双方读数。
3. **交回游戏验证**。确定机位后，按[首局开场设计](../docs/duel-opening.md#游戏内验证)在 Godot 核对弹跳跟拍、HUD、声音、触控与减弱动态。按[录制验收证据](../workflows/recording.md)留存实机画面。

## 样片来源与时间换算

2026-12-21 的试拍使用[工程版本 8eb8d72](https://github.com/nantas/slide-duel-godot/commit/8eb8d72e4926508b599c169ba8c6ee795f377b56)。[DuelRace](../game/systems/physics/duel_race.gd) 调用 `prepare_pair` 和 `release` 后，从 `sampled` 读取两轨刚体的全局位置、旋转和 `s`。玩家橡胶球使用 `s_ratio=1.0`、横向与抬高比例为 0、单位旋转和零初始角速度。对手使用 `soap_gp_2`。两轨均未撞板。

[双轨位姿](duel-opening/ball.json)包含 460 个 60 Hz 采样点，轨号 0 为玩家橡胶球，轨号 1 为对手肥皂。字段与坐标转换见[轨迹与采样](../specs/assets.md#轨迹与采样)。

两版比赛都拉长了下落起始段，压缩了末段慢滚。以下 Python 函数还原本次剪辑的采样步号，不规定正式游戏时长。

```python
def sample_step(frame):
    x = max(0, frame - 25)
    if x < 31:
        return round(0.47 * x + 1.53 * x * x / 62)
    y = x - 31
    return min(459, round(38.285 + 2 * y + 0.034 * max(y - 20, 0) ** 2))
```
