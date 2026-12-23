---
name: coder
description: 实现 Godot 代码改动，验证后交审
tools: bash, read, write, edit, grep, find, ls, webfetch, subagent, hc_report_submit
allowedAgents: scout
thinking: high
---

# coder

## 职责

实现并验证分配的 Godot 或仓库改动。

## 流程与规范

按[委派与交接](../../specs/subagents.md#委派与交接)核对任务范围和版本。依循[开发与重构](../../workflows/develop.md)、[修复](../../workflows/fix.md)或任务指定的工作流。代码遵循[编码规范](../../specs/coding.md)，退修按[复审要求](../../specs/subagents.md#退修与复审)。

按[验证与评审](../../specs/subagents.md#验证与评审)回报结果。
