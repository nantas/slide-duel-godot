# 开发工作流

需要把需求整理成工单时，从[拆票](workflows/split-requirement.md)开始。

## 开发循环

- [日常开发](workflows/daily.md)适用于单人本地开发，从 `just init` 到修改、验证和提交。
- [物品物理调优与固化](workflows/physics-tuning.md)用于通过 Web 实验室调试单物、多刚体部件、机械约束与共享材质，分析影响面、固化配置并按分层指纹登记签核。
- [检查与单测](workflows/checks.md)用于按改动选查及复验，涵盖 `just check affected`、`just check pre-commit`、`just check unit`、`just check replay`、`just check all` 和 `just preview`。
- [录制验收证据](workflows/recording.md)用于制作 PR 运行记录中的截图、视频和对比。
- [准备和清理 Worktree](workflows/worktree.md) 用于为独立写入或只读核对准备、初始化和移除检出。
- [同步素材](workflows/assets-sync.md)用于新检出、切分支后或导出前恢复锁定素材和导入产物。
- [升级素材](workflows/assets-upgrade.md)用于切换到上游新 `dist` 版本，验证并提交锁清单。
- [原型 3D 建模](workflows/prototype-3d.md)用于用 Sculta 编写占位模型，编译为 glTF 并接入 Godot 场景。

## 按任务

- [调研](workflows/investigate.md)用于解释、查状态或只拟方案。
- [修复缺陷](workflows/fix.md)用于复现并修正已有行为，验证回归风险。
- [开发与重构](workflows/develop.md)用于按切片交付新功能或保持行为不变的重构。
- [原型验证](workflows/prototype.md)用于实跑比较备选路线、交付结论并归档实验分支。
- [性能诊断与优化](workflows/performance.md)用于定位热点或按相同口径复测优化候选。

## 工单与交付

- [拆票](workflows/split-requirement.md)用于整理需求、发布 `draft` 并交人审阅。
- [工单交付](workflows/deliver.md)用于核对开工条件并推进 L0 或 L1 交付。
- [L2 汇总交付](workflows/deliver-l2.md)用于按依赖推进子单和汇总候选，组织整体验收。
- [研发 PR 交付](workflows/pull-request.md)用于准备、发布或跟进研发 PR，并交人验收。
- [PR 正文写入](workflows/pr-edit.md)用于提交并推送受审候选、创建草稿或更新 PR 正文、上传媒体并读回核对。
- [研发 PR 合入](workflows/merge.md)用于在取得合入授权后完成核对、合并、复验、回填和汇报。
- [PR 合入与复验](workflows/merge-verify.md)供研发和发布分支的合入工作流调用，用于转正式、核对 G6 人工验收记录、合并并复验。
- [合入后分支清理](workflows/branch-cleanup.md)用于 PR 合入并复验通过后同步本地目标分支、移除本次检出和清理源分支。
- [结案复核](workflows/closeout.md)用于最后一条关联 PR 合入或关闭后，或交付对账时，复核结案条件并回填。
- [设计需求交验](workflows/design-acceptance.md)用于在声明设计需求的 PR 合入并复验后回填交付、发布初筛并推进阶段。
- [审核单测](workflows/unit-test-review.md)用于审核候选的 Godot 单测变化或做单测专项审查。

## 发版与维护

- [发版](workflows/release.md)用于推进 alpha、beta、rc 和正式版，并向 `main` 补入变更记录。
- [发布分支合入](workflows/release-branch-merge.md)用于合入目标为 `release/*` 的 PR，并推进适用的 hotfix 正向补修。
- [老版本修复跟进](workflows/backport.md)用于评估并移植已合入 `main` 的修复，向原工单或来源回填结果。

## 试验流程

- [同步 DWBonk 的通用设计](experimental/sync-dwbonk.md)用于审核 DWBonk 的 `main` 并适配骨架。

新增试验时按[试验文档](specs/authoring.md#试验文档)书写。
