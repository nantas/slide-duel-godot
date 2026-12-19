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

<!-- impeccable:design-map -->
Name: Slide Duel (重力对决)
Colors: primary: action-yellow #facc15; secondary: player-sky #38bdf8; neutral: studio-indigo #131d3b; primary: action-yellow-lip #ca8a04; primary: arena-cobalt #2563eb (+13 more in the sidecar)
Fonts: Fredoka (display, headline); Rubik (title, body, label, caption)
Spacing: xs 4px, sm 8px, md 12px, lg 16px, xl 24px
Radius: sm 8px, md 14px, lg 20px, full 9999px
North Star: "Toy Arena Tactile"
Rules:
- The Player-Event Decoupling Rule. 撞板使用亮紫，玩家身份使用天蓝，两者不得混用。
- The Single Source Palette Rule. UI CSS 自定义变量、3D 的 `tuning.palette` 和头像色板统一引用 `src/config/tuning.ts` 的 `semanticPalette`，避免独立硬编码漂移。
- The Three-Weight Discipline Rule. 按语义使用展示强调（800–900）、标签强调（700）和正文说明（500–600）三组字重，不随控件临时增加等级。
- The 11px Floor Rule. 所有可见文字不得小于 11px。
- The Bilingual Elasticity Rule. 中英文容器使用弹性宽度、`min-width: 0` 与必要的换行或截断；胶囊内容使用 `whitespace-nowrap`，外层允许横向滚动或合理截断。
- The Tabular Numeric Rule. 比分、倒计时、距离和胜率启用 `tnum` 等宽数字。
- The Depth Means Action Rule. 可交互控件与决策弹窗壳强制带 4–6px 实体下压底边；纯信息 HUD 栏和徽章为 0px 扁平零底边。全站弃用 `backdrop-blur` 玻璃拟态；3D 浮空高频数字使用 `0 2px 0 #0b1124` 硬文字投影。
- The Pressed Surface Rule. 按下位移 3–4px 并同步压缩底边；禁用态压平。
Don't:
- Don't 让确认按钮内联样式漂移。
- Don't 使用小于 11px 的碎字。
- Don't 制作无厚底的伪按钮或带厚底的伪信息条。
- Don't 使用 emoji 图标或 `backdrop-blur`。
- Don't 用玩家天蓝表示撞板。
- Don't 将按钮命中区缩小到 44px 以下。
- Don't 让胶囊缺少 `whitespace-nowrap` 或让英文内容溢出。
Do:
- Do 使用实体厚底标识可交互控件。
- Do 将纯信息栏与徽章保持扁平。
- Do 为所有交互提供至少 44×44px 命中区和可见焦点。
- Do 为胶囊设置 `whitespace-nowrap` 并处理外层溢出。
- (+3 more)
Map: src/config/tuning.ts
Map: public/fonts/
Map: public/fonts/OFL.txt
Full: .impeccable/design-full.md (read a section when you need its detail)
