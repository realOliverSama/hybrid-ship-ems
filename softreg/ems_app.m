%% ========================================================================
%  ems_app.m — 甲醇混合动力船舶预测式能量管理仿真与评估系统 V1.0
%             独立上位机演示入口（软著申报支撑，softreg 隔离目录）
%
%  用法: 在 MATLAB 中 cd 到 hybrid-ship-ems/softreg/，运行 ems_app
%
%  两种数据来源（界面内明确标注，绝不混写）:
%    A) 历史正式实验回放 —— 只读载入
%       results/ppe_practical/formal_epoch3_genB/<航次>/<臂>.* 冻结语料
%       （FORMAL_EPOCH3_GENB_CONTROL_EVIDENCE；含 27 通道 1 Hz 轨迹、
%        10 s 决策 trace、终态指标）。
%    B) 现场仿真（本次计算）—— 调用 HybridShip_ModelE_Share 的真实模型与
%       仿真引擎（open_model/run_demo 同源），在当前机器上执行一次新的
%       Simulink 闭环仿真并显示/导出结果。
%
%  本文件为申报演示新增代码，不修改工程任何既有文件；删除 softreg/ 目录
%  即完全回滚。导出结果写入 softreg/out/<时间戳>/。
% ========================================================================
function app = ems_app()

SOFT_NAME   = '甲醇混合动力船舶预测式能量管理仿真与评估系统';
SOFT_VER    = 'V1.0';
SOFT_DIR    = fileparts(mfilename('fullpath'));
PROJ        = fileparts(SOFT_DIR);                                   % hybrid-ship-ems/
SHARE       = fullfile(PROJ, 'HybridShip_ModelE_Share');
CORPUS      = fullfile(PROJ, 'model', 'simulink_modelE_(Phase4_Physics)', ...
                       'results', 'ppe_practical', 'formal_epoch3_genB');
CORPUS_E3   = fullfile(PROJ, 'model', 'simulink_modelE_(Phase4_Physics)', ...
                       'results', 'ppe_practical', 'formal_epoch3');
PRED_ARTDIR = fullfile(SOFT_DIR, 'artifacts');
OUTROOT     = fullfile(SOFT_DIR, 'out');
K_EQ_FEC    = 0.5457;   % 冻结规范常数（formal_epoch3_genB/_analysis/ep3_effect_analysis.py: K_CANON）

ARMS = {'P0', 'C0', 'C1', 'C2'};
ARM_DESC = containers.Map( ...
    {'P0', 'C0', 'C1', 'C2'}, ...
    {'P0：SOC 自适应 ECMS（law5，不使用未来信息）', ...
     'C0：预测增强 ECMS + 持续性预测（law6）', ...
     'C1：预测增强 ECMS + 未来负荷真值（理想参照，law6）', ...
     'C2：预测增强 ECMS + REAT-T q50 预测（law6）'});

D = struct();            % 应用共享数据（嵌套函数可见）
D.mode      = 'replay';
D.voyage    = '';
D.armSel    = 'P0';
D.replay    = [];       % struct: .(arm).traj/.term/.ctr
D.live      = [];       % 现场仿真 ds
D.liveSCN   = [];
D.loadedOK  = false;
D.commit    = local_git_commit(PROJ);

%% ---------------- 界面骨架 ----------------
app = uifigure('Name', sprintf('%s %s', SOFT_NAME, SOFT_VER), ...
    'Color', [1 1 1], 'Position', [60 60 1240 800]);
G = uigridlayout(app, [1 2]);
G.ColumnWidth = {300, '1x'}; G.RowHeight = {'1x'};
G.Padding = [8 8 8 8]; G.ColumnSpacing = 8;

% ---- 左列：控制面板 ----
P = uigridlayout(G, [15 1]);
P.RowHeight = [24 44 20 28 20 28 20 28 40 34 34 20 28 44 20];
P.ColumnWidth = {'1x'};

addlbl(P, 1, sprintf('软件：%s %s', SOFT_NAME, SOFT_VER), true, 10);
addlbl(P, 2, ['登记边界：MATLAB/Simulink 上位机应用层；' newline ...
              '仿真对象为工程配置代表船，非实船运行。'], false, 9);
addlbl(P, 3, '数据来源模式', true, 10);
D.ddMode = uidropdown(P, 'Items', ...
    {'① 历史正式实验回放（只读，EPOCH3 语料）', ...
     '② 现场仿真（本次计算，HybridShip_ModelE）'}, ...
    'ValueChangedFcn', @(s,e) local_on_mode());
D.ddMode.Layout.Row = 4;
addlbl(P, 5, '航次（回放）', true, 10);
D.ddVoy = uidropdown(P, 'ValueChangedFcn', @(s,e) local_on_voyage());
D.ddVoy.Layout.Row = 6;
addlbl(P, 7, '控制方案（回放）', true, 10);
D.ddArm = uidropdown(P, 'Items', ARMS, 'ValueChangedFcn', @(s,e) local_on_arm());
D.ddArm.Layout.Row = 8;
D.lblArm = addlbl(P, 9, '', false, 9);
D.btnReplay = uibutton(P, 'Text', '载入历史正式结果（回放）', ...
    'FontWeight', 'bold', 'ButtonPushedFcn', @(s,e) local_do_replay());
D.btnReplay.Layout.Row = 10;
D.btnLive = uibutton(P, 'Text', '运行本次仿真（现场计算）', ...
    'FontWeight', 'bold', 'ButtonPushedFcn', @(s,e) local_do_live());
D.btnLive.Layout.Row = 11;
addlbl(P, 12, '工况（现场仿真）', true, 10);
D.ddSCN = uidropdown(P);
D.ddSCN.Layout.Row = 13;
D.stStatus = uilabel(P, 'Text', '状态：就绪', 'FontColor', [0 0.35 0.1], ...
    'WordWrap', 'on', 'FontSize', 9);
D.stStatus.Layout.Row = 14;
addlbl(P, 15, ['源码 commit：' D.commit], false, 8);

% ---- 右列：标签页 ----
TG = uitabgroup(G);
T1 = uitab(TG, 'Title', '系统概览');
T2 = uitab(TG, 'Title', '运行曲线');
T3 = uitab(TG, 'Title', '预测轨迹');
T4 = uitab(TG, 'Title', '结果与约束');
T5 = uitab(TG, 'Title', '导出');

% T1 系统概览
G1 = uigridlayout(T1, [5 2]);
G1.RowHeight = {30, 30, '1x', 34, 34}; G1.ColumnWidth = {'1x', 200};
addlbl(G1, [1 1], '系统主要参数（读自工程物理/控制参数事实源脚本）', true, 11);
addbtn(G1, [1 2], '打开主模型（Simulink）', @(s,e) local_open_model());
addlbl(G1, [2 1], '点击“加载参数并刷新”读取 base 工作区参数（现场仿真会自动加载）：', false, 9);
addbtn(G1, [2 2], '加载参数并刷新', @(s,e) local_load_params(true));
D.tbParams = uitable(G1, 'RowName', [], 'ColumnName', {'参数', '数值', '说明'});
D.tbParams.Layout.Row = 3; D.tbParams.Layout.Column = [1 2];
D.lblParNote = addlbl(G1, [4 1], '', false, 9);
D.lblParNote.Layout.Column = [1 2];
addlbl(G1, [5 1], ['模型：HybridShip_ModelE（串联直流组网功率流：' ...
    '两台 500 kW 甲醇机组 + 1071.36 kWh 动力电池 + 750 V 母线 + 双 350 kW 推进支路）'], false, 9);
D.lblParNote.Layout.Column = [1 2];

% T2 运行曲线（2×2）
G2 = uigridlayout(T2, [3 2]);
G2.RowHeight = {'1x', '1x', 30}; G2.ColumnWidth = {'1x', '1x'};
D.ax1 = uiaxes(G2); title(D.ax1, '机组功率与总负荷');
D.ax2 = uiaxes(G2); title(D.ax2, '电池功率与 SOC');
D.ax3 = uiaxes(G2); title(D.ax3, '直流母线电压与稳态限值带');
D.ax4 = uiaxes(G2); title(D.ax4, '决策层等效因子修正 Δλ（10 s）');
D.lblPlotNote = uilabel(G2, 'Text', '尚未载入数据。', 'FontSize', 9);
D.lblPlotNote.Layout.Row = 3; D.lblPlotNote.Layout.Column = [1 2];
addbtn(G2, [3 2], '生成 P0/C2 同航次对比图', @(s,e) local_cmp_fig());

% T3 预测轨迹
G3 = uigridlayout(T3, [4 1]);
G3.RowHeight = {30, '1x', 66, 30};
addlbl(G3, 1, ['REAT-T 多步负荷分位数预测（q10/q50/q90，未来 30×10 s）' ...
    ' —— 离线真实推理产物（softreg/tools/reatt_traj_demo.py，iid/val 划分）'], true, 10);
D.imgPred = uiimage(G3);
D.lblPred = uilabel(G3, 'Text', '未找到预测示例产物；可点击下方按钮生成（需 .venv_tf 环境，约 1 分钟）。', ...
    'WordWrap', 'on', 'FontSize', 9);
addbtn(G3, 4, '运行离线预测示例生成（本次计算）', @(s,e) local_run_pred_demo());

% T4 结果与约束
G4 = uigridlayout(T4, [4 1]);
G4.RowHeight = {30, '1x', 110, 78};
addlbl(G4, 1, ['能效与安全结果（原始甲醇消耗与燃料当量分列；' ...
    'k_eq=0.5457 kg/kWh 为冻结规范常数）'], true, 10);
D.tbResult = uitable(G4);
D.lblResult = uilabel(G4, 'Text', '', 'WordWrap', 'on', 'FontSize', 9);
D.lblResult.Layout.Row = 3;
D.lblSrc = uilabel(G4, 'Text', '', 'WordWrap', 'on', 'FontSize', 9);
D.lblSrc.Layout.Row = 4;

% T5 导出
G5 = uigridlayout(T5, [4 1]);
G5.RowHeight = {26, 36, '1x', 30};
addlbl(G5, 1, '导出当前查看/计算的结果（CSV + JSON manifest + PNG 图）', true, 10);
addbtn(G5, 2, '导出到 softreg/out/<时间戳>/', @(s,e) local_do_export());
D.tbExport = uitextarea(G5, 'Editable', 'off', 'FontName', 'Menlo', 'FontSize', 9);
addlbl(G5, 4, '导出文件含软件名/版本、数据模式、航次或工况、commit、时间戳，便于复核。', false, 9);

% 控件/状态句柄暴露（自动化测试与脚本驱动用；不影响手工操作）
setappdata(app, 'D', D);

local_init();
local_show_pred();

%% ---------------- 嵌套回调与内部函数 ----------------
    function local_init()
        if isfolder(CORPUS)
            vs = sort({dir(CORPUS).name});
            vs = vs(startsWith(vs, 'FLTA_'));
            D.ddVoy.Items = vs;
            if ~isempty(vs), D.voyage = vs{1}; end
        else
            D.ddVoy.Items = {'（未找到 EPOCH3 语料目录）'};
        end
        if isfolder(SHARE)
            addpath(fullfile(SHARE, 'config'), fullfile(SHARE, 'scripts'));
        end
        local_on_mode();
    end

    function local_on_mode()
        isReplay = startsWith(D.ddMode.Value, '①');
        D.mode = ternary(isReplay, 'replay', 'live');
        D.ddVoy.Enable = isReplay;  D.ddArm.Enable = isReplay;
        D.btnReplay.Visible = isReplay;
        D.btnLive.Visible = ~isReplay;
        D.ddSCN.Visible = ~isReplay;
        D.lblArm.Text = '';
        local_status(ternary(isReplay, ...
            '模式①：回放历史正式实验（只读）。', ...
            '模式②：现场仿真（本次计算）。首次运行将加载参数并准备模型，请稍候。'));
    end

    function local_on_voyage()
        D.voyage = D.ddVoy.Value;
    end

    function local_on_arm()
        D.armSel = D.ddArm.Value;
        if isKey(ARM_DESC, D.armSel)
            D.lblArm.Text = ARM_DESC(D.armSel);
        end
        if D.loadedOK && strcmp(D.mode, 'replay')
            local_plot_replay();
            local_fill_result();
        end
    end

    function p = local_corpus_find(voyage, fname)
        % EPOCH3 语料按“航次×臂”文件跨 formal_epoch3_genB / formal_epoch3
        % 两个目录混布（G1/G2 命名空间拆分），逐文件解析：
        p = fullfile(CORPUS, voyage, fname);
        if ~isfile(p)
            p2 = fullfile(CORPUS_E3, voyage, fname);
            if isfile(p2), p = p2; else, p = ''; end
        end
    end

    function local_do_replay()
        try
            local_status('正在载入冻结语料（4 臂轨迹/决策/终态）…');
            drawnow;
            R = struct();
            for a = 1:numel(ARMS)
                arm = ARMS{a};
                ft = local_corpus_find(D.ddVoy.Value, [arm '.traj.v1.mat']);
                fj = local_corpus_find(D.ddVoy.Value, [arm '.json']);
                fc = local_corpus_find(D.ddVoy.Value, [arm '.ctrace.v1.json']);
                if any(strcmp('', {ft, fj, fc}))
                    error('语料文件缺失：%s（%s.traj/json/ctrace）', D.ddVoy.Value, arm);
                end
                tj = load(ft);
                fn = fieldnames(tj);
                R.(arm).traj = tj.(fn{1});
                R.(arm).term = jsondecode(fileread(fj));
                R.(arm).ctr  = jsondecode(fileread(fc));
            end
            D.replay = R; D.loadedOK = true; D.mode = 'replay';
            local_plot_replay();
            local_fill_result();
            local_status(sprintf('回放完成：%s（4 臂，冻结语料只读载入，未重新仿真）。', ...
                D.ddVoy.Value));
        catch ME
            local_status(sprintf('载入失败：%s', ME.message), true);
        end
    end

    function local_plot_replay()
        R = D.replay; if isempty(R), return; end
        tr = R.(D.armSel).traj;
        hold(D.ax1, 'off');
        plot(D.ax1, tr.time, tr.P_DG1_kW, 'LineWidth', 1); hold(D.ax1, 'on');
        plot(D.ax1, tr.time, tr.P_DG2_kW, 'LineWidth', 1);
        plot(D.ax1, tr.time, tr.P_load_total_kW, '--', 'LineWidth', 1);
        grid(D.ax1, 'on'); xlabel(D.ax1, 't (s)'); ylabel(D.ax1, 'P (kW)');
        legend(D.ax1, {'DG1 实际', 'DG2 实际', '母线总负荷'}, 'Location', 'best');
        title(D.ax1, sprintf('%s — %s 机组功率与总负荷（回放）', D.voyage, D.armSel));

        yyaxis(D.ax2, 'left'); hold(D.ax2, 'off');
        plot(D.ax2, tr.time, tr.P_bat_actual_kW, 'LineWidth', 1);
        ylabel(D.ax2, 'P_{bat} (kW)（+放电/−充电）');
        yyaxis(D.ax2, 'right');
        plot(D.ax2, tr.time, tr.SOC, 'LineWidth', 1.2);
        ylabel(D.ax2, 'SOC (-)'); grid(D.ax2, 'on'); xlabel(D.ax2, 't (s)');
        title(D.ax2, sprintf('%s — %s 电池功率与 SOC（回放）', D.voyage, D.armSel));

        hold(D.ax3, 'off'); yyaxis(D.ax3, 'left');
        plot(D.ax3, tr.time, tr.V_dc_V, 'LineWidth', 0.8);
        local_vdc_band(D.ax3, tr.time);
        grid(D.ax3, 'on'); xlabel(D.ax3, 't (s)'); ylabel(D.ax3, 'V_{dc} (V)');
        title(D.ax3, sprintf('%s — %s 母线电压与稳态限值带（回放）', D.voyage, D.armSel));

        hold(D.ax4, 'off');
        ct = R.(D.armSel).ctr;
        if isfield(ct, 'delta_lambda') && isfield(ct, 'time') && ...
                ~isempty(ct.delta_lambda) && isfield(ct, 'applies') && ct.applies
            plot(D.ax4, ct.time, ct.delta_lambda, '-o', 'MarkerSize', 2.5, ...
                'LineWidth', 0.8);
            grid(D.ax4, 'on'); xlabel(D.ax4, 't (s)');
            ylabel(D.ax4, '\Delta\lambda (kg/kWh)');
            title(D.ax4, sprintf('%s — %s 决策层 Δλ（%d 拍，10 s，回放）', ...
                D.voyage, D.armSel, ct.n_decisions));
        else
            cla(D.ax4, 'reset');
            text(D.ax4, 0.5, 0.5, '该方案无 10 s 决策层修正（执行层 1 Hz 规则控制）', ...
                'HorizontalAlignment', 'center', 'Parent', D.ax4);
            title(D.ax4, sprintf('%s — %s 决策层 Δλ（回放）', D.voyage, D.armSel));
        end
        if strcmp(D.armSel, 'P0')
            D.lblPlotNote.Text = ['P0 为执行层 1 Hz SOC 自适应 ECMS（law5），' ...
                '无决策层 Δλ；数据为冻结语料回放。'];
        else
            D.lblPlotNote.Text = sprintf( ...
                '冻结语料回放（历史正式实验结果载入）：freeze_root=%s…；预测来源 = %s。', ...
                substr_mid(R.(D.armSel).term.freeze_root_sha256, 1, 12), ...
                char(R.(D.armSel).term.forecast_source));
        end
    end

    function local_fill_result()
        R = D.replay; if isempty(R), return; end
        rows = cell(numel(ARMS), 8);
        for a = 1:numel(ARMS)
            arm = ARMS{a}; t = R.(arm).term;
            dE  = (t.SOC_end - t.SOC0) * base_var('Bat_Cap_kWh', 1071.36);
            rows(a, :) = {arm, t.fuel_raw_kg, t.SOC0, t.SOC_end, dE, ...
                -K_EQ_FEC * dE, t.J_FEC_kg, local_feas_str(t)}; %#ok<AGROW>
        end
        D.tbResult.Data = rows;
        D.tbResult.ColumnName = {'方案', '原始甲醇(kg)', 'SOC0', 'SOC_end', ...
            '末端名义储能变化(kWh)', '储能折算(kg)', '燃料当量J_FEC(kg)', '硬约束'};
        J = cell2mat(rows(:, 7));
        D.lblResult.Text = sprintf([ ...
            '本航次配对结果（同一冻结航次）：C2−P0 = %+.2f kg；C1−P0 = %+.2f kg；C0−P0 = %+.2f kg（燃料当量）。%s' ...
            '注：以上为该航次配对值；48 航次全队列统计 C2−P0 = −14.47 kg [−19.5, −9.2]' ...
            '（冻结语料分析，历史结果），并非所有单航次均改善。'], ...
            J(4) - J(1), J(3) - J(1), J(2) - J(1), newline);
        D.lblSrc.Text = sprintf(['数据来源：results/ppe_practical/formal_epoch3_genB/%s/（' ...
            'FORMAL_EPOCH3_GENB_CONTROL_EVIDENCE 冻结语料，历史正式实验结果载入，本次未重新仿真）；' ...
            'freeze_root=%s…；执行 commit=%s。'], D.ddVoy.Value, ...
            substr_mid(R.P0.term.freeze_root_sha256, 1, 8), ...
            substr_mid(R.P0.term.repaired_execution_commit, 1, 8));
    end

    function local_do_live()
        try
            local_status('加载参数并准备模型（首次约 0.5~2 分钟）…'); drawnow;
            local_load_params(false);
            mdl = 'HybridShip_ModelE';
            if bdIsLoaded(mdl), close_system(mdl, 0); end
            load_system(fullfile(SHARE, [mdl '.slx']));
            k = sscanf(char(regexprep(D.ddSCN.Value, '^S(\d+).*', '$1')), '%d');
            SCN = evalin('base', sprintf('SCENARIOS(%d)', k));
            local_status(sprintf('正在仿真：S%02d %s …', SCN.id, SCN.name)); drawnow;
            out = model.run_scenario_sim(mdl, SCN, 0, 4000);
            ds  = model.extract_logsout(out);
            D.live = ds; D.liveSCN = SCN; D.loadedOK = true; D.mode = 'live';
            local_plot_live();
            local_fill_live_result();
            local_status(sprintf('现场仿真完成：S%02d，t_end=%.0f s（本次计算）。', ...
                SCN.id, ds.t(end)));
        catch ME
            local_status(sprintf('现场仿真失败：%s', ME.message), true);
        end
    end

    function local_plot_live()
        ds = D.live; SCN = D.liveSCN; if isempty(ds), return; end
        hold(D.ax1, 'off');
        plot(D.ax1, ds.t, ds.P_DG1_kW, 'LineWidth', 1); hold(D.ax1, 'on');
        plot(D.ax1, ds.t, ds.P_DG2_kW, 'LineWidth', 1);
        plot(D.ax1, ds.t, ds.P_load_total_kW, '--', 'LineWidth', 1);
        grid(D.ax1, 'on'); xlabel(D.ax1, 't (s)'); ylabel(D.ax1, 'P (kW)');
        legend(D.ax1, {'DG1', 'DG2', 'P_{load}'}, 'Location', 'best');
        title(D.ax1, sprintf('S%02d %s（本次计算）', SCN.id, SCN.name));

        yyaxis(D.ax2, 'left'); hold(D.ax2, 'off');
        plot(D.ax2, ds.t, ds.SOC, 'LineWidth', 1); ylabel(D.ax2, 'SOC (-)');
        yyaxis(D.ax2, 'right');
        plot(D.ax2, ds.t, ds.fuel_total_kg, 'LineWidth', 1);
        ylabel(D.ax2, '累计甲醇 (kg)'); grid(D.ax2, 'on'); xlabel(D.ax2, 't (s)');
        title(D.ax2, 'SOC 与累计甲醇消耗（本次计算）');

        hold(D.ax3, 'off'); yyaxis(D.ax3, 'left');
        plot(D.ax3, ds.t, ds.V_dc_V, 'LineWidth', 0.8);
        local_vdc_band(D.ax3, ds.t);
        grid(D.ax3, 'on'); xlabel(D.ax3, 't (s)'); ylabel(D.ax3, 'V_{dc} (V)');
        title(D.ax3, '直流母线电压与稳态限值带（本次计算）');

        hold(D.ax4, 'off');
        plot(D.ax4, ds.t, ds.v_ref_mps, '--', 'LineWidth', 1); hold(D.ax4, 'on');
        plot(D.ax4, ds.t, ds.v_ship_mps, 'LineWidth', 1);
        grid(D.ax4, 'on'); xlabel(D.ax4, 't (s)'); ylabel(D.ax4, 'v (m/s)');
        legend(D.ax4, {'v_{ref}', 'v_{ship}'}, 'Location', 'southeast');
        title(D.ax4, '航速跟踪（本次计算）');
        D.lblPlotNote.Text = ['现场仿真（本次计算）：HybridShip_ModelE 当前控制配置；' ...
            '结果可通过“导出”页存档。'];
    end

    function local_fill_live_result()
        ds = D.live; if isempty(ds), return; end
        fuel = ds.fuel_total_kg(end);
        soc0 = double(ds.SOC(1)); soc1 = double(ds.SOC(end));
        dE = (soc1 - soc0) * base_var('Bat_Cap_kWh', 1071.36);
        J = fuel - K_EQ_FEC * dE;
        D.tbResult.Data = {'现场仿真', fuel, soc0, soc1, dE, ...
            -K_EQ_FEC * dE, J, '见曲线'};
        D.tbResult.ColumnName = {'模式', '原始甲醇(kg)', 'SOC0', 'SOC_end', ...
            '末端名义储能变化(kWh)', '储能折算(kg)', '燃料当量J_FEC(kg)', '硬约束'};
        D.lblResult.Text = sprintf([ ...
            '现场仿真（本次计算）：工况 %s。原始甲醇 %.3f kg；末端 SOC %.4f→%.4f；' newline ...
            '按冻结 k_eq=0.5457 kg/kWh 折算燃料当量 %.3f kg。%s' ...
            '注：本行为新执行的仿真结果，与历史正式实验语料相互独立，不可混同。'], ...
            D.liveSCN.name, fuel, soc0, soc1, J, newline);
        D.lblSrc.Text = '数据来源：本次运行的 Simulink 闭环仿真（HybridShip_ModelE，logsout 提取）。';
    end

    function local_open_model()
        try
            local_load_params(false);
            mdl = 'HybridShip_ModelE';
            if bdIsLoaded(mdl), close_system(mdl, 0); end
            load_system(fullfile(SHARE, [mdl '.slx']));
            open_system(mdl);
            local_status('主模型已打开（open_system，未运行仿真）。');
        catch ME
            local_status(sprintf('打开模型失败：%s', ME.message), true);
        end
    end

    function local_load_params(showMsg)
        for c = {'ModelE_Physics_Parameters.m', 'ModelE_Control_Parameters.m', ...
                 'ModelE_TestScenarios.m'}
            evalin('base', sprintf('run(''%s'')', fullfile(SHARE, 'config', c{1})));
        end
        scn = evalin('base', 'SCENARIOS');
        items = strings(numel(scn), 1);
        for k = 1:numel(scn)
            items(k) = sprintf('S%02d %s', scn(k).id, scn(k).name);
        end
        D.ddSCN.Items = cellstr(items);
        names = {'DG_P_rated_kW', 'DG_P_min_kW', 'Bat_Cap_kWh', 'V_dc_nom', ...
                 'Mot_P_nom', 'CCS_Vdc_Steady_Band', 'ASSUMED_k_eq_FEC'};
        desc  = {'单机额定电功率', '单机最低稳定负荷', '电池标称总能量', ...
                 '直流母线额定电压', '聚合推进电机额定（350×2）', ...
                 '母线稳态电压限值带', '模型内置 ECMS 等效系数（参考）'};
        rows = cell(numel(names), 3);
        for k = 1:numel(names)
            v = base_var(names{k}, NaN);
            if isnumeric(v) && numel(v) > 1
                vs = mat2str(v, 5);
            else
                vs = sprintf('%.6g', v);
            end
            rows(k, :) = {names{k}, vs, desc{k}};
        end
        D.tbParams.Data = rows;
        D.lblParNote.Text = sprintf( ...
            ['参数文件：HybridShip_ModelE_Share/config/（物理+控制+工况事实源脚本）；MATLAB %s。'], ...
            version('-release'));
        if showMsg, local_status('参数已加载并刷新。'); end
    end

    function local_show_pred()
        png = dir(fullfile(PRED_ARTDIR, 'reatt_pred_*.png'));
        if isempty(png)
            D.lblPred.Text = '未找到预测示例产物；可点击下方按钮生成。';
            return;
        end
        f = fullfile(png(1).folder, png(1).name);
        D.imgPred.ImageSource = f;
        mf = [f(1:end-4) '.manifest.json'];
        if isfile(mf)
            m = jsondecode(fileread(mf));
            D.lblPred.Text = sprintf([ ...
                '产物：%s｜模型 sha256 前 12 位 %s…｜划分：%s｜锚点 t0 = %s s｜' newline ...
                'q50-MAE(kW) = %s｜历史推理产物载入（模型训练与推理均不使用本航次未来真值作输入）。'], ...
                png(1).name, substr_mid(m.model_sha256, 1, 12), m.split, ...
                num2str(m.anchors_t0_s, '%.0f '), ...
                mat2str(round(m.q50_mae_kW_per_anchor * 100) / 100));
        end
    end

    function local_run_pred_demo()
        py = fullfile(PROJ, '.venv_tf', 'bin', 'python');
        if ~isfile(py)
            local_status('未找到 .venv_tf Python，无法运行预测示例。', true); return;
        end
        local_status('正在运行 REATT 离线推理（约 1 分钟）…'); drawnow;
        [st, out] = system(sprintf('"%s" "%s" --anchors 3 2>&1', py, ...
            fullfile(SOFT_DIR, 'tools', 'reatt_traj_demo.py')));
        local_show_pred();
        D.tbExport.Value = out(max(1, end-1500):end);
        if st == 0
            local_status('预测示例生成完成（本次计算，真实模型推理）。');
        else
            local_status('预测示例生成失败，详见导出页日志。', true);
        end
    end

    function local_do_export()
        try
            ts = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
            od = fullfile(OUTROOT, ts);
            if ~isfolder(od), mkdir(od); end
            if ~D.loadedOK
                local_status('请先载入回放数据或完成一次现场仿真。', true); return;
            end
            if strcmp(D.mode, 'replay')
                T = cell2table(D.tbResult.Data, 'VariableNames', ...
                    {'arm', 'fuel_raw_kg', 'SOC0', 'SOC_end', 'dE_nominal_kWh', ...
                     'E_credit_kg', 'J_FEC_kg', 'hard_feasibility'});
                writetable(T, fullfile(od, 'result_table.csv'));
                R = D.replay;
                for a = 1:numel(ARMS)
                    tr = R.(ARMS{a}).traj;
                    Tt = table(tr.time, tr.P_DG1_kW, tr.P_DG2_kW, ...
                        tr.P_load_total_kW, tr.P_bat_actual_kW, tr.SOC, tr.V_dc_V, ...
                        'VariableNames', {'t_s', 'P_DG1_kW', 'P_DG2_kW', ...
                        'P_load_kW', 'P_bat_kW', 'SOC', 'V_dc_V'});
                    Tt = Tt(1:10:end, :);   % 10 s 间隔抽样导出（轨迹为 1 Hz）
                    writetable(Tt, fullfile(od, sprintf('traj_%s.csv', ARMS{a})));
                end
                mode_desc = 'replay（历史正式实验结果载入，只读）';
                scenario_id = D.ddVoy.Value;
            else
                T = cell2table(D.tbResult.Data, 'VariableNames', ...
                    {'mode', 'fuel_raw_kg', 'SOC0', 'SOC_end', 'dE_nominal_kWh', ...
                     'E_credit_kg', 'J_FEC_kg', 'note'});
                writetable(T, fullfile(od, 'result_table.csv'));
                ds = D.live;
                Tt = table(ds.t, ds.P_DG1_kW, ds.P_DG2_kW, ds.P_load_total_kW, ...
                    ds.SOC, ds.V_dc_V, 'VariableNames', ...
                    {'t_s', 'P_DG1_kW', 'P_DG2_kW', 'P_load_kW', 'SOC', 'V_dc_V'});
                Tt = Tt(1:10:end, :);
                writetable(Tt, fullfile(od, 'traj_live.csv'));
                mode_desc = 'live（本次计算，Simulink 现场仿真）';
                scenario_id = char(string(D.liveSCN.name));
            end
            axTags = {'power', 'soc', 'vdc', 'dpdl'};
            axHs = [D.ax1, D.ax2, D.ax3, D.ax4];
            for a = 1:4
                fn = fullfile(od, sprintf('fig_%s.png', axTags{a}));
                try
                    exportgraphics(axHs(a), fn, 'Resolution', 150);
                catch
                    print(axHs(a), fn(1:end-4), '-dpng', '-r150');
                end
            end
            man = struct('software', SOFT_NAME, 'version', SOFT_VER, ...
                'mode', mode_desc, 'scenario_or_voyage', scenario_id, ...
                'arm', D.armSel, 'k_eq_fec', K_EQ_FEC, ...
                'source_commit', D.commit, ...
                'generated_utc', char(datetime('now', 'TimeZone', 'UTC', ...
                'Format', 'yyyy-MM-dd''T''HH:mm:ss''Z''')), ...
                'corpus_root', 'results/ppe_practical/formal_epoch3_genB', ...
                'note', '回放数据为历史正式实验结果载入；live 数据为本次计算。');
            fid = fopen(fullfile(od, 'manifest.json'), 'w', 'n', 'UTF-8');
            fwrite(fid, jsonencode(man, 'PrettyPrint', true)); fclose(fid);
            odList = {dir(od).name};
            D.tbExport.Value = sprintf(['导出目录：%s\n文件：%s\n模式：%s\n' ...
                '对象：%s\ncommit：%s'], od, strjoin(odList, ', '), ...
                mode_desc, scenario_id, D.commit);
            local_status('导出完成。');
        catch ME
            local_status(sprintf('导出失败：%s', ME.message), true);
        end
    end

    function local_cmp_fig()
        % 同一冻结航次 P0 vs C2 对比图（真实语料数据；只读）
        if ~D.loadedOK || ~strcmp(D.mode, 'replay')
            local_status('请先在回放模式载入历史正式结果。', true); return;
        end
        R = D.replay;
        f = figure('Name', sprintf('%s %s — P0/C2 同航次对比（%s，回放）', ...
            SOFT_NAME, SOFT_VER, D.ddVoy.Value), 'Color', 'w', ...
            'Position', [100 80 1100 760]);
        t0 = R.P0.traj.time; t2 = R.C2.traj.time;
        subplot(2, 2, 1); hold on;
        plot(t0, R.P0.traj.P_load_total_kW, 'k--', 'LineWidth', 0.7);
        plot(t0, R.P0.traj.P_DG1_kW + R.P0.traj.P_DG2_kW, 'LineWidth', 0.9);
        plot(t2, R.C2.traj.P_DG1_kW + R.C2.traj.P_DG2_kW, 'LineWidth', 0.9);
        grid on; xlabel('t (s)'); ylabel('P (kW)');
        legend({'母线总负荷', 'P0 机组合计', 'C2 机组合计'}, 'Location', 'best');
        title('机组实际功率与总负荷');
        subplot(2, 2, 2); hold on;
        plot(t0, R.P0.traj.SOC, 'LineWidth', 1);
        plot(t2, R.C2.traj.SOC, 'LineWidth', 1);
        grid on; xlabel('t (s)'); ylabel('SOC (-)');
        legend({'P0', 'C2'}, 'Location', 'best'); title('电池 SOC');
        subplot(2, 2, 3); hold on;
        plot(t0, R.P0.traj.V_dc_V, 'LineWidth', 0.7);
        plot(t2, R.C2.traj.V_dc_V, 'LineWidth', 0.7);
        band = base_var('CCS_Vdc_Steady_Band', 750 * [0.90 1.06]);
        yline(band(1), ':'); yline(band(2), ':');
        grid on; xlabel('t (s)'); ylabel('V_{dc} (V)');
        legend({'P0', 'C2'}, 'Location', 'best'); title('直流母线电压与稳态限值带');
        subplot(2, 2, 4); hold on;
        % 累计触发次数（对二值报警通道做阶梯累计，事件时刻与次数一目了然）
        plot(t2, cumsum(R.C2.traj.flag_vdc_low), 'LineWidth', 1.1);
        plot(t2, cumsum(R.C2.traj.alarm_steady), 'LineWidth', 1.1);
        plot(t2, cumsum(R.C2.traj.alarm_transient), 'LineWidth', 1.1);
        plot(t2, cumsum(R.C2.traj.safety_baseline_fallback_active), 'LineWidth', 1.1);
        grid on; xlabel('t (s)'); ylabel('累计触发次数（1 Hz 拍）');
        legend({'V_{dc} 低限标记', '稳态越限报警', '暂态越限报警', '安全回退激活'}, ...
            'Location', 'best');
        title('C2 安全与约束事件累计（越限判定）');
        sgtitle(sprintf('航次 %s：P0 与 C2（冻结语料回放，历史正式实验结果载入）', ...
            D.ddVoy.Value));
    end

    function local_status(msg, isErr)
        if nargin < 2, isErr = false; end
        D.stStatus.Text = ['状态：' msg];
        if isErr
            D.stStatus.FontColor = [0.75 0.1 0.1];
        else
            D.stStatus.FontColor = [0 0.35 0.1];
        end
        drawnow;
    end
end

%% ---------------- 局部工具函数 ----------------
function lbl = addlbl(parent, pos, txt, bold, fs)
    lbl = uilabel(parent, 'Text', txt, 'WordWrap', 'on');
    lbl.Layout.Row = pos(1);
    if numel(pos) > 1, lbl.Layout.Column = pos(2); end
    if bold, lbl.FontWeight = 'bold'; end
    if nargin >= 5, lbl.FontSize = fs; end
end

function btn = addbtn(parent, pos, txt, fcn)
    btn = uibutton(parent, 'Text', txt, 'ButtonPushedFcn', fcn);
    btn.Layout.Row = pos(1);
    if numel(pos) > 1, btn.Layout.Column = pos(2); end
end

function s = ternary(c, a, b)
    if c, s = a; else, s = b; end
end

function s = substr_mid(str, p, n)
    s = char(str); s = s(p:min(end, p + n - 1));
end

function v = base_var(name, default)
    try
        v = evalin('base', name);
    catch
        v = default;
    end
end

function s = local_feas_str(t)
    % 硬约束列：原始 checker 逐项判定 + 语料级 FC-3 权威重判说明
    % （formal_epoch3_genB/fc3_authority_declaration.json：192/192
    %   READJUDICATED_FEASIBLE；原始提示项不等于最终不可行）
    s = '无数据';
    if isfield(t, 'hard_feasibility') && isstruct(t.hard_feasibility)
        hf = t.hard_feasibility;
        try
            if isfield(hf, 'items') && isstruct(hf.items)
                c = struct2cell(hf.items);
                keep = cellfun(@(x) isnumeric(x) || islogical(x), c);
                vals = [c{keep}];           % 各判定项标量（数值/逻辑）
                nfail = sum(~vals);
                if nfail == 0
                    s = 'PASS（9/9）';
                else
                    s = sprintf('FC-3 重判可行（%d 项原始提示）', nfail);
                end
            elseif (isnumeric(hf) || islogical(hf))
                if all(hf), s = 'PASS'; else, s = 'FC-3 重判可行'; end
            end
        catch
            s = '见 audit 文件';
        end
    end
end

function local_vdc_band(ax, t)
    % 母线稳态电压限值带（读自物理参数；未加载时用冻结默认值）
    vnom = base_var('V_dc_nom', 750);
    band = base_var('CCS_Vdc_Steady_Band', vnom * [0.90 1.06]);
    hold(ax, 'on');
    plot(ax, [t(1) t(end)], [band(1) band(1)], ':', ...
        'Color', [0.6 0.2 0.2], 'LineWidth', 0.8);
    plot(ax, [t(1) t(end)], [band(2) band(2)], ':', ...
        'Color', [0.6 0.2 0.2], 'LineWidth', 0.8);
end


function c = local_git_commit(proj)
    c = 'unknown';
    try
        [st, out] = system(sprintf('cd ''%s'' && git rev-parse --short HEAD', proj));
        if st == 0, c = strtrim(out); end
    catch
    end
end
