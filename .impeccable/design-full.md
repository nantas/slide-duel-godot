---
name: "Slide Duel (重力对决)"
description: "Toy Arena Tactile — 面向手机 9:16 竖屏双轨物理博弈的明快玩具综艺 UI 设计体系，以实体厚底区分可交互控件与扁平纯信息层。"
colors:
  action-yellow: "#facc15"
  action-yellow-lip: "#ca8a04"
  arena-cobalt: "#2563eb"
  arena-cobalt-lip: "#1d4ed8"
  player-sky: "#38bdf8"
  opponent-orange: "#fb923c"
  semantic-win: "#22c55e"
  semantic-upset: "#f43f5e"
  semantic-wall: "#a855f7"
  semantic-tie: "#f59e0b"
  studio-indigo: "#131d3b"
  studio-indigo-deep: "#0b1124"
  studio-indigo-line: "#334d85"
  control-navy: "#1e2e5c"
  surface-ivory: "#f8fafc"
  surface-ivory-lip: "#94a3b8"
  bubble-white: "#ffffff"
  text-secondary: "#cbd5e1"
typography:
  display:
    fontFamily: "'Fredoka', 'Rubik', 'PingFang SC', 'Noto Sans SC', sans-serif"
    fontSize: "2.25rem"
    fontWeight: 900
    lineHeight: 1.05
    letterSpacing: "0.04em"
    fontFeature: '"tnum"'
  headline:
    fontFamily: "'Fredoka', 'Rubik', 'PingFang SC', 'Noto Sans SC', sans-serif"
    fontSize: "1.375rem"
    fontWeight: 800
    lineHeight: 1.2
    letterSpacing: "0.01em"
  title:
    fontFamily: "'Rubik', 'PingFang SC', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "1rem"
    fontWeight: 800
    lineHeight: 1.25
    letterSpacing: "0.01em"
    fontFeature: '"tnum"'
  body:
    fontFamily: "'Rubik', 'PingFang SC', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "0.875rem"
    fontWeight: 600
    lineHeight: 1.4
    letterSpacing: "0em"
  label:
    fontFamily: "'Rubik', 'PingFang SC', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "0.75rem"
    fontWeight: 700
    lineHeight: 1.2
    letterSpacing: "0.02em"
    fontFeature: '"tnum"'
  caption:
    fontFamily: "'Rubik', 'PingFang SC', 'Noto Sans SC', system-ui, sans-serif"
    fontSize: "0.6875rem"
    fontWeight: 500
    lineHeight: 1.3
    letterSpacing: "0.01em"
rounded:
  sm: "8px"
  md: "14px"
  lg: "20px"
  full: "9999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
components:
  button-primary:
    backgroundColor: "{colors.action-yellow}"
    textColor: "{colors.studio-indigo-deep}"
    typography: "{typography.title}"
    rounded: "{rounded.md}"
    padding: "12px 24px"
    height: "48px"
  button-secondary:
    backgroundColor: "{colors.surface-ivory}"
    textColor: "{colors.studio-indigo-deep}"
    typography: "{typography.body}"
    rounded: "{rounded.md}"
    padding: "10px 18px"
    height: "44px"
  button-control:
    backgroundColor: "{colors.control-navy}"
    textColor: "{colors.bubble-white}"
    typography: "{typography.body}"
    rounded: "{rounded.md}"
    padding: "10px 14px"
    height: "44px"
  button-control-active:
    backgroundColor: "{colors.arena-cobalt}"
    textColor: "{colors.bubble-white}"
    typography: "{typography.body}"
    rounded: "{rounded.md}"
    padding: "10px 14px"
    height: "44px"
  hud-info-bar:
    backgroundColor: "{colors.studio-indigo}"
    textColor: "{colors.bubble-white}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "8px 12px"
  badge-event:
    backgroundColor: "{colors.semantic-wall}"
    textColor: "{colors.studio-indigo-deep}"
    typography: "{typography.label}"
    rounded: "{rounded.full}"
    padding: "4px 10px"
  modal-card:
    backgroundColor: "{colors.studio-indigo}"
    textColor: "{colors.bubble-white}"
    typography: "{typography.body}"
    rounded: "{rounded.lg}"
    padding: "20px"
  popup-bubble:
    backgroundColor: "{colors.bubble-white}"
    textColor: "{colors.studio-indigo-deep}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "6px 10px"
---

# Design System: Slide Duel (重力对决)

## Overview

**Creative North Star: "Toy Arena Tactile"**

以明快的玩具综艺赛场呈现物理对决，参考 Kenney UI Pack 的圆润轮廓和实体按键品质。弃用暗玻璃拟态；明确区分可操作的实体与扁平信息。

**Key Characteristics:**

- 触控按键和决策弹窗带实体厚底，信息栏保持扁平。
- 玩家天蓝、对手橙与独立事件色在赛道和界面中一致。
- 几何圆润展示字体、清晰层级和可伸缩中英排版。
- 白色漫画气泡与路径图标为赛场提供一致的反馈语言。

## Colors

### Primary

行动黄 `#facc15` 用于主行动和终点，底边黄 `#ca8a04` 表示厚度；钴蓝 `#2563eb` 与底边 `#1d4ed8` 表示场内控制激活。

### Secondary

玩家天蓝 `#38bdf8` 与对手橙 `#fb923c` 标识双方；象牙白 `#f8fafc` 和底边灰 `#94a3b8` 用于次要行动。

### Tertiary

胜利绿 `#22c55e`、爆冷或危险玫红 `#f43f5e`、撞板紫 `#a855f7`、同格提醒金 `#f59e0b` 分别表达独立事件。事件胶囊使用实底和深靛 `#0b1124` 文字，满足 WCAG AA 4.5:1 对比度。

### Neutral

信息栏使用深靛 `#131d3b`，可按 92% 不透明度呈现；局数等中性胶囊使用完全不透明的 `#131d3b` 和白字。深描边与最深底色为 `#0b1124`，信息栏结构线为 `#334d85`，控制常态为 `#1e2e5c`。白色 `#ffffff` 用于气泡和深底主字，次级说明用 `#cbd5e1`，浅底次级说明可用 `#94a3b8`，须保持可读对比。

### Named Rules

**The Player-Event Decoupling Rule.** 撞板使用亮紫，玩家身份使用天蓝，两者不得混用。

**The Single Source Palette Rule.** UI CSS 自定义变量、3D 的 `tuning.palette` 和头像色板统一引用 `src/config/tuning.ts` 的 `semanticPalette`，避免独立硬编码漂移。

## Typography

**Display Font:** Fredoka / Rubik，中文回退 PingFang SC / Noto Sans SC。

**Body Font:** Rubik，中文回退 PingFang SC / Noto Sans SC。Fredoka 与 Rubik WOFF2 自托管于 `public/fonts/`，随包 SIL OFL 1.1 许可证见 `public/fonts/OFL.txt`。

**Character:** 圆润几何展示字传达玩具感；正文保持清晰，数字稳定对齐。

### Hierarchy

- `display`：36px / 900 / 1.05 / 0.04em，用于 VS 和大型比分。
- `headline`：22px / 800 / 1.2 / 0.01em，用于阶段及结算标题。
- `title`：16px / 800 / 1.25 / 0.01em，用于主按钮和卡片标题。
- `body`：14px / 600 / 1.4 / 0em，用于正文及次级按钮。
- `label`：12px / 700 / 1.2 / 0.02em，用于徽章、数据标签。
- `caption`：11px / 500 / 1.3 / 0.01em，用于辅助说明。

### Named Rules

**The Three-Weight Discipline Rule.** 按语义使用展示强调（800–900）、标签强调（700）和正文说明（500–600）三组字重，不随控件临时增加等级。

**The 11px Floor Rule.** 所有可见文字不得小于 11px。

**The Bilingual Elasticity Rule.** 中英文容器使用弹性宽度、`min-width: 0` 与必要的换行或截断；胶囊内容使用 `whitespace-nowrap`，外层允许横向滚动或合理截断。

**The Tabular Numeric Rule.** 比分、倒计时、距离和胜率启用 `tnum` 等宽数字。

## Layout

以手机 9:16 竖屏为骨架，四边尊重安全区；十阶段使用顶部常驻信息栏、中央偏上的决策弹窗与底部单手操作坞。确认弹窗定位 `top-[18%]`，避让准备区托盘。根 HUD 容器 `pointer-events: none`，只有控件单独启用 `pointer-events: auto`；每个交互命中区至少 44×44px。容器随中英文宽度伸缩，长内容可换行或滚动，避免遮挡。高频读数通过 RAF 直写 DOM，不经 React state。

## Elevation & Depth

**The Depth Means Action Rule.** 可交互控件与决策弹窗壳强制带 4–6px 实体下压底边；纯信息 HUD 栏和徽章为 0px 扁平零底边。全站弃用 `backdrop-blur` 玻璃拟态；3D 浮空高频数字使用 `0 2px 0 #0b1124` 硬文字投影。

### Shadow Vocabulary

- 主按钮：`0 4px 0 #ca8a04`；次按钮：`0 4px 0 #94a3b8`。
- 控制键：`0 4px 0 #0b1124`；激活控制键：`0 4px 0 #1d4ed8`。
- 决策弹窗：`0 6px 0 #0b1124`；浮空数字：`0 2px 0 #0b1124`。
- 漫画气泡：`0 2px 0 #0b1124` 仅作为轮廓浮起，不模拟按钮厚底。

### Named Rules

**The Pressed Surface Rule.** 按下位移 3–4px 并同步压缩底边；禁用态压平。

## Shapes

圆角依次为 8、14、20、9999px，分别用于小控件、按钮与信息栏、弹窗、胶囊。交互控件与白底气泡使用 2px 实色深描边；纯信息栏使用 1.5px `#334d85` 结构细边。漫画气泡以尖角指向头像，轮廓与主体连贯。所有图标使用纯路径内联 SVG，支持 `currentColor`，替换 emoji。

## Components

### Buttons

Primary 使用行动黄、深靛文字和 48px 高度；Secondary 使用象牙白、深靛文字和 44px 高度；Arena Control 常态深蓝，激活钴蓝，高度 44px。统一 14px 圆角及实体底边，hover 提亮并保留底边，focus-visible 显示清晰轮廓；active 下移 3–4px 并压缩底边，disabled 压平且 `opacity: 0.45`。确认按钮复用 Primary，禁止内联另造样式。

### Chips

状态徽章、事件 Pill 和已出场历史 Chip 都是扁平信息，零底边；事件依语义着色，历史列表可横向滚动，胶囊内容保持 `whitespace-nowrap`。桌面物品名称 `.hud-item-tip` 是深靛底、天蓝细边的扁平胶囊，与对手漫画气泡区分。

### Cards / Containers

Interactive Modal Card 使用深靛底、20px 圆角和 6px 实体底边；Flat Info HUD Bar 使用 92% 不透明深靛底、1.5px 蓝色细边和零底边。WinrateBar 是玩家天蓝与对手橙的双轨条形图，支持展开、收拢和 500ms 填充过渡。DebugDrawer 仅在 `?debug=1` 可见。对局期间（含 `racing`）原款 `44×44px` 静音键始终位于双方头像和比分框下方，贴屏幕左侧安全边缘。

### Inputs / Fields

仅 DebugDrawer 使用紧凑表单：深靛底、清晰边框、8px 圆角、11px 以上文字；焦点有可见轮廓，禁用态降低透明度。可操作区域至少 44×44px。

### Popup Emote & Opponent Pick Bubble

从 `kenney_emotes-pack` 矢量源重新生成纯白漫画气泡和内部符号，使用 2px 深靛描边与指向尖角，与 `AvatarPortrait.tsx` 风格统一。敌方拿起物品提示及表情变化锚定对手头像侧，使用无缝拼接的内联 SVG 尖角，单次仅显示一枚，不可交互；具体触发节拍实机联调确定。

## Do's and Don'ts

### Do:

- **Do** 使用实体厚底标识可交互控件。
- **Do** 将纯信息栏与徽章保持扁平。
- **Do** 为所有交互提供至少 44×44px 命中区和可见焦点。
- **Do** 为胶囊设置 `whitespace-nowrap` 并处理外层溢出。
- **Do** 统一 UI、赛道与头像语义色。
- **Do** 使用等宽数字、11px 以上文字及中英弹性容器。
- **Do** 复用主按钮样式及纯路径 SVG 图标。

### Don't:

- **Don't** 让确认按钮内联样式漂移。
- **Don't** 使用小于 11px 的碎字。
- **Don't** 制作无厚底的伪按钮或带厚底的伪信息条。
- **Don't** 使用 emoji 图标或 `backdrop-blur`。
- **Don't** 用玩家天蓝表示撞板。
- **Don't** 将按钮命中区缩小到 44px 以下。
- **Don't** 让胶囊缺少 `whitespace-nowrap` 或让英文内容溢出。
