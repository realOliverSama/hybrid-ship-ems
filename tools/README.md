# tools/ — 项目辅助工具

> **入库策略**: 入库（工具脚本为源代码）。

存放跨模型/跨领域复用的辅助脚本与小工具（数据处理、批量操作、格式转换等）。
与特定模型强绑定的脚本应放在对应 `model/<模型>/scripts/` 内，不要放在这里。

## 内容清单

| 条目 | 类型 | 说明 |
|---|---|---|
| `venv_tf-requirements.txt` | 文件 | Python 训练/推理环境 `.venv_tf` 的依赖锁定清单（`pip freeze` 形式，TensorFlow 2.21 / Keras 3 / NumPy / SciPy / pandas / matplotlib 等）；重建环境：`python3 -m venv .venv_tf && .venv_tf/bin/pip install -r tools/venv_tf-requirements.txt`（2026-12-11 自仓库根迁入） |
| `t432/` | 目录 | Phase 4-D T-432 Stage B IID 数据集批量生成的 macOS 运维脚本（2026-12-11 自仓库根迁入）：`t432_iid_monitor.sh`（进度监视面板：pass1/pass2 任务数、已写 `.mat` 数、磁盘余量）、`t432_iid_watchdog.sh`（pass2 崩溃恢复看门狗：MATLAB 退出且无 DONE 判决时保留崩溃日志并重启，≤5 次；MATLAB 可执行文件经 `MATLAB_BIN` 环境变量注入，缺省取 `PATH` 中的 `matlab`）。T-432 已完成，脚本保留作复现与审计参考 |

## 维护规则

新增/移动/重命名/删除本目录内任何文件或文件夹，必须同步更新本 README（见 `AGENTS.md` §20）。
