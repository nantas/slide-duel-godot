# 三件玩具的造型与渲染试验

《重力对决》用小猪存钱罐、企鹅不倒翁和橡胶球检验三件事。选物时能否一眼认出物品，跟拍时能否看出旋转和离地高度，双轨拉远后能否看清领先关系。当前候选采用宽切面、按部件取色的渐变贴图和局部柔化的法线。美术方向仍待试玩确认。

[Issue #43 的六段视频和配图](https://github.com/nantas/slide-duel-godot/issues/43#issuecomment-7921295867) · [Kenney Food Kit 技法拆解](kenney-food-kit.md) · [模型与材质约定](duel-assets.md#低模玩具的建模与渲染)

## 从另一台电脑继续

按 [README](../README.md) 准备 Godot 4.8、对应 Web 导出模板和 Just。在仓库根目录执行以下命令。工程已经包含 GLB 和自绘色板，试玩无需安装 Blender 或下载 Food Kit。

```sh
git fetch origin feat/43-facets
git switch feat/43-facets
just init
just import
just preview
```

使用命令输出的本机或局域网地址。手机与开发机连接同一网络，在地址末尾加上下列查询串。结束后运行 `just preview stop`。

| 入口 | 建议操作与观察点 |
| --- | --- |
| `?case=toy_studio&mode=group` | 在相同姿态下按 `M` 或点底部材质键。先比较「纯色柔光」和「渐变色带」，再看「原材质」的四档明暗。用 `B` 切换背景，检查深色鳍和身体是否分开。 |
| `?case=toy_studio&item=piggy_bank` | 拖动或按 `T` 旋转，核对侧腹和鼻盘的转折。按 `R` 复位。按 `A`、`S`、`D` 切换三件玩具。 |
| `?case=toy_studio&mode=table` | 按 `P` 单独切换采样分辨率，检查俯视时能否认出耳廓、投币口、喙与球带。 |
| `?case=toy_studio&mode=slide&item=rubber_ball` | 看球带、阴影与落地。换企鹅观察侧向跟拍，摄影棚隐藏近侧出发闸框。按 `R` 以同一初态重试。 |
| `?case=duel_main&seed=17` | 从菜单进入正式开场，再拖选、转动和投放。种子固定本局抽签，热身阵容独立。用 `&opening=debug` 调出[逐帧调镜](duel-opening.md)。 |

摄影棚的材质键始终使用当前几何。「原材质」只切换明暗算法。比较两版模型时，在独立的干净检出中分别打开下面的实现提交，使用相同的画幅、入口和姿态。当前分支包含两个版本的历史。

## 两轮改了什么

| 对照版本 | 观察 | 选择 |
| --- | --- | --- |
| [像素化基线](https://github.com/nantas/slide-duel-godot/commit/162aee3b33ddd31075f806145abfa2cd232b4da2) | 在 360×640 画幅下，180×320 的 3D 画面放大后，五官和远端数字容易糊在一起。 | 正式对局默认按逻辑分辨率绘制，保留整数降采样、独立 HUD、拾取换算和同格分屏。 |
| [首轮圆润版](https://github.com/nantas/slide-duel-godot/commit/ba41dae1cd07438bde8cea859e0eb36ecd4d64cc) | 柔边投影和偏心环带有助于观察弹跳与旋转。三件都偏圆，均匀的横圈使侧面像尚未完成的曲面，表面色差主要来自灯光。 | 保留运动线索，分别重画截面、配色和明暗过渡。 |
| [宽切面试样](https://github.com/nantas/slide-duel-godot/commit/77c61365181f22c7265cdfb79550383f3f922b74) | 在相同机位下，宽面划分了正脸和侧腹，渐变让同一面内部也有色差。全硬面的球在近景偏像宝石。 | 身体和球体部分柔化，鼻盘、喙、鳍、扣圈保留折角。当前只给三件样品使用新材质。 |

![每行从左到右为首轮、改轮廓、加色带、局部柔化。相邻列只改变一项。](https://github.com/user-attachments/assets/898b4e17-972a-429f-8100-f8cce6a548de)

| 玩具 | 首轮三角形 | 本轮三角形 | 建模重点 |
| --- | ---: | ---: | --- |
| [小猪](../scripts/blender/piggy_bank.py) | 5,162 | 1,716 | 较平的正脸、宽颊和短削角，鼻盘保留一圈折面。 |
| [企鹅](../scripts/blender/penguin_tumbler.py) | 4,282 | 1,058 | 上窄下稳，保留翼片间隙，用金色扣圈分开躯干与配重。 |
| [橡胶球](../scripts/blender/rubber_ball.py) | 528 | 128 | 细分正八面体，避免经纬线在极点聚集。保留六个轴向极点和原直径。 |

三件合计从 9,972 降至 2,902 个三角形。三份 GLB 从 703,860 降至 219,356 字节，部件数仍为 18、11、1。整件尺寸、中心、锚点、碰撞体、质量、重心、赛道和正式机位保持原值。三角形与文件体积的降幅不能直接换算为帧率提升。

## 怎样读视频

[同步转台](https://github.com/user-attachments/assets/def327f1-c6e2-4dde-86a0-2e4c19ca8846)上排为首轮，下排为宽切面版。每件通过 Web 摄影棚横向拖动，每 6 个逻辑像素采一张，共 60 个角度，按 15 帧/秒合成。看小猪背部、企鹅侧鳍和球体边缘转折。

[开场对照](https://github.com/user-attachments/assets/422e386c-ecac-498c-8a2f-e89bf682280b)左侧为首轮，右侧为宽切面版。两版沿用同一段开场示范轨迹，特写和停点为静帧。跟拍从调镜键 `4` 对应的镜头向右步进 40 帧开始，连续采集 54 帧，按 30 帧/秒和三分之一倍速度播放。最后的 23.8 和 19.5 来自开场示范。真实投放另用[对局回放](duel-round.md)验证。

<details>
<summary>复拍首轮 Blender 转台的两份输入清单</summary>

在首轮提交的检出中，按[预演工作流](../workflows/blender-preview.md)准备 Blender 5.3.1 与 FFmpeg。下列命令在工程外写入清单与成片。第一组检查高俯角下的五官和投币口，第二组检查较低视角下的侧影。两组同时改变布光和机位。Blender 仅用于审校形体，游戏中的球带和色板由 Godot 绘制。

```sh
out=$(mktemp -d)
cat > "$out/detail.json" <<'JSON'
{
  "scene": "table", "width": 1152, "height": 480, "fps": 30, "frames": 120,
  "board": [0,16,35,60,90,108],
  "lighting": {
    "world": [0.081,0.092,0.165], "samples": 16,
    "lights": [
      {"type":"SUN","at":[-2,-3,5],"aim":[0,0,0],"power":1.2,"size":0.18,"color":[1,0.91,0.83]},
      {"type":"AREA","at":[0.29,-0.18,0.68],"aim":[0,-0.6,0.145],"power":9,"size":0.68,"color":[0.69,0.84,1]},
      {"type":"AREA","at":[-0.34,-1.32,0.61],"aim":[0,-0.6,0.1],"power":8,"size":0.68,"color":[1,0.95,0.94]},
      {"type":"AREA","at":[1.02,-1.1,0.35],"aim":[0,-0.6,0.13],"power":4,"size":0.7,"color":[0.72,0.8,1]}
    ]
  },
  "items": [
    {"id":"piggy_bank","at":[-0.283,-0.608,0.0975],"rotate":{"keys":[[0,[0,0,14],[0,0,3]],[120,[0,0,374],[0,0,3]]]}},
    {"id":"penguin_tumbler","at":[0.027,-0.608,0.12],"rotate":{"keys":[[0,[0,0,-1],[0,0,3]],[120,[0,0,359],[0,0,3]]]}},
    {"id":"rubber_ball","at":[0.292,-0.608,0.0815],"rotate":{"keys":[[0,[19,0,0],[0,0,3]],[120,[19,0,360],[0,0,3]]]}}
  ],
  "views": [{"name":"turntable","stages":[{"from":0,"eye":{"at":[0,-1.95,1.06]},"target":{"at":[0,-0.608,0.108]},"fov":13.55}]}]
}
JSON

cat > "$out/turntable.json" <<'JSON'
{
  "scene": "table", "width": 1152, "height": 480, "fps": 30, "frames": 120,
  "board": [0,16,35,60,90,108],
  "lighting": {"world":[0.029,0.041,0.091],"samples":12},
  "items": [
    {"id":"piggy_bank","at":[-0.283,-0.5,0.0975],"rotate":{"keys":[[0,[0,0,14],[0,0,3]],[120,[0,0,374],[0,0,3]]]}},
    {"id":"penguin_tumbler","at":[0.027,-0.5,0.12],"rotate":{"keys":[[0,[0,0,-1],[0,0,3]],[120,[0,0,359],[0,0,3]]]}},
    {"id":"rubber_ball","at":[0.292,-0.5,0.0815],"rotate":{"keys":[[0,[19,0,0],[0,0,3]],[120,[19,0,360],[0,0,3]]]}}
  ],
  "views": [{"name":"turntable","stages":[{"from":0,"eye":{"at":[0,-1.59,0.6]},"target":{"at":[0,-0.5,0.115]},"fov":18.75}]}]
}
JSON

just assets preview --shots "$out/detail.json" --out "$out/high"
just assets preview --shots "$out/turntable.json" --out "$out/low"
```

</details>

## 尚待确认

1. 先在选物尺寸和斜侧面判断小猪侧腹是否过方。若需调整，优先移动截面位置，再决定是否增加边数。
2. 比较球体的切面和实际滚动。色差随物品翻转，检查它是否会被误读为固定在地面上的阴影。远景优先看主色、宽带和接触影。
3. 目前已在桌面浏览器验证 360×640 和 390×844。用手机实测时记录设备、系统、浏览器、持续运行时长、帧时间波动和发热。主流机 60 FPS、较低性能机 30 FPS 是待测目标。
4. 三件样品通过人工体验后，再调整选物桌、坡道、双轨和终点。随后复核陈列与跟拍机位，再扩展到其余物品和综艺演出。
