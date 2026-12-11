%% ========================================================================
%  ems_smoke_test.m — softreg 演示链路 smoke test（非 GUI，可复核）
%
%  检查内容（全部只读，除 softreg/out/ 输出外不写任何文件）:
%    T1 语料存在性：EPOCH3 语料目录与指定航次 4 臂文件齐全；
%    T2 完整性：轨迹 .mat 实测 SHA-256 == 终态 JSON 内记录 SHA-256；
%    T3 通道完整性：27 个冻结通道存在且长度一致；
%    T4 能效口径：J_FEC == 原始甲醇 − k_eq×ΔE（k_eq=0.5457，与冻结分析一致）；
%    T5 冻结统计交叉核验：本航次 J_C0/J_C1/J_C2 与
%       _analysis/effect_analysis_primary_epoch3.json 记录值逐位一致；
%    T6 预测示例产物存在且 manifest 自洽（可选，存在才检查）。
%
%  用法: run('softreg/ems_smoke_test.m') 或在 MATLAB 中执行
%        ems_smoke_test；结果写入 softreg/out/smoke_<时间戳>/。
% ========================================================================
voyage = 'FLTA_S2_D01004_M1';
ARMS = {'P0', 'C0', 'C1', 'C2'};
K_EQ = 0.5457;

SOFT_DIR = fileparts(mfilename('fullpath'));
PROJ     = fileparts(SOFT_DIR);
CORPUS   = fullfile(PROJ, 'model', 'simulink_modelE_(Phase4_Physics)', ...
                     'results', 'ppe_practical', 'formal_epoch3_genB');
CORPUS_E3 = fullfile(PROJ, 'model', 'simulink_modelE_(Phase4_Physics)', ...
                      'results', 'ppe_practical', 'formal_epoch3');
ANALYSIS = fullfile(CORPUS, '_analysis', 'effect_analysis_primary_epoch3.json');
ts       = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
OUT      = fullfile(SOFT_DIR, 'out', ['smoke_' ts]);
if ~isfolder(OUT), mkdir(OUT); end

fprintf('=== softreg smoke test @ %s (UTC) ===\n', ...
    char(datetime('now', 'TimeZone', 'UTC', 'Format', 'yyyy-MM-dd HH:mm:ss')));
fprintf('语料: %s\n航次: %s\n', CORPUS, voyage);

fails = 0;

% ---- T1 文件齐全（跨两个语料根目录逐文件解析） ----
need = {};
for a = 1:numel(ARMS)
    need = [need, {sprintf('%s.traj.v1.mat', ARMS{a}), ...
                   sprintf('%s.json', ARMS{a}), ...
                   sprintf('%s.ctrace.v1.json', ARMS{a})}]; %#ok<AGROW>
end
for i = 1:numel(need)
    if isempty(local_corpus_find(voyage, need{i}))
        fprintf('[T1][FAIL] 缺文件: %s\n', need{i}); fails = fails + 1;
    end
end
if fails == 0, fprintf('[T1][PASS] 4 臂 × 3 类文件齐全（%d 个）。\n', numel(need)); end

% ---- T2/T3/T4 逐臂 ----
res = cell(numel(ARMS), 8);
prim = jsondecode(fileread(ANALYSIS));
for a = 1:numel(ARMS)
    arm = ARMS{a};
    mfile = local_corpus_find(voyage, [arm '.traj.v1.mat']);
    h = local_sha256(mfile);
    term = jsondecode(fileread(local_corpus_find(voyage, [arm '.json'])));
    side = jsondecode(fileread(local_corpus_find(voyage, [arm '.traj.v1.sidecar.json'])));
    if strcmp(h, term.trajectory.sha256) && strcmp(h, side.sha256)
        fprintf('[T2][PASS] %s 轨迹 SHA-256 与终态/侧车记录一致（%s…）。\n', arm, h(1:12));
    else
        fprintf('[T2][FAIL] %s SHA 不一致: %s vs %s\n', arm, h(1:12), term.trajectory.sha256(1:12));
        fails = fails + 1;
    end
    S = load(mfile); tr = S.traj;
    n = numel(tr.time); oklen = true;
    for f = fieldnames(tr).'
        if numel(tr.(f{1})) ~= n, oklen = false; end
    end
    if oklen && numel(fieldnames(tr)) == 27
        fprintf('[T3][PASS] %s 27 通道齐全、长度一致（n=%d，t_end=%.0f s）。\n', arm, n, tr.time(end));
    else
        fprintf('[T3][FAIL] %s 通道数=%d，长度一致性=%d\n', arm, numel(fieldnames(tr)), oklen);
        fails = fails + 1;
    end
    dE = (term.SOC_end - term.SOC0) * 1071.36;
    Jcalc = term.fuel_raw_kg - K_EQ * dE;
    dJ = abs(Jcalc - term.J_FEC_kg);
    if dJ < 1e-6
        fprintf('[T4][PASS] %s J_FEC 分解自洽：%.6f == %.6f − 0.5457×%.4f kWh。\n', ...
            arm, term.J_FEC_kg, term.fuel_raw_kg, dE);
    else
        fprintf('[T4][FAIL] %s 分解不自洽（|ΔJ|=%.3e）。\n', arm, dJ); fails = fails + 1;
    end
    idx = find(strcmp({prim.voyages.voyage_id}, voyage), 1);
    if idx > 0 && ~strcmp(arm, 'P0')
        Jfrozen = prim.voyages(idx).(['J_' arm]);
        if abs(Jfrozen - term.J_FEC_kg) < 1e-9
            fprintf('[T5][PASS] %s J_FEC 与冻结 effect_analysis_primary_epoch3 一致（%.6f kg）。\n', arm, Jfrozen);
        else
            fprintf('[T5][FAIL] %s 与冻结分析不一致：%.6f vs %.6f\n', arm, term.J_FEC_kg, Jfrozen);
            fails = fails + 1;
        end
    end
    res(a, :) = {arm, term.fuel_raw_kg, term.SOC0, term.SOC_end, dE, ...
        -K_EQ * dE, term.J_FEC_kg, ''};
end

% ---- T6 预测示例产物 ----
png = dir(fullfile(SOFT_DIR, 'artifacts', 'reatt_pred_*.png'));
if ~isempty(png)
    mf = [fullfile(png(1).folder, png(1).name(1:end-4)) '.manifest.json'];
    m = jsondecode(fileread(mf));
    if isfield(m, 'model_sha256') && isfield(m, 'anchors_t0_s')
        fprintf('[T6][PASS] 预测示例产物存在：%s（锚点 %s s）。\n', ...
            png(1).name, sprintf('%.0f ', m.anchors_t0_s));
    else
        fprintf('[T6][FAIL] manifest 字段缺失。\n'); fails = fails + 1;
    end
else
    fprintf('[T6][SKIP] 未发现预测示例产物（可选项）。\n');
end

% ---- 汇总 ----
T = cell2table(res, 'VariableNames', {'arm', 'fuel_raw_kg', 'SOC0', ...
    'SOC_end', 'dE_nominal_kWh', 'E_credit_kg', 'J_FEC_kg', 'note'});
J = T.J_FEC_kg;
fprintf('配对（本航次）：C2−P0=%+.3f kg，C1−P0=%+.3f kg，C0−P0=%+.3f kg（燃料当量）。\n', ...
    J(4) - J(1), J(3) - J(1), J(2) - J(1));
writetable(T, fullfile(OUT, 'smoke_result.csv'));
man = struct('software', '甲醇混合动力船舶预测式能量管理仿真与评估系统', ...
    'version', 'V1.0', 'kind', 'ems_smoke_test', 'voyage', voyage, ...
    'corpus', 'results/ppe_practical/formal_epoch3_genB', ...
    'k_eq_fec', K_EQ, 'fails', fails, ...
    'generated_utc', char(datetime('now', 'TimeZone', 'UTC', ...
    'Format', 'yyyy-MM-dd''T''HH:mm:ss''Z''')));
fid = fopen(fullfile(OUT, 'smoke_manifest.json'), 'w', 'n', 'UTF-8');
fwrite(fid, jsonencode(man, 'PrettyPrint', true)); fclose(fid);
if fails == 0
    fprintf('=== SMOKE TEST PASS（T1~T5 全部通过，输出目录 %s）===\n', OUT);
else
    fprintf('=== SMOKE TEST FAIL（%d 项失败，输出目录 %s）===\n', fails, OUT);
    error('EMS:SMOKE:FAIL', 'smoke test 存在 %d 项失败', fails);
end

function p = local_corpus_find(voyage, fname)
    % EPOCH3 语料按“航次×臂”文件跨 formal_epoch3_genB / formal_epoch3
    % 两个目录混布（G1/G2 命名空间拆分），逐文件解析。
    % （脚本局部函数看不到脚本工作区变量，因此路径在此自行推导）
    sd = fileparts(mfilename('fullpath'));
    proj = fileparts(sd);
    base = fullfile(proj, 'model', 'simulink_modelE_(Phase4_Physics)', ...
                    'results', 'ppe_practical');
    p = fullfile(base, 'formal_epoch3_genB', voyage, fname);
    if ~isfile(p)
        p2 = fullfile(base, 'formal_epoch3', voyage, fname);
        if isfile(p2), p = p2; else, p = ''; end
    end
end

function hex = local_sha256(path)
    % 经 java.nio 按原始字节读取（fread 在默认编码下会对非 UTF-8 字节做替换，
    % 导致哈希漂移；NIO 路径与 shasum -a 256 一致，已实测校验）。
    jMd = java.security.MessageDigest.getInstance('SHA-256');
    jb = java.nio.file.Files.readAllBytes(java.io.File(path).toPath());
    jMd.update(jb);
    d = typecast(int8(jMd.digest()), 'uint8');
    hex = sprintf('%02x', d);   % 按元素顺序展开为 64 位小写十六进制
end
