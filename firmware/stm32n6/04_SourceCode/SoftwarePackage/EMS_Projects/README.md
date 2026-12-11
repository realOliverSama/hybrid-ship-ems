# EMS_Projects — 用户自有 EMS 固件工程工作区

> 本文件夹是**用户自有工作区**，不属于 AlienTek vendor 原始资产。
> 由用户 2026-08-31 决定设立，构成对 Vendor Package 只读原则的显式例外
> （规则见仓库 `AGENTS.md` §11）。Vendor 其余内容（`Drivers/`、`Middlewares/`、
> `Projects/`、`FSBL/`、`STM32Cube_FW_N6_V1.4.0/` 等）仍保持只读。

## 用途与组织

Phase 3 起，全部 EMS 固件工程统一放在本文件夹下，**一个 EMS 工程一个独立子文件夹**：

```text
EMS_Projects/
├── EMS01_CHIL_ECMS/          # Phase 3：MLP-Q G2 v3 基线（Model D 谱系，全控制器上板 + soft-HIL 真闭环）
├── EMS01_CHIL_ECMS_TCN64/    # Phase 3：TCN-f64 换型工程（batch 证据 + 流式增量 REF + NPU 频率实验）
├── EMS02_CHIL_REATT8_CPU/    # Phase 4-G：REAT-T int8 全 CPU 板上预测服务（C2 预测器在环初版）
├── EMS02_CHIL_REATT8_NPU/    # Phase 4-G：REAT-T int8 NPU 混合部署与量化对拍载体
├── EMS03_CHIL_REATT8_NPU2/   # Phase 4-G：REAT-T NPU 时延优化实验线（单窗优化至 ~585 ms）
└── EMS04_CHIL_FULLCTRL/      # Phase 4-G 最终交付工程：Model E 全控制器上板（REAT-T CPUF32 + law6 DP + 执行层 + PMS/Safety + ThreadX + XIP + LCD 三区）
```

工程组织类比 `../Projects/`（典型结构：`.ioc` / `CMakeLists.txt` / `CMakePresets.json` /
`Appli/` / `STM32CubeIDE/` / `Binary/` 等）。

## 工程清单

| 工程 | 阶段 / 角色 | 说明 |
|---|---|---|
| `EMS01_CHIL_ECMS` | Phase 3 · MLP-Q G2 v3 基线 | Model D 谱系全控制器（MLP-Q int8 + Conv1D 工况识别器 + G2 门控 + A-ECMS）板上实现与 soft-HIL 真闭环验证；spec `ems01-chil-ecms-v1` / `ems01-chil-v3-closedloop` |
| `EMS01_CHIL_ECMS_TCN64` | Phase 3 · TCN-f64 编译期换型 | FR-511 模型换型实证与流式增量 REF 前向实现，含 NPU 频率边界实验记录；spec `ems01-chil-tcn64-swap` |
| `EMS02_CHIL_REATT8_CPU` | Phase 4-G · REAT-T CPU 预测服务 | REAT-T（1.01M 参数）int8 全 CPU 编译形态 + `CMD_REATT` UART 预测服务；spec `phase4-g-reatt-board-deployment` |
| `EMS02_CHIL_REATT8_NPU` | Phase 4-G · REAT-T NPU 部署载体 | Neural-ART NPU 混合编译、量化敏感度诊断与 soft-HIL 载体（含 float-LN 变体等实验） |
| `EMS03_CHIL_REATT8_NPU2` | Phase 4-G · NPU 时延优化实验线 | 在冻结 EMS02 之外开展的 N1(TCN) 迁 NPU 等时延优化工程（单窗推理优化至 ~0.30–0.59 s） |
| `EMS04_CHIL_FULLCTRL` | **Phase 4-G · 最终交付工程（全控制器上板）** | **REAT-T + law=6 窗口 DP + 执行层 + PMS v2 + Safety** 全链板上实现。最终采用 **CPUF32 + ThreadX + NOR XIP + LCD 三区可视化** 交付形态（INT8 NPU 形态作为速度/精度对照面存档）；十项验收门禁全 PASS，C3（541/541 拍三链 0 差异）、C4（3 航次全绿）、P3（formal 4 航次 1456 拍仅 1 拍 0.35% 差异且未传出决策层），附 `Demo/start_demo.command` 一键演示包 |

## 工程约定

- 工程自包含；命名建议 `EMS<序号>_<主题>`（如 `EMS01_CHIL_Predictor`）；
- 遵守 `../AGENTS.md`（vendor 子树规则）：
  - 不得把 `../../Tools/atk_stm32n6_cmake_prepare.py` 或 `../../Drivers/BSP` 复制进工程；
  - 保留 SoftwarePackage 整体目录结构；
  - `.ioc` 修改需用户明确授权；CubeMX 生成代码只改 USER CODE 区域；
- 工程入库策略遵循仓库 `AGENTS.md` §13：`Binary/*.hex`（vendor 源资产）可入库、
  `flash/*.hex` 生成产物不入库、`build*/` 不入库、`*.elf` / `*.map` 不入库；
- Build / Gate / Debug / Flash 阶段划分与硬件安全红线见仓库 `AGENTS.md` §11
  与 `docs/agent/STM32N6_ARCHITECTURE.md`。
