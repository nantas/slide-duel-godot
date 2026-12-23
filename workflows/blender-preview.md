# Blender 模型预演与机位对照

用 `just assets preview` 审校单件外形、拍摄桌面动作或比较同一条比赛轨迹上的机位。需要修改模型时转[建模与导出](blender-models.md)，需要验证游戏内表现时转[录制验收证据](recording.md)。

## 从干净检出拍摄

1. **准备工具**。安装 Just 1.58+、Python 3.9+、Blender 5.3.1 和带 `libx264`、`ffprobe` 的 FFmpeg。确保 EEVEE 能在本机无界面运行。若 `blender` 不指向指定版本，先设置 `BLENDER_BIN` 为可执行文件的绝对路径。直接使用随仓的 GLB，无需启动 Godot、重新导出模型或下载旧片。
2. **选择输入**。单件使用[模型清单](../game/assets/duel_assets.json)中的 ID。组合场景选[热身清单](../experimental/duel-opening/warmup.json)或[比赛清单](../experimental/duel-opening/race.json)。修改动作或镜头时先按[调整清单](#调整清单)准备副本。
3. **运行预演**。在仓库根目录执行下列命令。每条命令只启动一个 Blender 进程。只拍一组时保留目录设置和对应命令。省略 `--out` 时从命令输出找到临时目录中的清单。

   ```bash
   out=$(mktemp -d)
   just assets preview mug --out "$out/mug"
   just assets preview --shots experimental/duel-opening/warmup.json --out "$out/warmup"
   just assets preview --shots experimental/duel-opening/race.json --out "$out/race"
   printf '%s\n' "$out"
   ```

4. **检查分镜**。打开各目录的 `storyboard.jpg`。查看杯柄在前、右、后、左和右前斜 45° 视图中的位置。检查热身时小猪垫步和企鹅侧闪能否区分。比赛分镜上排随球升降，下排贴地追球，同列对应同一帧。
5. **核对轨迹和视频**。按[预演产物标准](../specs/assets.md#预演产物)检查 `manifest.json` 和连续帧。播放 `warmup/preview.mp4` 和 `race/comparison.mp4`。本例热身 96 帧，比赛每路 241 帧。原片为 504×936，对照为 1016×936，均为 30 帧/秒。第 63 帧对应物理步 52，第 157 帧到达第 459 步，最后应读出橡胶球 23.8、肥皂 19.5。用以下命令检查四段视频的画幅、帧率、解码帧数和解码错误。

   ```bash
   (
     set -e
     for film in "$out/warmup/preview.mp4" "$out/race/preview.mp4" "$out/race/alternate.mp4" "$out/race/comparison.mp4"; do
       ffprobe -v error -select_streams v:0 -count_frames \
         -show_entries stream=width,height,r_frame_rate,nb_read_frames "$film"
       ffmpeg -v error -xerror -i "$film" -f null -
     done
   )
   ```

6. **处理失败或交付**。失败时根据命令报错检查工具版本、模型、轨迹、缺帧或编码器，修正后用新目录重拍。修改预演工具或示例时，运行 `just check scripts`、`just check blender`，暂存后运行 `just check affected`。交人工审阅五视图或对比视频时，先确保预览服务已启动（`just preview` 或 `just preview serve --daemon`），再用 `just preview stage` 将输出目录整理到局域网 `/review/<bundle_id>/` 并生成访问链接，随后按[UI Hub 呈现与外链规范](../specs/reporting.md#ui-hub-呈现与外链规范)发布卡片（内嵌分镜缩略图并附视频图廊链接），不向人类正文甩裸本机路径。按[运行记录](../specs/pr.md#运行记录)整理命令、版本和观察点，取得[发布授权](../specs/authorization.md#须经授权的操作)后按 [PR 附件流程](pr-edit.md)上传并读回核对。

## 调整清单

复制 JSON 清单后按[镜头清单规范](../specs/assets.md#镜头清单)修改。比赛清单移动后，一并复制 [ball.json](../experimental/duel-opening/ball.json) 或更新 `trajectory`。将拍摄命令中的 `--shots` 改为副本路径。

1. **换模型和灯光**。在热身清单的 `items` 中换模型，调整 `at` 使底面贴桌。桌面中心是原点，单位为米，Z 向上，负 Y 朝初始机位。`rotate` 为 XYZ 欧拉角，单位为度，`scale` 为各轴缩放。比赛物品的位姿由轨迹驱动。修改 `lighting.world`、`lighting.samples` 或 `lighting.lights` 可以调环境色、采样数或整组灯光。
2. **安排动作**。位置、旋转、缩放、视野等参数可以填常量，也可以按帧变化。将某件物品的 `at` 设为 `{"base":[0,-0.6,0.1],"moves":[{"frames":[0,5,10],"by":[0,0,0.05]}]}`，它会在第 5 帧抬高 5 厘米，第 10 帧回到原位。两帧的 `frames` 表示过渡后保持。要指定一系列绝对值，用 `keys` 列出 `[帧号, 值]`，可在值后加每帧斜率。比赛中也可以用 `steps` 代替 `moves` 里的 `frames`，按物理步触发。
3. **设置切镜**。在 `views` 的 `stages` 中按 `from` 帧号递增排列镜头，首段从 0 开始。每段用 `eye` 放置相机，用 `target` 指定注视点，用 `fov` 调整垂直视野角。要切镜，复制上一段，改起始帧和相机参数，设 `blend` 为 0。要连续过渡，将 `blend` 改为过渡帧数。
4. **选择跟拍方式**。固定机位可用 `"eye":{"at":[0,-1.4,0.4]}`，跟随第一个物品可用 `"target":{"anchor":"item:0"}`。比赛中 `eye` 选 `anchor` 加 `offset` 可随物体升降，选 `rail` 则按轨号 `lane`、落后距离 `behind` 和离地高度 `height` 沿弧面行进。转侧面时用 `orbit` 调方位角、仰角和距离，`items` 锚点对准物品平均位置。比赛跟拍使用平滑锚点，物品本身始终采用原始位姿。
5. **复查结果**。回到[拍摄步骤](#从干净检出拍摄)，用新目录出片。比较机位时保持物品和时钟不变。换轨迹后以新数据的末步和读数为准。
