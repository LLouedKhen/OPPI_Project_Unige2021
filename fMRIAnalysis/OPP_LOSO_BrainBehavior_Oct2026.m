%% OPP_LOSO_BrainBehavior_Oct2026.m
% =========================================================================
% Brain-behavior test for the risk amplification result (Objective model,
% paper's first level: self 0 s / other 6 s at outcome).
%
% (1) Per participant, leave-one-subject-out (LOSO) 6 mm peak-sphere value
%     of the Risk Other minus Self contrast in the two masks where the
%     Other > Self SVC was significant (left anterior insula, right
%     putamen). Same procedure as block (D) of
%     OPP_SVC_Betas_WholeBrain_CV_Sept2026.m: for each participant the
%     group t map inside the mask is computed from the other 32, the peak
%     is found, and the left-out participant's mean contrast value is read
%     from a 6 mm sphere around that peak. Risk_S and Risk_O are extracted
%     the same way so the table holds all three.
% (2) Per participant, from BehavioralDataOPPI_20250206.csv:
%       sureRate_diff = P(sure option | other) - P(sure option | self)
%       bid_diff      = mean bid (other) - mean bid (self)
% (3) Per ROI x behavioral measure (4 tests): Pearson r with Fisher-z 95%
%     CI and p; Spearman rho with bootstrap 95% CI and p; Bayes factor on
%     the Pearson r (Wetzels & Wagenmakers 2012, Zellner-Siow prior, which
%     is the JZS regression BF with one predictor); BH-FDR across the 4.
% (4) Surprise: LOSO values of Surp_S, Surp_O and Surp_OvsS in the
%     functional surprise mask(s) are written to the per-participant table.
%     No test is run on them (the paper has no behavioral counterpart).
% (5) Outputs in savePath, tag DATE_TAG:
%       LOSO_BrainBehavior_Subjects_<TAG>.csv   one row per participant
%       LOSO_BrainBehavior_Tests_<TAG>.csv      one row per test
%       LOSO_BrainBehavior_ReportingLines_<TAG>.txt
%       LOSO_BrainBehavior_Figure_<TAG>.png / .svg (2 x 2 scatter, 300 dpi)
%
% CHECK BEFORE RUNNING
%   - firstLvlDir must be the paper's model (ResultsModelEPRiskRipe0sCAT,
%     self 0 s / other 6 s). The uploaded September script pointed at the
%     6 s / 6 s folder; that is NOT the paper.
%   - Con numbers 25/37 (Risk S/O) and 31/43 (Surp S/O) as in June.
%   - The CSV codes subject 1..33 in the order of subjIDs (103..136, no 121),
%     target 0 = self / 1 = other, choices 1 = sure option.
%   - The script prints the mask file names it selected; confirm they are
%     the AAL3 left AIns, AAL3 right putamen and the 2020 surprise mask.
% =========================================================================

clear; clc;
spm('Defaults','fMRI');

%% ========== CONFIG ==========
basePath  = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData';
dicomPath = fullfile(basePath, 'Dicom');
roiPath   = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/NewResults/ROIsPB/Lat';
savePath  = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/NewResults/October';
behavCSV  = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData/Behavioral/BehavioralDataOPPI_20250206.csv';   % <-- set this
if ~exist(savePath, 'dir'), mkdir(savePath); end

DATE_TAG    = 'Oct2026';
firstLvlDir = 'ResultsModelEPRiskRipe0sCAT';   % paper's Objective model (self 0 s / other 6 s)

subjIDs = [103:120, 122:136];
nSubj   = numel(subjIDs);

SPHERE_MM = 6;
ALPHA     = 0.05;
N_BOOT    = 10000;
rng(20261021);

% con images (first level), same numbering as the September script
con.Risk_S = 25;  con.Risk_O = 37;
con.Surp_S = 31;  con.Surp_O = 43;

% masks: pattern -> label. Pattern is matched against the mask file name
% (case-insensitive). Edit the patterns if the printed selection is wrong.
riskROIs = {
    'AIns_L', 'L AIns'
    'Put_R',  'R putamen'
    };
surpPattern = 'Surp';            % functional surprise mask(s) from the 2020 paper
surpExclude = {'CC', 'Preuschoff'};

%% ========== MASKS ==========
roiFiles = dir(fullfile(roiPath, '*.nii'));
roiFiles = roiFiles(~startsWith({roiFiles.name}, '._'));
names = {roiFiles.name};

riskMaskFiles = cell(size(riskROIs,1),1);
for r = 1:size(riskROIs,1)
    hit = find(contains(names, riskROIs{r,1}, 'IgnoreCase', true));
    if numel(hit) ~= 1
        error('Mask pattern "%s" matched %d files in %s. Fix the pattern.', riskROIs{r,1}, numel(hit), roiPath);
    end
    riskMaskFiles{r} = fullfile(roiPath, names{hit});
    fprintf('risk ROI %-10s -> %s\n', riskROIs{r,2}, names{hit});
end
surpHit = contains(names, surpPattern, 'IgnoreCase', true);
for k = 1:numel(surpExclude), surpHit = surpHit & ~contains(names, surpExclude{k}, 'IgnoreCase', true); end
surpMaskFiles = fullfile(roiPath, names(surpHit));
surpLabels = regexprep(names(surpHit), '\.nii$', '');
for k = 1:numel(surpMaskFiles), fprintf('surprise mask      -> %s\n', surpLabels{k}); end
if isempty(surpMaskFiles), warning('No surprise mask matched pattern "%s"; surprise columns will be skipped.', surpPattern); end

%% ========== LOAD CON IMAGES ==========
ref_subj = sprintf('OPP%d', subjIDs(1));
ref_con  = fullfile(dicomPath, ref_subj, [ref_subj 'Images'], firstLvlDir, 'con_0001.nii');
if ~exist(ref_con, 'file'), error('reference con image not found: %s', ref_con); end
Vref = spm_vol(ref_con); DIM = Vref.dim; M = Vref.mat;
d0 = dir(ref_con); fprintf('con_0001.nii for %s last written %s (should be the July 2025 first level)\n', ref_subj, d0.date);

allMaskFiles = [riskMaskFiles; surpMaskFiles(:)];
masks = cell(numel(allMaskFiles), 1);
for r = 1:numel(allMaskFiles)
    masks{r} = resample_mask(allMaskFiles{r}, DIM, M);
    fprintf('  %-40s %5d voxels on con grid\n', allMaskFiles{r}, sum(masks{r}(:)));
end
allvox = find(any(cat(4, masks{:}), 4));
[ix, iy, iz] = ndgrid(1:DIM(1), 1:DIM(2), 1:DIM(3));
XYZmm_all = M * [ix(allvox)'; iy(allvox)'; iz(allvox)'; ones(1, numel(allvox))];
XYZmm_all = XYZmm_all(1:3, :);

conLabels = fieldnames(con);
conData = struct();
for c = 1:numel(conLabels)
    lab = conLabels{c}; D = NaN(numel(allvox), nSubj);
    for s = 1:nSubj
        sStr = sprintf('OPP%d', subjIDs(s));
        cf = fullfile(dicomPath, sStr, [sStr 'Images'], firstLvlDir, sprintf('con_%04d.nii', con.(lab)));
        if ~exist(cf, 'file'), fprintf('  missing %s\n', cf); continue; end
        Y = spm_read_vols(spm_vol(cf)); D(:, s) = Y(allvox);
    end
    conData.(lab) = D;
end
conData.Risk_OvsS = conData.Risk_O - conData.Risk_S;
conData.Surp_OvsS = conData.Surp_O - conData.Surp_S;

%% ========== LOSO PEAK-SPHERE VALUES ==========
S = table(subjIDs', (1:nSubj)', 'VariableNames', {'Subject', 'csv_subject'});
peakInfo = {};
% risk contrasts in the two risk ROIs
for r = 1:size(riskROIs,1)
    [~, idx] = ismember(find(masks{r}), allvox); idx = idx(idx > 0);
    for lab = {'Risk_S', 'Risk_O', 'Risk_OvsS'}
        [vals, cons, jitter] = loso_sphere(conData.(lab{1})(idx, :), XYZmm_all(:, idx), SPHERE_MM);
        col = sprintf('%s_%s', lab{1}, matlab.lang.makeValidName(riskROIs{r,2}));
        S.(col) = vals;
        peakInfo(end+1,:) = {lab{1}, riskROIs{r,2}, cons(1), cons(2), cons(3), jitter}; %#ok
        fprintf('  %-10s %-10s consensus peak [%4.0f %4.0f %4.0f]  LOSO jitter %.1f mm  M = %+.3f\n', lab{1}, riskROIs{r,2}, cons, jitter, mean(vals, 'omitnan'));
    end
end
% surprise contrasts in the surprise mask(s)
for k = 1:numel(surpMaskFiles)
    r = size(riskROIs,1) + k;
    [~, idx] = ismember(find(masks{r}), allvox); idx = idx(idx > 0);
    for lab = {'Surp_S', 'Surp_O', 'Surp_OvsS'}
        [vals, cons, jitter] = loso_sphere(conData.(lab{1})(idx, :), XYZmm_all(:, idx), SPHERE_MM);
        col = sprintf('%s_%s', lab{1}, matlab.lang.makeValidName(surpLabels{k}));
        S.(col) = vals;
        peakInfo(end+1,:) = {lab{1}, surpLabels{k}, cons(1), cons(2), cons(3), jitter}; %#ok
        fprintf('  %-10s %-24s consensus peak [%4.0f %4.0f %4.0f]  LOSO jitter %.1f mm  M = %+.3f\n', lab{1}, surpLabels{k}, cons, jitter, mean(vals, 'omitnan'));
    end
end

%% ========== BEHAVIOR ==========
B = readtable(behavCSV);
req = {'subject', 'target', 'choices', 'bids'};
for k = 1:numel(req), if ~ismember(req{k}, B.Properties.VariableNames), error('column %s missing from %s', req{k}, behavCSV); end, end
nB = max(B.subject);
if nB ~= nSubj, error('CSV has %d subjects, imaging list has %d', nB, nSubj); end

S.sureRate_self  = NaN(nSubj,1); S.sureRate_other = NaN(nSubj,1);
S.bid_self       = NaN(nSubj,1); S.bid_other      = NaN(nSubj,1);
S.nTrials_self   = NaN(nSubj,1); S.nTrials_other  = NaN(nSubj,1);
for s = 1:nSubj
    bs = B(B.subject == s & B.target == 0, :);
    bo = B(B.subject == s & B.target == 1, :);
    S.sureRate_self(s)  = mean(bs.choices); S.sureRate_other(s) = mean(bo.choices);
    S.bid_self(s)       = mean(bs.bids);    S.bid_other(s)      = mean(bo.bids);
    S.nTrials_self(s)   = height(bs);       S.nTrials_other(s)  = height(bo);
end
S.sureRate_diff = S.sureRate_other - S.sureRate_self;
S.bid_diff      = S.bid_other - S.bid_self;
fprintf('\nBehavior (other minus self): sure-option rate M = %+.3f (SD %.3f); bid M = %+.3f (SD %.3f)\n', ...
    mean(S.sureRate_diff), std(S.sureRate_diff), mean(S.bid_diff), std(S.bid_diff));

%% ========== TESTS ==========
behavMeasures = {'sureRate_diff', 'sure-option rate, other minus self'; 'bid_diff', 'mean bid, other minus self'};
rows = {};
for r = 1:size(riskROIs,1)
    col = sprintf('Risk_OvsS_%s', matlab.lang.makeValidName(riskROIs{r,2}));
    x = S.(col);
    for b = 1:size(behavMeasures,1)
        y = S.(behavMeasures{b,1});
        ok = isfinite(x) & isfinite(y); xx = x(ok); yy = y(ok); n = sum(ok);
        [rp, pp] = corr(xx, yy, 'type', 'Pearson');
        z = atanh(rp); se = 1/sqrt(n-3); zc = norminv(1-ALPHA/2);
        r_lo = tanh(z - zc*se); r_hi = tanh(z + zc*se);
        [rs, ps] = corr(xx, yy, 'type', 'Spearman');
        bs = NaN(N_BOOT,1);
        for i = 1:N_BOOT, ii = randi(n, n, 1); bs(i) = corr(xx(ii), yy(ii), 'type', 'Spearman'); end
        rs_lo = prctile(bs, 100*ALPHA/2); rs_hi = prctile(bs, 100*(1-ALPHA/2));
        bf10 = corr_bf10(rp, n);
        rows(end+1,:) = {riskROIs{r,2}, behavMeasures{b,1}, n, rp, r_lo, r_hi, pp, bf10, rs, rs_lo, rs_hi, ps}; %#ok
    end
end
T = cell2table(rows, 'VariableNames', {'ROI', 'Behavior', 'n', 'pearson_r', 'r_ci_lo', 'r_ci_hi', 'p_pearson', 'BF10_pearson', ...
    'spearman_rho', 'rho_ci_lo', 'rho_ci_hi', 'p_spearman'});
T.p_pearson_fdr  = bh_fdr(T.p_pearson);
T.p_spearman_fdr = bh_fdr(T.p_spearman);

%% ========== SAVE ==========
writetable(S, fullfile(savePath, sprintf('LOSO_BrainBehavior_Subjects_%s.csv', DATE_TAG)));
writetable(T, fullfile(savePath, sprintf('LOSO_BrainBehavior_Tests_%s.csv', DATE_TAG)));
P = cell2table(peakInfo, 'VariableNames', {'Contrast', 'ROI', 'peak_x', 'peak_y', 'peak_z', 'LOSO_jitter_mm'});
writetable(P, fullfile(savePath, sprintf('LOSO_BrainBehavior_Peaks_%s.csv', DATE_TAG)));

txt = fullfile(savePath, sprintf('LOSO_BrainBehavior_ReportingLines_%s.txt', DATE_TAG));
fid = fopen(txt, 'w');
fprintf(fid, 'Brain-behavior correlations, Objective model (%s, self 0 s / other 6 s). Brain value: LOSO %d mm peak-sphere Risk Other minus Self contrast. Two-tailed, alpha = %.2f. Pearson CI by Fisher z; Spearman CI by %d-sample bootstrap; BF10 on the Pearson r (Wetzels & Wagenmakers 2012, Zellner-Siow prior); BH-FDR across the %d tests.\n\n', ...
    firstLvlDir, SPHERE_MM, ALPHA, N_BOOT, height(T));
for i = 1:height(T)
    fprintf(fid, '%-10s vs %-34s: r = %+.2f, 95%% CI [%+.2f, %+.2f], %s, p(FDR) = %s, BF10 = %s (BF01 = %s); Spearman rho = %+.2f [%+.2f, %+.2f], %s, p(FDR) = %s; n = %d\n', ...
        T.ROI{i}, T.Behavior{i}, T.pearson_r(i), T.r_ci_lo(i), T.r_ci_hi(i), fp(T.p_pearson(i)), fp(T.p_pearson_fdr(i)), fbf(T.BF10_pearson(i)), fbf(1/T.BF10_pearson(i)), ...
        T.spearman_rho(i), T.rho_ci_lo(i), T.rho_ci_hi(i), fp(T.p_spearman(i)), fp(T.p_spearman_fdr(i)), T.n(i));
end
fclose(fid);
fprintf('\n'); type(txt);

%% ========== FIGURE (2 ROIs x 2 behavioral measures) ==========
fig = figure('Color', 'w', 'Units', 'centimeters', 'Position', [2 2 24 20]);
ptCol = [0.10 0.55 0.35];          % dark green points; black line and text
k = 0;
for r = 1:size(riskROIs,1)
    col = sprintf('Risk_OvsS_%s', matlab.lang.makeValidName(riskROIs{r,2}));
    for b = 1:size(behavMeasures,1)
        k = k + 1; ax = subplot(2, 2, k); hold(ax, 'on');
        x = S.(col); y = S.(behavMeasures{b,1}); ok = isfinite(x) & isfinite(y);
        scatter(ax, x(ok), y(ok), 55, ptCol, 'filled', 'MarkerEdgeColor', 'k', 'LineWidth', 1);
        pf = polyfit(x(ok), y(ok), 1); xr = linspace(min(x(ok)), max(x(ok)), 50);
        plot(ax, xr, polyval(pf, xr), 'k-', 'LineWidth', 2);
        row = strcmp(T.ROI, riskROIs{r,2}) & strcmp(T.Behavior, behavMeasures{b,1});
        title(ax, sprintf('%s: r = %+.2f, %s, BF10 = %s', riskROIs{r,2}, T.pearson_r(row), fp(T.p_pearson(row)), fbf(T.BF10_pearson(row))), 'FontSize', 14, 'FontWeight', 'normal', 'Color', 'k');
        xlabel(ax, 'Risk other minus self (contrast value)', 'FontSize', 14, 'Color', 'k');
        ylabel(ax, behavMeasures{b,2}, 'FontSize', 14, 'Color', 'k');
        set(ax, 'FontSize', 14, 'LineWidth', 2, 'XColor', 'k', 'YColor', 'k', 'Box', 'off');
    end
end
print(fig, fullfile(savePath, sprintf('LOSO_BrainBehavior_Figure_%s.png', DATE_TAG)), '-dpng', '-r300');
print(fig, fullfile(savePath, sprintf('LOSO_BrainBehavior_Figure_%s.svg', DATE_TAG)), '-dsvg');
fprintf('\nsaved to %s\n', savePath);

%% ==================== LOCAL FUNCTIONS ====================
function [vals, cons, jitter] = loso_sphere(Dm, xyz, sphere_mm)
% Dm: voxels x subjects (one mask); xyz: 3 x voxels (mm).
% LOSO: group t over the other subjects, peak, sphere mean of left-out.
nSubj = size(Dm, 2);
vals = NaN(nSubj, 1); peaks = NaN(3, nSubj);
for s = 1:nSubj
    others = setdiff(1:nSubj, s);
    X = Dm(:, others); okv = all(isfinite(X), 2);
    if sum(okv) < 5 || ~all(isfinite(Dm(:, s))), continue; end
    mu = mean(X(okv,:), 2); sd = std(X(okv,:), 0, 2); sd(sd == 0) = Inf;
    tv = NaN(size(Dm,1),1); tv(okv) = mu ./ (sd / sqrt(numel(others)));
    [~, pk] = max(tv);
    peaks(:, s) = xyz(:, pk);
    sph = sum((xyz - xyz(:, pk)).^2, 1) <= sphere_mm^2;
    vals(s) = mean(Dm(sph, s), 'omitnan');
end
okv = all(isfinite(Dm), 2);
mu = mean(Dm(okv,:), 2); sd = std(Dm(okv,:), 0, 2); sd(sd == 0) = Inf;
tv = NaN(size(Dm,1),1); tv(okv) = mu ./ (sd / sqrt(nSubj));
[~, pk] = max(tv); cons = xyz(:, pk);
pd = sqrt(sum((peaks - cons).^2, 1)); jitter = mean(pd(isfinite(pd)));
end

function Ym = resample_mask(roiFile, DIM, M)
% nearest-neighbour resampling of a mask onto the grid (DIM, M); NaN -> 0
Vroi = spm_vol(roiFile);
Yroi = spm_read_vols(Vroi); Yroi(~isfinite(Yroi)) = 0; Yroi = Yroi > 0;
[ix, iy, iz] = ndgrid(1:DIM(1), 1:DIM(2), 1:DIM(3));
mm = M * [ix(:)'; iy(:)'; iz(:)'; ones(1, numel(ix))];
vx = round(Vroi.mat \ mm);
ok = vx(1,:) >= 1 & vx(1,:) <= size(Yroi,1) & vx(2,:) >= 1 & vx(2,:) <= size(Yroi,2) & vx(3,:) >= 1 & vx(3,:) <= size(Yroi,3);
m = false(1, numel(ix));
m(ok) = Yroi(sub2ind(size(Yroi), vx(1,ok), vx(2,ok), vx(3,ok)));
Ym = reshape(m, DIM);
end

function bf = corr_bf10(r, n)
% Bayes factor for a Pearson correlation (Wetzels & Wagenmakers 2012, eq. for
% the JZS regression BF with one predictor, Zellner-Siow prior on g).
h = @(g) (1 + g).^((n-2)/2) .* (1 + (1 - r^2) .* g).^(-(n-1)/2) ...
         .* sqrt(n/2) / gamma(1/2) .* g.^(-3/2) .* exp(-n ./ (2*g));
bf = integral(h, 0, Inf, 'RelTol', 1e-8, 'AbsTol', 1e-12);
end

function q = bh_fdr(p)
p = p(:); m = numel(p); [ps, ord] = sort(p);
adj = ps .* m ./ (1:m)'; adj = min(adj, 1); adj = flipud(cummin(flipud(adj)));
q = nan(size(p)); q(ord) = adj;
end

function s = fp(p)
if isnan(p), s = 'p = n/a'; elseif p < .001, s = 'p < .001'; else, s = sprintf('p = %.3f', p); end
end

function s = fbf(b)
if isnan(b), s = 'n/a'; elseif b >= 100, s = sprintf('%.0f', b); elseif b >= 10, s = sprintf('%.1f', b); else, s = sprintf('%.2f', b); end
end
