# ADR 0003 独立 World3D 与零容差二进制回放

## 状态

已接受。

## 决策

每次物理校准和回放都创建独立的 `World3D`。校准过程固定为 60 Hz，并按投放记录逐帧推进。

回放记录使用 `FileAccess.store_var()` 写入原生 `Dictionary`，使用 `FileAccess.get_var()` 读取。`*.trace.bin` 包含 `fingerprint`、`samples`、`record` 和 `result`。`record` 保存 `initial`、`final` 等回放数据。

比较器通过 `DuelRace.fingerprint()` 核对同平台、同构建和同物理指纹。比较采用零容差。任一帧的状态不同就报告首个偏离步，并保留两端数据供审阅。

缺少 `samples` 或 `fingerprint` 的旧 `round.bin` 按记录中已有字段继续核对。读取原生字典避免自定义对象反序列化风险。

## 依据

独立世界隔离全局物理状态。固定频率和二进制字段减少文本格式与平台转换造成的误差。分层物理指纹能发现构建、配置或物理参数变化。零容差能发现物理确定性回归。

## 影响

新增记录字段时更新轨迹构造、比较器和兼容分支。校准工具不得复用正在运行的游戏世界。
