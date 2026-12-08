# 资产规范

- 正式美术、音频和特效资源放在 `game/assets/`。随实体维护的规格占位资源放在对应实体的 `placeholder/` 子目录。可复用的通用资源放在 `game/shared/`。
- 目录和文件使用 `snake_case`。文件名体现用途和对应对象，例如 `tex_unit_portrait.png`、`sfx_menu_confirm.ogg`。贴图可用 `_d`、`_n` 等后缀标记用途。
- 资源按用途分组，可使用 `textures/`、`models/`、`materials/`、`audio/` 或 `vfx/` 等子目录。工程自有资源提交原件和适用的导入设置。Godot 的 `.godot/` 保持在本机。
- 像素风 2D 资源可使用最近邻过滤（nearest），以符合项目的视觉约定。实体占位资源应提供与正式资源一致的尺寸、朝向和动画约定，供美术制作、关卡编辑和测试使用。

## 原型 3D 占位模型（Sculta）

原型阶段的 3D 占位模型用 Sculta 源文件编写，编译为 glTF 2.0 二进制（`.glb`）后交给 Godot 导入。[原型 3D 建模](../workflows/prototype-3d.md)

- **工具边界**：Sculta 是 GPL-3.0-or-later 许可的离线开发工具，以 `sculta` 命令行运行。它只在开发和检查时生成 `.glb`，产物和工程不链接 Sculta，运行时没有 GPL 依赖。
- **目录与命名**：随实体维护的原型占位模型放在对应实体的 `placeholder/` 子目录，可复用的通用原型模型放在 `game/shared/models/`。文件名用 `snake_case` 并体现用途，例如 `prototype_block.sculta`。随工程提交 `.sculta`、同名的 `.glb` 和 `.glb.import`。
- **单位与贴地**：源文件首行写 `units("m")`，与 Godot 的米制单位一致。位于地面的零件用 `z0=0` 贴地，其余零件用 `| on(<零件>)` 贴合。
- **坐标系**：Sculta 以 Z 为上，导出到 glTF 时按 `Sculta (x, y, z) → Godot (x, z, -y)` 映射。Sculta 的 Z 轴高度即 Godot 的 Y 轴高度，Sculta 的 Y 轴正向对应 Godot 的 `-Z` 方向。
- **多零件**：每个命名零件导出为 glTF 根节点下的同名子节点。编译和校验都传 `--scene`，否则只导出最后一个零件。以 `_` 开头的临时零件不导出。
- **材质与 UV**：每个零件显式接 `mat(...)` 和 `unwrap()`。Godot 把 `mat(...)` 导入为 `StandardMaterial3D`，`unwrap()` 生成 LSCM UV。
- **门禁**：编译和校验都传 `--critique --json`，读取 JSON 中的 `ok`、`parts` 和 `lint`。每个零件须 `watertight`，`non_manifold_edges`、`non_manifold_verts`、`nan_verts` 和 `degenerate_faces` 须为 0，且 `lint.clean` 为 `true`。Sculta 在 lint 有 finding 时仍返回退出码 0，因此以 JSON 判定而不以退出码判定。
- **碰撞体**：`.glb` 不含碰撞形状。在 Godot 场景中挂载模型后，单独为实体配置 Jolt 碰撞体。
- **限制**：当前全局安装的 WASM 版（0.4.6）不支持读取本地文件的 `load()`。需要导入现有网格时，先用 Godot 直接导入该文件。

## 开发仓与资产仓

| 仓库 | 职责 | 交接产物 |
| --- | --- | --- |
| 资产仓 | 制作并审核素材，维护源文件、生产配方、规格和交付包。 | 固定提交下的 `dist/<版本>/`、交付清单和发布通知。 |
| 开发仓 | 锁定交付版本，维护 Godot 导入设置、资源映射、场景接入和实机验收。 | 资产锁、接入 PR、复验证据与适用的回填记录。 |

配置独立资产仓的项目，在开发仓登记资产仓地址、交付清单格式、接收路径和恢复命令。两仓分别按自身的流程和授权交付。开发过程中发现缺件或上游契约错误时，记录需求版本、资源 ID、实际缺口和阻塞影响，关联资产仓通知或按授权起草工单。原件修订在资产仓形成新交付，工程映射和运行时行为由开发仓修改。[授权规范](authorization.md#须经授权的操作)

### 资产仓交付

1. 固定需求来源、目标版本和资产覆盖范围。对存在缺口的条目记录可用成熟度、已满足内容和缺失项。
2. 按资产仓流程打包、校验消费文件和依赖，核对资源 ID、格式、许可及文件 SHA-256。需要视觉验收或规格变更时，记录适用决定。累积包声明兼容旧版本前，核对旧资源和依赖是否仍可消费。
3. 交付 PR 合入资产仓主线后，从可获取的固定提交回读交付包和文件，再按授权发布或更新同批交付通知。通知给出唯一推荐包、完整提交 SHA、清单链接、适用版本、变更和缺口。

发布通知证明资产在该提交可取用。是否完成工程接入，由开发仓根据实际导入及试玩结果判定。[升级素材](../workflows/assets-upgrade.md)

## 同步交付包

开发仓的 `game/assets/assets.lock.json` 记录所用资产仓、完整提交 SHA、`dist` 路径，以及每个消费文件的包内路径、落地路径和 SHA-256。锁的 `repository`、`commit`、`dist` 记录来源，`files` 的每项用 `source`、`target`、`sha256` 记录文件。`source` 相对于交付包，`target` 相对于 `game/assets/`。目录版本用于定位交付，具体字节由完整提交和清单固定。同一提交下读取清单、许可和全部依赖。临时检出路径和本机缓存不写入锁。

项目登记哪些原件随开发仓提交，哪些由 CI 或各 worktree 按锁恢复。`just assets` 使用支持文件锁和硬链接的 POSIX 文件系统。各 worktree 维护自己的导入产物和 `.godot/`。锁定的消费文件须保持与上游一致的字节，落地到 Git 跟踪区时一并核对 `.gitattributes` 中的文本转换。仅模板自有素材的项目按本仓的常规资源约定处理。[同步素材](../workflows/assets-sync.md)

### 恢复与版本切换

- 从当前目标检出的锁确定恢复版本；升级时从经核对的资产仓通知生成候选锁。从进程环境或 `.env` 设置 `GODOT_ASSETS_DIR` 指向本地资产仓检出。用 `just assets sync --dry-run` 预览，`just assets sync` 恢复原件。升级时用 `just assets checkout <候选锁> --dry-run` 预览，再执行 `just assets checkout <候选锁>`。需要独立核对时，可用 Git 从已有资产仓检出提取锁定包到空的临时目录。

  ```bash
  set -euo pipefail
  git -C "$assets_repo" cat-file -e "${assets_commit}^{commit}"
  git -C "$assets_repo" archive "$assets_commit" "$assets_dist" |
    tar -xf - -C "$asset_stage"
  ```

  `assets_repo` 为资产仓检出，`assets_commit` 为完整交付 SHA，`assets_dist` 为锁定的包路径，`asset_stage` 为已建的空目录。按锁用 `shasum -a 256` 或 `sha256sum` 核对提取文件。缺失、哈希不符、目标越出登记目录或已有未解释的文件差异时，先解决差异再写入目标检出。
- 在同一候选中处理锁、原件和映射。更新前对照旧锁确认现有文件，保留任何不能归属于旧交付的本地文件。候选锁移除的路径仍有原件时，先按旧锁核对归属并获准移走，再切换。恢复失败时保留旧候选与证据，按同一锁重试或从已验证的旧锁恢复。
- 用 `just assets verify` 核对已落地原件，再用 `just assets import` 在当前 worktree 生成 Godot 导入产物，在游戏入口核对受影响的加载、播放或特效调用。升级运行 `just check all`，需要比较表现时由同场景、同操作的前后证据支持验收。导出前用本次导出检出的锁完整恢复并复验。
