# softreg/ — 上位机演示与软著申报支撑工作区

> **入库策略**: 源码与冻结预测示例入库；运行导出目录 `out/`、Simulink 缓存 `slprj/` 与 `*.slxc` 不入库（见 `.gitignore`）。

本目录存放**甲醇混合动力船舶预测式能量管理仿真与评估系统 V1.0** 的独立 MATLAB 上位机演示与自检入口（与主工程解耦隔离，只读消费 Phase 4-F `formal_epoch3_genB` 冻结语料或调用现场仿真）。

## 内容清单

| 条目 | 类型 | 说明 |
|---|---|---|
| `ems_app.m` | 文件 | MATLAB GUI 演示入口：支持 **历史正式实验回放**（只读载入 `formal_epoch3_genB` 48 航次 × P0/C0/C1/C2 四臂 27 通道 1 Hz 轨迹、10 s 决策 trace 与终态指标，基于冻结常数 `k_eq = 0.5457 kg/kWh` 展示对比）与 **现场仿真**（调用 Model E 真实模型执行新一次 Simulink 闭环仿真并导出结果至 `out/<时间戳>/`） |
| `ems_smoke_test.m` | 文件 | 非 GUI 端到端自检脚本（T1–T6）：校验语料完整性、`.mat` SHA-256 哈希自洽、27 通道完备性、`J_FEC` 折算一致性、与 `_analysis/effect_analysis_primary_epoch3.json` 逐位交叉核验及 `artifacts/` 预测示例自洽 |
| `tools/` | 目录 | 辅助离线推理脚本：`reatt_traj_demo.py`（使用冻结确认阶段 REAT-T `reatt_s0` 对 `iid/val` 航次执行真实 30×10 s 多步 `q10/q50/q90` 分位数推理，产出对照图/CSV/溯源清单到 `artifacts/`） |
| `artifacts/` | 目录 | 离线推理示例产物：`reatt_pred_FLTA_S5_D04001_M1.{csv,png,manifest.json}` |
| `out/` | 目录 | 运行与 smoke test 输出目录（每次运行按时间戳生成，**不入库**） |
| `slprj/` / `*.slxc` | 缓存 | Simulink 编译缓存（**永不入库**） |

## 快速用法

```matlab
% 1. 运行非 GUI 链路自检（输出至 softreg/out/smoke_<时间戳>/）
run('softreg/ems_smoke_test.m')

% 2. 启动上位机 GUI
cd softreg
ems_app
```

## 维护规则

新增/移动/重命名/删除本目录内任何文件或文件夹，必须同步更新本 README（见 `AGENTS.md` §20）。
