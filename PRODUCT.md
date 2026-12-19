# 重力对决

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

玩家在通勤或休息时用手机单手竖屏游玩。首次接触时，他们需要一眼看出哪些物品能拿、拖到哪里可以选中、怎样改变摆放角度。熟悉后，他们会根据上一轮的表现调整下一轮的选择。

## Product Purpose

《重力对决》是一款本地双轨物理对战游戏。双方从相同的六件日常物品中各选一件，同时亮牌，限时微调，在真实滑行和反弹后比较停点。先得三分者胜。对手由本机 AI 控制。

## Operating Context

玩家在 9:16 或更长的竖屏上完成一场对决。桌面窗口将竖屏场地居中，鼠标能分步完成触屏双指操作。正式对局、开发用的物理实验室和固定姿态展示各有入口。体验验收以正式对局为准。

## Design

[共同设计文档](DESIGN.md)沿用 Three.js 版的 Toy Arena Tactile 视觉体系。以场地与物品为视觉中心，按钮按下时呈现实体厚度变化，读数与信息栏保持扁平。玩家为天蓝，对手为橙色，撞板为紫色，同格为琥珀色。对手亮牌前，气泡只能透露公开的试拿与就绪状态。

设计文件来自 `nantas/slide-duel` 的 `eceabcda3d5e0512a2367f8a704bc647da2994a6`。更新时一起核对 `DESIGN.md`、[完整规范](.impeccable/design-full.md)和[组件数据](.impeccable/design.json)。其中的 CSS 和 TypeScript 路径属于 Web 仓。Godot 在 [DuelVisuals](game/shared/duel_visuals.gd) 中定义语义色、字体和布局，在 [DuelStageHud](game/systems/presentation/duel_stage_hud.gd) 中组织十个阶段。

## Constraints

对局无联网依赖。Jolt 负责 Godot 的物理和胜率样本，展示层只读比赛状态。玩家应当能随时分辨选中、锁定和即将释放。减少动效时保留全部可操作状态和结果信息。详见[对局操作和记录](docs/duel-round.md)。
