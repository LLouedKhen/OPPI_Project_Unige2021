%% OPP_DesignDiagnostics_Dec2026.m
% Number of volumes per run, correlations between the regressors of the
% first-level design matrices, and residual degrees of freedom.
% Serial execution; requires no parallel pool.
%
% PART A  Number of volumes
%   OPP_Volumes_perRun.csv     one row per subject and run
%   OPP_Volumes_summary.csv    N, mean, SD, median, min, max
%
% PART B  Correlations between regressors (needs the first-level models:
%         run OPP_FirstLevel_3GLMs_Dec2026.m first)
%   OPP_RegressorCorrelations_long.csv     every pair, every subject
%   OPP_RegressorCorrelations_summary.csv  each pair summarized over subjects
%   OPP_TaskNuisance_overall.csv           one line per model, session and
%                                          nuisance type (motion / physio)
%   OPP_ModelDF_bySubject.csv              scans, design columns and
%                                          residual degrees of freedom
%
% CORRELATION ANALYSIS
%   For each subject and model, the design matrix is read from SPM.mat
%   (SPM.xX.X: the regressors after convolution with the HRF), the same
%   128 s high-pass filter as in the model is applied (spm_filter), and
%   Pearson correlations are computed within each session between
%     - every task regressor and every other task regressor
%     - every task regressor and every nuisance regressor
%   Correlations are calculated after filtering to match the design used
%   for estimation.
%   Session 1 = self, session 2 = other.
%
% Requires SPM12.

clear; clc;

%% ======================= SETTINGS ========================================
ROOT     = '/path/to/ImagingData';
RAW_ROOT = fullfile(ROOT, 'Dicom');
PRE_ROOT = fullfile(ROOT, 'Preproc2026');
BEH_ROOT = fullfile(ROOT, 'Behavioral');
OUT_DIR  = '/path/to/Results';

MODELS   = {'GLM2026_Orth_Physio', 'GLM2026_NoOrth_Physio', 'GLM2026_Orth_NoPhysio'};
HAS_PHYS = [true true false];   % does the model contain the 18 physio columns
N_PHYSIO = 18;                  % physio columns come first in the nuisance file
TR       = 1.1;                 % seconds
SESSION_LABEL = {'self', 'other'};
%% ===================== END OF SETTINGS ====================================

assert(exist('spm', 'file') == 2, 'SPM12 is not on the MATLAB path.');
if ~exist(OUT_DIR, 'dir'), mkdir(OUT_DIR); end

% Subject order as in the first-level scripts
tmp   = load(fullfile(BEH_ROOT, 'MasterOrder.mat'));
order = tmp.order;
dI = dir(fullfile(RAW_ROOT, 'OPP*'));
dI = dI([dI.isdir] & ~startsWith({dI.name}, '._'));
nSub = numel(dI);

%% ---------------- PART A: number of volumes ------------------------------
subj = {}; runName = {}; role = {}; nVol = []; fullData = [];
for i = 1:nSub
    sub    = dI(i).name;
    outSub = fullfile(PRE_ROOT, sub);
    if ~exist(outSub, 'dir'), continue; end
    fd = order.FullData{i};
    fr = order.FirstRun{i};
    dR = dir(fullfile(outSub, 'Run*'));
    dR = dR([dR.isdir]);
    for r = 1:numel(dR)
        n = size(spm_select('List', fullfile(outSub, dR(r).name), '^s8w.*\.nii$'), 1);
        isRun1 = strncmp(dR(r).name, 'Run1', 4);
        if isequal(fr, 1) || isequal(fr, 2)
            if (isRun1 && fr == 1) || (~isRun1 && fr == 2)
                thisRole = 'self';
            else
                thisRole = 'other';
            end
        else
            thisRole = 'unknown';
        end
        subj{end+1, 1}     = sub;            %#ok<SAGROW>
        runName{end+1, 1}  = dR(r).name;     %#ok<SAGROW>
        role{end+1, 1}     = thisRole;       %#ok<SAGROW>
        nVol(end+1, 1)     = n;              %#ok<SAGROW>
        fullData(end+1, 1) = isequal(fd, 1); %#ok<SAGROW>
    end
end
TV = table(subj, runName, role, nVol, nVol * TR / 60, fullData, ...
    'VariableNames', {'subject', 'run_folder', 'session', 'n_volumes', 'duration_min', 'in_analysis'});
writetable(TV, fullfile(OUT_DIR, 'OPP_Volumes_perRun.csv'));

% Summary over the runs that enter the analysis (FullData == 1)
A = TV(TV.in_analysis == 1, :);
[gs, subNames] = findgroups(A.subject);
perSubject = splitapply(@sum, A.n_volumes, gs);
groups = {'all runs', A.n_volumes; ...
          'self runs', A.n_volumes(strcmp(A.session, 'self')); ...
          'other runs', A.n_volumes(strcmp(A.session, 'other')); ...
          'total per subject (both runs)', perSubject};
g = {}; N = []; mn = []; sd = []; md = []; lo = []; hi = [];
for k = 1:size(groups, 1)
    v = groups{k, 2};
    g{end+1, 1} = groups{k, 1}; %#ok<SAGROW>
    N(end+1, 1)  = numel(v);    %#ok<SAGROW>
    mn(end+1, 1) = mean(v);     %#ok<SAGROW>
    sd(end+1, 1) = std(v);      %#ok<SAGROW>
    md(end+1, 1) = median(v);   %#ok<SAGROW>
    lo(end+1, 1) = min(v);      %#ok<SAGROW>
    hi(end+1, 1) = max(v);      %#ok<SAGROW>
end
TS = table(g, N, mn, sd, md, lo, hi, mn * TR / 60, ...
    'VariableNames', {'group', 'N', 'mean_volumes', 'sd_volumes', 'median_volumes', ...
                      'min_volumes', 'max_volumes', 'mean_duration_min'});
writetable(TS, fullfile(OUT_DIR, 'OPP_Volumes_summary.csv'));
fprintf('\nVolumes (%d subjects in the analysis):\n', numel(subNames));
disp(TS);

%% ---------------- PART B: correlations between regressors ----------------
longT = {};
dfModel = {}; dfSub = {}; dfScans = []; dfCols = []; dfErdf = [];
for m = 1:numel(MODELS)
    for i = 1:nSub
        sub    = dI(i).name;
        spmMat = fullfile(PRE_ROOT, sub, MODELS{m}, 'SPM.mat');
        if ~exist(spmMat, 'file'), continue; end
        tmp = load(spmMat, 'SPM');
        SPM = tmp.SPM;
        Xf  = spm_filter(SPM.xX.K, SPM.xX.X);     % same high-pass filter as the model

        dfModel{end+1, 1} = MODELS{m};            %#ok<SAGROW>
        dfSub{end+1, 1}   = sub;                  %#ok<SAGROW>
        dfScans(end+1, 1) = size(SPM.xX.X, 1);    %#ok<SAGROW>
        dfCols(end+1, 1)  = size(SPM.xX.X, 2);    %#ok<SAGROW>
        if isfield(SPM.xX, 'erdf'), dfErdf(end+1, 1) = SPM.xX.erdf; %#ok<SAGROW>
        else,                       dfErdf(end+1, 1) = NaN;         %#ok<SAGROW>
        end

        for s = 1:numel(SPM.Sess)
            rows  = SPM.Sess(s).row;
            cols  = SPM.Sess(s).col;
            names = SPM.xX.name(cols);
            C     = corrcoef(Xf(rows, cols));

            % Classify design columns as task, physiological or motion regressors
            nCol  = numel(cols);
            lab   = cell(nCol, 1);
            kind  = cell(nCol, 1);
            for c = 1:nCol
                tok = regexp(names{c}, '^Sn\(\d+\) R(\d+)$', 'tokens', 'once');
                if isempty(tok)
                    kind{c} = 'task';
                    lab{c}  = regexprep(names{c}, '^Sn\(\d+\) ', '');
                    lab{c}  = strtrim(regexprep(lab{c}, '\*bf\(1\)$', ''));
                else
                    k = str2double(tok{1});
                    if HAS_PHYS(m) && k <= N_PHYSIO
                        kind{c} = 'physio';
                        lab{c}  = sprintf('physio%02d', k);
                    else
                        kind{c} = 'motion';
                        if HAS_PHYS(m), k = k - N_PHYSIO; end
                        lab{c}  = sprintf('motion%d', k);
                    end
                end
            end

            isTask = strcmp(kind, 'task');
            [a, b] = find(triu(true(nCol), 1));
            keep   = isTask(a);                      % first of the pair is a task regressor
            a = a(keep); b = b(keep);
            n = numel(a);
            rr = C(sub2ind(size(C), a, b));
            longT{end+1, 1} = table( ...
                repmat(MODELS(m), n, 1), repmat({sub}, n, 1), repmat(SESSION_LABEL(s), n, 1), ...
                lab(a), lab(b), kind(b), rr, abs(rr), ...
                'VariableNames', {'model', 'subject', 'session', 'regressor_A', 'regressor_B', ...
                                  'type_B', 'r', 'abs_r'}); %#ok<SAGROW>
        end
        fprintf('%s  %s  done\n', MODELS{m}, sub);
    end
end

if isempty(longT)
    fprintf(['\nNo first-level SPM.mat found yet. The two volume tables are written. ' ...
             'Run this script again after the first-level models.\n']);
    return;
end

TL = vertcat(longT{:});
writetable(TL, fullfile(OUT_DIR, 'OPP_RegressorCorrelations_long.csv'));

% Each pair summarized over subjects
TSum = groupsummary(TL, {'model', 'session', 'regressor_A', 'regressor_B', 'type_B'}, ...
    {'mean', 'median', 'min', 'max'}, {'r', 'abs_r'});
TSum.Properties.VariableNames{'GroupCount'} = 'n_subjects';
writetable(TSum, fullfile(OUT_DIR, 'OPP_RegressorCorrelations_summary.csv'));

% Summary by model, session and type of the second regressor (task, physio, motion)
TO = groupsummary(TL, {'model', 'session', 'type_B'}, {'median', 'mean', 'max'}, 'abs_r');
TO.Properties.VariableNames{'GroupCount'} = 'n_pairs_x_subjects';
% Maximum absolute correlation and corresponding subject/regressor pair
[gO, ~] = findgroups(TL.model, TL.session, TL.type_B);
whichMax = splitapply(@(r, A, B, S) { describe_max(r, A, B, S) }, ...
    TL.abs_r, TL.regressor_A, TL.regressor_B, TL.subject, gO);
TO.largest_pair = whichMax;
writetable(TO, fullfile(OUT_DIR, 'OPP_TaskNuisance_overall.csv'));

TD = table(dfModel, dfSub, dfScans, dfCols, dfErdf, ...
    'VariableNames', {'model', 'subject', 'n_scans', 'n_design_columns', 'residual_df'});
writetable(TD, fullfile(OUT_DIR, 'OPP_ModelDF_bySubject.csv'));

fprintf('\nAbsolute correlation between a task regressor and regressor B, by type of B:\n');
disp(TO);
fprintf('Files written to %s\n', OUT_DIR);


%% ==========================================================================
function txt = describe_max(absr, A, B, S)
% Text naming the pair and subject with the largest absolute correlation.
    [v, k] = max(absr);
    if isnan(v)
        txt = '';
    else
        txt = sprintf('%s ~ %s (%s), |r| = %.3f', A{k}, B{k}, S{k}, v);
    end
end
