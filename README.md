# Hybrid Ship EMS — 混合动力船舶预测式能量管理系统

> **边缘 AI 负荷预测 × 预测式自适应 ECMS × STM32N647 全控制器嵌入式部署与 soft-HIL 真闭环验证**

[![MATLAB/Simulink](https://img.shields.io/badge/Simulink-Script--Driven%20Model%20E-0076A8)](model/README.md)
[![Deep Learning](https://img.shields.io/badge/Predictor--v3-REAT--T%20%281.01M%29-FF6F00)](model/simulink_modelE_%28Phase4_Physics%29/README.md)
[![Embedded](https://img.shields.io/badge/MCU-STM32N647%20%7C%20ThreadX%20%7C%20XIP-03234B)](firmware/README.md)
[![Verification](https://img.shields.io/badge/Verification-Pre--Registered%20192--Run%20%2B%20soft--HIL-2E7D32)](docs/phase4_research_roadmap.md)

本仓库是一个面向 **500 t 级直流母排甲醇–锂电池混合动力船舶** 的端到端能量管理系统（EMS）研究与工程实现平台，完整覆盖 **高保真船舶物理建模 → 真实内河/近海工况与防泄漏数据集构建 → 多步负荷分位数神经网络预测 → 预注册预测式节能控制对照实验 → STM32N647 全控制器上板部署与 soft-HIL 真闭环验证**。

---

## 目录

- [1. 项目背景与研究目标](#1-项目背景与研究目标)
- [2. 系统架构与研究演进](#2-系统架构与研究演进)
- [3. 核心成果与实测数据](#3-核心成果与实测数据)
- [4. 仓库目录结构](#4-仓库目录结构)
- [5. 模型与固件谱系](#5-模型与固件谱系)
- [6. 环境配置与快速开始](#6-环境配置与快速开始)
- [7. 工程纪律与可复现性](#7-工程纪律与可复现性)
- [8. 关键文档导航](#8-关键文档导航)

---

## 1. 项目背景与研究目标

### 船舶动力拓扑

本课题依托实际甲醇混合动力示范船直流配电架构展开建模与控制研究（设备标定原始依据见 [`docs/reference/20260526设备参数.md`](docs/reference/20260526设备参数.md)）：

- **甲醇发电机组**：2 × 500 kW（潍柴 WH17ME，经整流接入 750 V 直流母排，双机独立启停与热态时序管理）；
- **动力电池系统**：1071.36 kWh LFP 电池组（576 V × 930 Ah/侧 × 2，经双向 DC/DC 下垂并网，1RC 等效电路 + SOP 四约束）；
- **推进与日用负载**：双推进电机聚合额定 700 kW（直流母排使机组转速与推进负荷解耦）+ 船用日用负荷。

### 核心物理问题

甲醇发电机组的比油耗（BSFC）在低负荷区呈强烈非线性恶化（最优约 427 g/kWh，25% 低负荷区恶化 +30%～+70%）。借助锂电池作为能量缓冲，EMS 可通过合理调度机–电功率分配与机组启停，将机组运行点搬移至高效区间。

本项目围绕四个核心工程与科学问题层层推进并形成闭环证据：

1. **物理真实性**：构建“航行环境（水深/水流/阻力带）→ 船体与推进物理 → 负荷需求 → 机–电–母排耦合”的脚本驱动 Simulink 物理模型（Model E）与四层模块化 PMS + 独立 Safety 保护层；
2. **多步不确定性预测**：在严格防泄漏的因果数据集（Dataset v3）上训练多步负荷分位数预测模型（Predictor-v3），输出未来 `30 × 10 s`（5 分钟）的 `q10 / q50 / q90` 轨迹预测；
3. **预测式节能控制价值量化**：通过预注册的四臂配对对照实验（192 条冻结航次运行），剥离控制律收益与预测信息纯净收益，并给出安全非劣化与敏感性边界；
4. **边缘硬件全控制器落地**：将 **REAT-T 预测器 + law=6 窗口 DP 决策律 + 执行层 + PMS v2 + Safety** 完整移植至 **AlienTek ATK-STM32N647** 开发板，在真实嵌入式 RTOS（ThreadX）与 NOR XIP 启动形态下完成整机 soft-HIL 真闭环验证。

---

## 2. 系统架构与研究演进

### 研究阶段演进全景（Phase 0 → Phase 4-G）

```mermaid
flowchart LR
    P0["Phase 0–2.5<br/>Model A–D<br/>DP 上限 / ECMS / MLP-Q G2"]
    P3["Phase 3<br/>EMS01 (STM32N647)<br/>MLP-Q + TCN64<br/>Model D soft-HIL 真闭环"]
    P4AB["Phase 4-A / 4-B<br/>Model E 物理重构<br/>PMS v2 + Safety 层"]
    P4CD["Phase 4-C / 4-D<br/>Mission v3 工况生成<br/>Dataset v3 (576 IID + 200 OOD)"]
    P4E["Phase 4-E<br/>Predictor-v3 五架构选模<br/>Winner: REAT-T (1.01M)"]
    P4F["Phase 4-F<br/>预注册 PPE 对照实验<br/>48 航次 × 4 臂 = 192 Runs"]
    P4G["Phase 4-G<br/>EMS04 全控制器上板<br/>CPUF32 + ThreadX + XIP + LCD"]

    P0 --> P3 --> P4AB --> P4CD --> P4E --> P4F --> P4G
```

### Phase 4-G 整机 soft-HIL 闭环架构

```mermaid
flowchart TB
    subgraph Host["Host PC（Model E 物理被控对象 · Codegen C / Simulink）"]
        Env["航行工况与环境<br/>水深 H/T · 水流 · 航速剖面"]
        Plant["Model E 船体/推进/双机组/<br/>1RC LFP 电池/750 V 直流母排"]
        Env --> Plant
    end

    subgraph Board["STM32N647 开发板（EMS04_CHIL_FULLCTRL · ThreadX + NOR XIP）"]
        Feat["板上特征构建与归一化<br/>历史窗 300×11 + 已知未来 30×6"]
        NN["REAT-T 负荷预测器 (FP32)<br/>输出未来 30×10 s (q10/q50/q90)"]
        DP["law=6 窗口 DP 决策律 (10 s)<br/>输出等效因子修正 Δλ"]
        Exec["执行层 + PMS v2 + Safety (1 Hz)<br/>机组启停 / P_gen_ref / 安全互锁"]
        LCD["板载 LCD 三区实时监测<br/>过去实际vs预测 · 中缝now · 未来预测"]
        Feat --> NN --> DP --> Exec
        NN -.-> LCD
        Exec -.-> LCD
    end

    Plant -- "1 Hz 遥测 / 10 s 特征帧 (UART)" --> Feat
    Exec -- "P_gen_ref & 机组指令 (UART)" --> Plant
```

---

## 3. 核心成果与实测数据

> 下述所有数值均直接引自仓库内已冻结的机器可读验证产物（JSON / CSV / 报告），严格遵循结论边界与诚实报告纪律。

### 3.1 Model E 物理模型与 PMS v2 安全层（Phase 4-A / 4-B）

- **顶层 16 子系统、全脚本驱动**（[`model/simulink_modelE_(Phase4_Physics)/`](model/simulink_modelE_%28Phase4_Physics%29/README.md)）：采用 From/Goto 总线制网表 + 4×4 正交布局，零 GUI 手工状态；
- **物理建模升级**：500 t 口径船体深水阻力 + 浅水效应 $\Delta r(H/T, Fr_h)$ + 伴流分数 $w(H/T)$ 信号化、DG1/DG2 双机组独立启停状态机（25 s / 5 s / 30 s 热态时序）与 per-genset PCHIP BSFC、LFP 1RC ECM 电池与 SOP 四约束；
- **模块化控制与安全层**：`07_PMS_v2` 四层控制链（Demand / Commitment Stateflow / Dispatch / Manual）+ 独立 `16_Safety_Interlock`；
- **验证门禁**：T-412 整体物理 Gate（G1–G6）`overall = true`；43 号控制层 Gate（C1–C7，134 判据）+ 44 号负向缺陷注入全检出。

### 3.2 Dataset v3 与多步负荷预测器 REAT-T（Phase 4-C / 4-D / 4-E）

- **Dataset v3**：基于条件 DAG 环境真值与严格因果预报器（`GOOD_V1` / `DEGRADED_V1`），冻结 **576 条 IID 航次 + 5 轴 × 40 条 OOD 航次**，通过 L1–L3 三级防泄漏审计；
- **五候选架构单向选模**：在验证集（val-only）上对比 **MLP-Q-v3 / TCN-Q / TFT / Transformer / REAT-T**，**REAT-T**（`reatt-t018`，1,012,835 参数，输出未来 30×10 s 的 `q10 / q50 / q90`）以最低 `sg_macro pinball` 胜出并封印（96 成员哈希证据包）；
- **密封终评离线精度（交付种子 `s0`，`FINAL_WINNER_EVIDENCE_PACKAGE.json`）**：

| 评估域 | 样本规模 | E300 MAE | E300 RMSE | Population $R^2$ | NMAE (q50) |
|---|---|---:|---:|---:|---:|
| **IID Test**（密封终评） | 72 航次 / 25,236 窗 | **0.746 kW** | **1.026 kW** | **0.9931** | **6.35%** |
| **OOD A1 轴**（极端流/浅水） | 40 航次 | 3.91 kW | — | 0.914 | 29.0% |
| **OOD B1 / C1 / C2 / C3 轴** | 各 40 航次 | 1.37–2.00 kW | — | 0.948–0.980 | — |

### 3.3 预注册预测式 EMS 正式对照实验（Phase 4-F，`formal_epoch3_genB`）

在 **48 条冻结航次（LOW / MID / HIGH 负荷波动分层各 16 条）× 4 臂 = 192 条正式运行** 上完成预注册对照，FC-3 权威重判 **192/192 FEASIBLE**，G1–G9 九项验收门禁全 PASS，25 份工件经 SHA-256 哈希链密封（详见 [`EPOCH3_GENB_EFFECT_REPORT.md`](model/simulink_modelE_%28Phase4_Physics%29/results/ppe_practical/formal_epoch3_genB/_analysis/EPOCH3_GENB_EFFECT_REPORT.md)）：

- **四臂定义**：
  - `P0`：传统 SOC 自适应 ECMS 规则基线（`law=5`，不使用未来信息）；
  - `C0`：预测增强 ECMS + 严格因果持续性预测（`law=6`）；
  - `C1`：预测增强 ECMS + 完美未来信息参照（`law=6`，存储真值查表）；
  - `C2`：预测增强 ECMS + **REAT-T (`reatt_s0`) q50 神经网络预测**（`law=6`）。

| 对比维度 | 指标定义 | 点估计 | 统计置信 / 说明 |
|---|---|---:|---|
| **总体节油（C2 vs P0）** | 等效燃油 $J_{\text{FEC}}$（$k_{\text{eq}} = 0.5457\ \text{kg/kWh}$） | **−14.47 kg/航次（≈ −6.5%）** | 95% CI [−19.5, −9.2]，Wilcoxon $p = 2.5\times10^{-9}$；48 航次中 47 条节油（LOW −8.1% / MID −7.6% / HIGH −3.9%） |
| **完美信息增量 $B_{\text{perfect}}$** | 持续性 C0 → 完美信息 C1（占 $J_{C0}$） | **+0.156 pp** | 95% CI [0.014, 0.310]，Holm $p = 0.017$ |
| **神经网络预测增量 $B_{\text{predicted}}$** | 持续性 C0 → REAT-T C2（占 $J_{C0}$） | **+0.148 pp** | 95% CI [0.013, 0.288]，Holm $p = 0.020$ |
| **预测误差代价 $L_{\text{prediction}}$** | C2 − C1 | +0.009 pp | 95% CI [−0.029, 0.041]，$p = 0.57$（不显著） |
| **价值捕获率 $R$** | $B_{\text{predicted}} / B_{\text{perfect}}$ | **0.944** | 受 $\Delta\lambda$ 84–86% 压 −0.10 冻结下界饱和机制影响，表明当前精度足以榨取该控制配置可用收益 |
| **安全性与推进跟踪** | 硬约束 / 母线电压 / 航速跟踪 | **非劣化（192/192 FEASIBLE）** | 全臂 $\min V_{\text{dc}} = 704.1\ \text{V}$（距 675 V 降额线裕量 ≥29 V，0 s 降额）；推进跟踪四臂逐样本完全一致 |

### 3.4 STM32N647 边缘全控制器部署与 soft-HIL 真闭环（Phase 3 & Phase 4-G）

在 **AlienTek ATK-STM32N647**（Cortex-M55 @ 600 MHz + Neural-ART NPU）上完成了两代实机闭环验证：

1. **Phase 3（Model D 谱系，`EMS01_CHIL_ECMS` & `EMS01_CHIL_ECMS_TCN64`）**：
   - 将 MLP-Q int8（26 KB）+ Conv1D 工况识别器 + G2 门控 + A-ECMS 部署上板，并在真闭环 soft-HIL 中实现带内节油 −2.25～−2.65 kg（≈0.68%～0.80%），零混杂移植代价 +0.375 kg，完成 TCN-f64（165.9k 参数）编译期换型与流式增量前向改造。
2. **Phase 4-G（Model E 全控制器最终交付，`EMS04_CHIL_FULLCTRL`）**：
   - **最终交付形态**：**CPUF32 + ThreadX + NOR XIP 自启动 + 板载 LCD 三区实时可视化**（镜像 4,947,368 B，RAM 0.68 MB / 34%）；INT8 NPU 形态因量化误差在 DP argmin 刀锋区引起决策漂移而被封存并保留为速度/精度对照面；
   - **三链闭环一致性**（A2 Host Float Keras vs B_HOST TFLite-FP32 vs B_BOARD STM32N647）：
     - **C3（S20 复合航次，541 拍）**：三链两两 **0 差异（100% 一致）**；
     - **C4（S02 顺水 / S08 阻力带 / S03 逆水，3 航次）**：全绿 **0 差异**；
     - **P3（formal 流驱动 4 航次，1,456 拍）**：仅 1 拍出现 0.35% q50 差异且未传出决策层（`P_gen_ref` 三链完全一致），G6 overall 4/4 PASS；
   - **实测时序预算（板内 CYCCNT 回绕安全实测）**：
     - **执行层（1 Hz）**：`EXEC_REFRESH` + ThreadX 端到端 **P50 = 7.5 ms / P95 = 8.5 ms**（1 Hz 达标）；
     - **决策层（10 s 节拍）**：REAT-T FP32 推理 **1.126 s**（INT8 NPU 对照 0.28–0.30 s）+ law=6 窗口 DP **5.23 s**（位级加速后）+ 执行层/PMS **3.9 ms** + UART 下行 **1.21 s** → 单拍墙钟 **p50 = 7.69 s / max = 7.75 s**（对 10 s 节拍占空约 77%，全链零超时）。

---

## 4. 仓库目录结构

本仓库每个一级子目录均维护有配套的 `README.md` 目录索引（遵循 [`AGENTS.md`](AGENTS.md) §20 规范）。

```text
hybrid-ship-ems/
├── README.md                          # 本文件：项目总览与 GitHub 入口文档
├── AGENTS.md                          # 项目级工程纪律、质量门禁、Git 与 AI/STM32 红线
├── 项目开发进展.md                      # 跨 Session 完整研发进展日志（倒序，含失败教训与答辩问答库）
├── .specs/                            # Spec-Driven Development 规格全集（brainstorm→requirements→design→tasks）
├── docs/                              # 项目文档、研究路线图、审计证据、研究总结报告与论文资料
│   ├── research_roadmap.md            #   Phase 0–3 研究流程文档（Model A–D + EMS01 soft-HIL）
│   ├── phase4_research_roadmap.md     #   Phase 4 系统重构路线图（A–F 工作包总规划）
│   ├── agent/                         #   领域规则（AI_MODELING.md / STM32N6_ARCHITECTURE.md）
│   ├── phase4/                        #   Phase 4 各工作包审计、契约、敏感性与云端训练协议
│   ├── reports/                       #   研究总结报告（.docx）、论文更新指引与可复现图表生成脚本
│   ├── reference/                     #   实船设备参数表、BSFC 概念图与厂商网页存档
│   ├── thesis/                        #   毕业论文写作启动包与权威材料索引
│   └── notes/                         #   阶段性交接文档、门控设计笔记与 MathWorks Bug Report
├── model/                             # Simulink 脚本驱动建模与 AI 训练工作区
│   ├── simulink/                      #   Model A / Model B 最小闭环验证与基础流水线
│   ├── simulink_modelC/               #   Model C 定时前馈 EMS 研究副本
│   ├── simulink_modelC_(oracle_ms)/   #   Model C Oracle 多步变体（冻结）
│   ├── simulink_modelD/               #   Model D 规则与 Phase 2 冻结工作区
│   ├── simulink_modelD_(EMS_NN_AECMS)/#   Phase 2.5：MLP-Q + Conv1D 工况门控 A-ECMS
│   └── simulink_modelE_(Phase4_Physics)/ # ★ Phase 4 主力：Model E 物理/PMS v2/Dataset v3/REAT-T/PPE
├── firmware/                          # STM32N647 嵌入式固件与质量门禁
│   ├── gate/                          #   固件提交门禁脚本 fw_gate.py
│   └── stm32n6/                       #   AlienTek 开发板资料与 SoftwarePackage
│       └── 04_SourceCode/SoftwarePackage/EMS_Projects/  # ★ 自有 EMS 固件工程（EMS01–EMS04）
├── softreg/                           # 独立 MATLAB 上位机演示与自检工作区（软著申报支撑）
└── tools/                             # 跨模块辅助工具与 Python 依赖锁定清单（venv_tf-requirements.txt / t432/）
```

> **本地不入库目录**（由 `.gitignore` / `.git/info/exclude` 管理）：`data/`（本地原始暂存数据）、`experiments/`（过程性临时实验与 RCA 沙箱）、`applications/`（独立子仓库：Python/tkinter 负荷预测评估桌面端，本地保留）、`HybridShip_ModelE_Share/`（本地精简模型分享包）、`.venv_tf/`（Python 虚拟环境）、`slprj/`、`*.slxc`、`build*/`、`*.elf`。

---

## 5. 模型与固件谱系

### Simulink 模型工作区谱系

| 工作区 | 阶段 | 物理 / 控制特征 | 预测模型 |
|---|---|---|---|
| [`model/simulink/`](model/simulink/README_Model.md) | Model A / B | 最小闭环 + 直流母线电气层 + S01–S10 工况 | MLP 负荷预测器（22 s 窗口，int8 13.7 KB） |
| [`model/simulink_modelC/`](model/simulink_modelC/README_Model.md) | Model C | 定时前馈 EMS（Peak + Time-to-Peak 调度） | 规则对照 / Oracle 多步上界 |
| [`model/simulink_modelD/`](model/simulink_modelD/README_Model.md) | Phase 1–2 | 直流母排 14 子系统，DP 上限与 ECMS 链（冻结） | 规则 / 单点预测基线 |
| [`model/simulink_modelD_(EMS_NN_AECMS)/`](model/simulink_modelD_%28EMS_NN_AECMS%29/README_Model.md) | Phase 2.5 | 400 航次内河数据 v2 + G2 失败模式门控 | **MLP-Q**（int8 26 KB，Winner）+ Conv1D 工况识别器；另含 TCN / N-BEATS 候选 |
| [`model/simulink_modelE_(Phase4_Physics)/`](model/simulink_modelE_%28Phase4_Physics%29/README_Model.md) | **Phase 4-A～G** | 500 t 浅水阻力、双机组独立启停、LFP 1RC+SOP、PMS v2 + Safety、流驱动 PlantStepE 变体 | **REAT-T**（1.01M 参数，30×10 s 多步 q10/q50/q90，五架构选模 Winner） |

### STM32N647 固件工程谱系（`EMS_Projects/`）

| 固件工程 | 阶段 | 定位与交付形态 |
|---|---|---|
| `EMS01_CHIL_ECMS` | Phase 3 | Model D 谱系全控制器（MLP-Q int8 NPU + Conv1D + G2 + A-ECMS）soft-HIL 真闭环基线 |
| `EMS01_CHIL_ECMS_TCN64` | Phase 3 | FR-511 编译期模型换型实证（TCN-f64 165.9k 参数 + 流式增量 REF 前向 + NPU 频率边界记录） |
| `EMS02_CHIL_REATT8_CPU` | Phase 4-G | REAT-T int8 全 CPU 板上预测服务（`CMD_REATT` UART 协议，预测器在环初版） |
| `EMS02_CHIL_REATT8_NPU` | Phase 4-G | REAT-T Neural-ART NPU 混合部署与量化敏感度诊断载体 |
| `EMS03_CHIL_REATT8_NPU2` | Phase 4-G | NPU 时延优化实验线（N1 迁 NPU 等优化，单窗推理优化至 0.30–0.59 s） |
| **`EMS04_CHIL_FULLCTRL`** | **Phase 4-G 终稿** | **Model E 全控制器上板最终交付**（REAT-T CPUF32 + law=6 DP + 执行层 + PMS v2 + Safety + ThreadX + NOR XIP + LCD 三区显示；C3/C4/P3 十门全 PASS） |

---

## 6. 环境配置与快速开始

### 前置依赖

- **MATLAB / Simulink**：R2026a（含 Simulink、Stateflow、Simulink Coder；模型脚本驱动重建与仿真）；
- **Python**：Python 3.12（TensorFlow / Keras / NumPy / SciPy / pandas / matplotlib，锁定清单见 [`tools/venv_tf-requirements.txt`](tools/venv_tf-requirements.txt)）；
- **嵌入式工具链（仅固件构建/烧录）**：ARM GNU Toolchain / STARM Clang、CMake、Ninja、STM32CubeProgrammer、ST Edge AI Core 4.0.1、AlienTek ATK-STM32N647 开发板。

### 6.1 重建 Python 虚拟环境

```bash
python3 -m venv .venv_tf
.venv_tf/bin/pip install --upgrade pip
.venv_tf/bin/pip install -r tools/venv_tf-requirements.txt
```

### 6.2 构建与运行 Model E 仿真及门禁（MATLAB）

```matlab
cd('model/simulink_modelE_(Phase4_Physics)')

% 1. 脚本驱动从零构建 Model E 主模型
eval(fileread('scripts/10_build_modelE.m'))

% 2. 运行 T-412 整体物理门禁（输出 results/gate_result.json）
eval(fileread('scripts/40_run_modelE_gate.m'))

% 3. 运行 B 包控制层门禁（PMS v2 + Safety，输出 results/gate_control_result.json）
eval(fileread('scripts/43_run_modelE_control_gate.m'))
```

### 6.3 启动上位机演示与数据完整性自检（`softreg/`）

```matlab
% 非 GUI 端到端自检（核验冻结语料 SHA-256、27 通道、J_FEC 折算与统计一致性）
run('softreg/ems_smoke_test.m')

% 启动 MATLAB 上位机 GUI（支持 48 航次×4 臂历史回放与现场仿真）
cd('softreg')
ems_app
```

### 6.4 固件质量门禁与板级一键演示

```bash
# 运行固件静态质量门禁（exit code = 0 为 PASS）
python3 firmware/gate/fw_gate.py \
  firmware/stm32n6/04_SourceCode/SoftwarePackage/EMS_Projects/EMS04_CHIL_FULLCTRL

# 连接已烧录 XIP 固件的 STM32N647 后，启动一键演示（详见 Demo/README.md）
# firmware/stm32n6/04_SourceCode/SoftwarePackage/EMS_Projects/EMS04_CHIL_FULLCTRL/Demo/start_demo.command
```

---

## 7. 工程纪律与可复现性

本项目全周期严格遵循 [`AGENTS.md`](AGENTS.md) 定义的科研与工程规范：

- **脚本驱动、拒绝黑箱**：所有正式 `.slx` 模型均由 `+model/build_model_*.m` 脚本从零生成，修改 `.slx` 后执行结构指纹检查；
- **机器可读质量门禁**：Simulink（`gate_result.json` / `gate_control_result.json`）、Predictor-v3（`FINAL_WINNER_EVIDENCE_PACKAGE.json`）、PPE（G1–G9 `EPOCH3_GENB_FORMAL_ACCEPTANCE.json`）与固件（`fw_gate.py` / 门 1–10）均以机器可读裁决为准；
- **预注册与防泄漏红线**：测试集与 OOD 严格密封不参与训练或选模；正式对照实验执行前冻结航次表、统计链与随机种子，全部关键产物带 SHA-256 校验链；
- **过程诚实性**：所有失败尝试、NO-GO 结论（如早期模型尝试、T-445 `GATE_VALIDITY_FAIL`、Attempt-A 回归封存、INT8 NPU 刀锋漂移与 1 Hz 决策层不可达归因）均如实存档于 [`项目开发进展.md`](项目开发进展.md) 与对应报告中，不隐藏失败实验。

---

## 8. 关键文档导航

| 文档 | 内容 |
|---|---|
| [`docs/research_roadmap.md`](docs/research_roadmap.md) | Phase 0–3 研究流程与逻辑链全景（Model A–D + EMS01 soft-HIL 真闭环） |
| [`docs/phase4_research_roadmap.md`](docs/phase4_research_roadmap.md) | Phase 4 系统优化重构路线图（A–F 工作包规划与裁决） |
| [`model/simulink_modelE_(Phase4_Physics)/results/ppe_practical/formal_epoch3_genB/_analysis/EPOCH3_GENB_EFFECT_REPORT.md`](model/simulink_modelE_%28Phase4_Physics%29/results/ppe_practical/formal_epoch3_genB/_analysis/EPOCH3_GENB_EFFECT_REPORT.md) | Phase 4-F 192 运行正式对照实验效果与安全性分析报告 |
| [`docs/reports/`](docs/reports/) | 阶段性研究总结报告（`.docx`）及全部可复现图表脚本 |
| [`docs/thesis/thesis_writing_kickoff.md`](docs/thesis/thesis_writing_kickoff.md) | 学位论文写作启动包与权威数字/图表索引 |
| [`firmware/stm32n6/04_SourceCode/SoftwarePackage/EMS_Projects/README.md`](firmware/stm32n6/04_SourceCode/SoftwarePackage/EMS_Projects/README.md) | STM32N647 EMS 固件工程总览与交付说明 |
| [`项目开发进展.md`](项目开发进展.md) | 跨 Session 研发日志与答辩候选问答库 |
| [`AGENTS.md`](AGENTS.md) | 仓库级工程规范、门禁与安全红线 |
