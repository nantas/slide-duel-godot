# Blender 开场试镜与演示视频

需要比较物品动作、俯冲机位或读尺节奏时，用本试验流程。先确定一个能从画面回答的问题，再固定运动数据比较机位。试验结束时交付能播放的对照视频、关键帧、输入来源和待实机确认项。

## 从干净检出拍摄

安装 Just 1.58+、Python 3.9+、Blender 5.3.1 和带 `libx264`、`ffprobe` 的 FFmpeg。确保 EEVEE 能在本机无界面运行。若 `blender` 不指向指定版本，先设置 `BLENDER_BIN` 为可执行文件的绝对路径。直接使用随仓的 GLB，无需启动 Godot、重新导出模型或下载旧片。

在仓库根目录执行以下命令。每条命令只启动一个 Blender 进程。

```bash
out=$(mktemp -d)
just assets preview mug --out "$out/mug"
just assets preview --shots experimental/duel-opening/warmup.json --out "$out/warmup"
just assets preview --shots experimental/duel-opening/race.json --out "$out/race"
printf '%s\n' "$out"
```

- 打开各目录的 `storyboard.jpg`。单件按前、右、后、左、斜 45° 排列。将 `mug` 换成[模型清单](../game/assets/duel_assets.json)的其他 ID 即可复查外形。要修改模型，请走[模型导出流程](../workflows/blender-models.md)。
- 播放 `warmup/preview.mp4`，观察小猪垫步和企鹅侧闪。打开 `race/comparison.mp4`，左侧随球升降，右侧贴地。两路原片依次为 `preview.mp4`、`alternate.mp4`。新片无声。对照分镜上下两行按同一顺序排列，同列为同一帧。
- 在 `frames/<机位名>/` 逐帧查看从 `000000.png` 开始的序列。对照 `manifest.json` 的 `shots`、`inputs` 和 `timing`，核对镜头参数、模型与轨迹摘要、逐帧采样步号、末帧读数、冷启动和逐帧耗时。热身共 96 帧，比赛共 241 帧。两路竖屏均为 504×936、30 帧/秒，对照为 1016×936。
- 省略 `--out` 时命令会打印临时目录中清单的位置。指定目录须在仓库外且为空或尚不存在。工具、输入、渲染、帧序列或编码检查失败时命令返回非零状态，不发布本次成片。换新目录复跑，保留旧结果作对照。

## 修改镜头清单

复制[热身清单](duel-opening/warmup.json)或[比赛清单](duel-opening/race.json)后编辑 JSON。轨迹路径相对于清单，移动清单时一并复制 `ball.json` 或调整 `trajectory`。帧号从 0 开始。

| 字段 | 用法 |
| --- | --- |
| `scene`、`items` | `table` 用于桌面表演，`race` 按轨迹的 `ids` 顺序装配两件物品。每件的 `id` 对应模型清单 |
| `width`、`height`、`fps`、`frames` | 用偶数像素指定宽高，用正整数指定帧率和总帧数 |
| `board` | 按列列出要拼进分镜的帧号 |
| `views` | 填一或两个机位，`name` 唯一，以小写字母开头，可用小写字母、数字、下划线和连字符。保留一个机位即可单独出片 |
| `trajectory`、`clock` | 比赛共用一份双轨位姿和时钟。`release` 是开闸帧，之前保持第 0 步。`mode` 选 `opening` 时按文末公式从 60 Hz 采样到 30 帧/秒，选 `realtime` 时按源帧率与输出帧率换算至最近物理步。到达最后一步后保持停点 |

### 换动作与改机位

1. 在热身清单的 `items` 中换模型，调整 `at` 使底面贴桌。桌面中心是原点，单位为米，Z 向上，负 Y 朝初始机位。`rotate` 为 XYZ 欧拉角，单位为度，`scale` 为各轴缩放。比赛物品的位姿由轨迹驱动。修改 `lighting.world`、`lighting.samples` 或 `lighting.lights` 可以调环境色、采样数或整组灯光。
2. 位置、旋转、缩放、视野等参数可以填常量，也可以按帧变化。将某件物品的 `at` 设为 `{"base":[0,-0.6,0.1],"moves":[{"frames":[0,5,10],"by":[0,0,0.05]}]}`，它会在第 5 帧抬高 5 厘米，第 10 帧回到原位。两帧的 `frames` 表示过渡后保持。要指定一系列绝对值，用 `keys` 列出 `[帧号, 值]`，可在值后加每帧斜率。比赛中也可以用 `steps` 代替 `moves` 里的 `frames`，按物理步触发。
3. 在 `views` 的 `stages` 中按 `from` 帧号递增排列镜头，首段从 0 开始。每段用 `eye` 放置相机，用 `target` 指定注视点，用 `fov` 调整垂直视野角。要切镜，复制上一段，改起始帧和相机参数，设 `blend` 为 0。要连续过渡，将 `blend` 改为过渡帧数。
4. 固定机位可用 `"eye":{"at":[0,-1.4,0.4]}`，跟随第一个物品可用 `"target":{"anchor":"item:0"}`。比赛中 `eye` 选 `anchor` 加 `offset` 可随物体升降，选 `rail` 则按轨号 `lane`、落后距离 `behind` 和离地高度 `height` 沿弧面行进。转侧面时用 `orbit` 调方位角、仰角和距离，`items` 锚点对准物品平均位置。跟拍使用平滑锚点，物品本身始终采用原始位姿。

比赛清单的 `readout.from` 指定显示读数的首帧，`size` 与 `lift` 指定字号和相对物品锚点的抬高距离，单位为米。移除 `readout` 即可隐藏读数。将球的 `stripes` 设为 `true` 会在预演中加两道环带，便于观察旋转，不会写回 GLB。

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

`frames[步号][轨号]` 为 `[x, y, z, qx, qy, qz, qw, s]`。位置单位为米，`s` 是 [Godot 按计分锚点计算](../game/systems/physics/duel_body.gd)并[限制在 0 到 35 格](../game/systems/physics/duel_track.gd)的读数。预演直接使用 `s`，因为刚体原点可能偏离计分锚点。轨号 0 为玩家，1 为对手。将 Godot 位置转换为 Blender 的 `(x, -z, y)`，将旋转传为 Blender 四元数 `(qw, qx, -qz, qy)`。样例只含单刚体位姿，不能传给 `just check replay`，也不能替代[正式回放记录](../docs/duel-round.md)。

两版比赛都拉长了下落起始段，压缩了末段慢滚。以下 Python 函数还原本次剪辑的采样步号，不规定正式游戏时长。

```python
def sample_step(frame):
    x = max(0, frame - 25)
    if x < 31:
        return round(0.47 * x + 1.53 * x * x / 62)
    y = x - 31
    return min(459, round(38.285 + 2 * y + 0.034 * max(y - 20, 0) ** 2))
```
