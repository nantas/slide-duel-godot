# Blender 开场试镜与演示视频

需要比较物品动作、俯冲机位或读尺节奏时，用本试验流程。先确定一个能从画面回答的问题，再固定运动数据比较机位。试验结束时交付能播放的对照视频、关键帧、输入来源和待实机确认项。

[预演工具工单 #38](https://github.com/nantas/slide-duel-godot/issues/38) 负责把试验整理成可重复调用的 Blender 工具。当前可直接复核下列样片、读取位姿、生成对照视频。原始试拍使用临时脚本，仓库尚无统一预演命令。[模型导出流程](../workflows/blender-models.md)只生成 GLB。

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

1. **准备场景**：记录模型和赛道版本，使用 Blender 5.3.1 的 EEVEE。复用[模型清单](../game/assets/duel_assets.json)和正式 GLB。桌面、闸门和赛道由 [Godot 舞台](../game/levels/duel/duel_arena.gd)生成，单件模型不含场地。按[桌面槽位](../game/systems/input/duel_tabletop_controller.gd)和[赛道弧面](../game/systems/physics/duel_track.gd)搭简化场景。
2. **选择运动来源**：热身用视觉关键帧。比赛用真实投放的两轨位姿和计分锚点，不在 Blender 重算碰撞或修改落点。复核起点、左右轨、朝向、物品尺寸和最终刻度后再拍。
3. **安排镜头**：固定画幅、帧率和逐帧采样时钟。记录每个机位的位置、注视方向、垂直视野、切镜和开闸时刻。先出分镜检查主体和遮挡，再在同一个 Blender 进程内切换机位渲染连续帧。记录启动、首帧和后续帧耗时。
4. **导出并对照**：在仓库外的独立目录保留连续编号的帧、成片和参数。先检查缺帧、画幅和音画同步，再按上面的步骤并排比较同一段运动。预演样片和对照视频只作为 PR 附件交付，不随 Git 提交。按 [PR 附件流程](../workflows/pr-edit.md)上传并核对原片。不要覆盖正式 GLB。
5. **交回游戏验证**：当主角、速度变化和停点可辨时结束试镜。按[首局开场设计](../docs/duel-opening.md#游戏内验证)在 Godot 核对弹跳跟拍、HUD、声音、触控与减弱动态。正式验收另按[录制验收证据](../workflows/recording.md)留存实机画面。

## 样片来源与时间换算

2026-12-21 的试拍使用[工程版本 8eb8d72](https://github.com/nantas/slide-duel-godot/commit/8eb8d72e4926508b599c169ba8c6ee795f377b56)。[DuelRace](../game/systems/physics/duel_race.gd) 调用 `prepare_pair` 和 `release` 后，从 `sampled` 读取两轨刚体的全局位置、旋转和 `s`。玩家橡胶球使用 `s_ratio=1.0`、横向与抬高比例为 0、单位旋转和零初始角速度。对手使用 `soap_gp_2`。两轨均未撞板。

`frames[步号][轨号]` 为 `[x, y, z, qx, qy, qz, qw, s]`。位置单位为米，`s` 是前进格数。轨号 0 为玩家，1 为对手。将 Godot 位置转换为 Blender 的 `(x, -z, y)`，将旋转传为 Blender 四元数 `(qw, qx, -qz, qy)`。样例只含单刚体位姿，不能传给 `just check replay`，也不能替代[正式回放记录](../docs/duel-round.md)。

两版比赛都拉长了下落起始段，压缩了末段慢滚。以下 Python 函数还原本次剪辑的采样步号，不规定正式游戏时长。

```python
def sample_step(frame):
    x = max(0, frame - 25)
    if x < 31:
        return round(0.47 * x + 1.53 * x * x / 62)
    y = x - 31
    return min(459, round(38.285 + 2 * y + 0.034 * max(y - 20, 0) ** 2))
```
