# 研发 PR 交付

检查和评审通过后，按此流程准备、发布、更新或跟进研发 PR，并交人验收。

1. **对账**。派 `worker` 按[提交前要求](../specs/pr.md#提交前)核对当前差异、工单与验证记录。只问状态时汇报核对结果。需要跟进时沿用已有 PR 并派人处理问题。
2. **复验候选并取证**。派 `worker` 按[证据版本](../specs/pr.md#证据版本)复用仍适用的检查和试玩记录，复验受影响的项目。按[运行记录](../specs/pr.md#运行记录)核对证据，缺少适用媒体时转[录制验收证据](recording.md)补齐。同一候选树、范围与有效证据已有同版通过的 `reviewer` 评审时直接复用，仅在候选变化或补齐新证据后交 `reviewer` 复核。证据仍缺或复核未通过时，暂停交付并报告停点。
3. **审核单测**。候选涉及 Godot 单测变化时，按[单测审核](unit-test-review.md)核对。更新 PR 后，按新的比较区间复核受影响的用例。
4. **准备本地草稿或交付 PR**。lead 按 [PR 交接](../specs/subagents.md#pr-交接)向 `pr` 提供候选和证据。只交本地结果时按[本地交付](../specs/pr.md#本地交付)拟草稿。需发布或更新时，按[操作授权](../specs/authorization.md#须经授权的操作)核对后转 [PR 正文写入](pr-edit.md)。缺少授权时保留本地草稿。远端读回成功后，按[阶段登记](deliver.md#写入工程工单阶段)处理适用的工单记录。
5. **交付并安排人验**。按[交付与进度](../specs/reporting.md#交付与进度)与[UI Hub 呈现与外链规范](../specs/reporting.md#ui-hub-呈现与外链规范)发布 `deliver-pr-<N>` 决策卡提供候选版本、四维合并风险摘要与验收入口，顶部 `links` 附完整 GitHub PR/Issue URL、局域网 `?case=<场景名>` 体验链接及 `/review/<bundle_id>/` 媒体链接（适用浏览器体验时由 Agent 先运行 `just preview` 同步至当前候选）。适用人验时按 [G6](../specs/authorization.md#闸门)及[合入条件](../specs/pr.md#合入条件)交用户验收。收到结论后按[记录触发](../specs/comments.md#记录触发)核对并登记适用记录，再按实际目标分支转[研发 PR 合入](merge.md)或[发布分支合入](release-branch-merge.md)。
