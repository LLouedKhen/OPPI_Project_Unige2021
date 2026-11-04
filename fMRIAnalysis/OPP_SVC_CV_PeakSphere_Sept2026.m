%% OPP_SVC_CV_PeakSphere_Sept2026.m
% =========================================================================
% Effect sizes at the SVC locus, without circularity.
%
% The SVC results test the peak voxel inside each a priori mask. A mask-mean
% beta is a different quantity (it averages every voxel in the mask) and
% does not belong next to an SVC peak. This script produces the matching
% effect size by leave-one-subject-out (LOSO) peak selection:
%
%   for each contrast x mask x subject s
%       1. group t-map inside the mask from the other 32 subjects' con images
%       2. peak of that map
%       3. 6 mm sphere around the peak, intersected with the mask
%       4. mean of subject s's con image inside that sphere
%   -> 33 independent values, tested with a one-sample t test and reported
%      as mean, 95% CI, t(32), p, Cohen's d with noncentral-t CI, and a JZS
%      Bayes factor (r = 0.707). Self-vs-Other differences are run on
%      per-subject difference images (con_O minus con_S) the same way.
%
% Reads the first-level con images used by OPP_SVC_Betas_WholeBrain_June2026.m
% (same contrast numbering) and the masks in ROIsPB/Lat. Corrections: Holm and
% BH-FDR across the primary anatomical family and within functional families,
% per contrast, as before.
%
% Outputs (NewResults/September):
%   CVPeak_EffectSizes_<Model>_Sept2026.csv    full table, incl. consensus peak
%                                               (all 33 subjects) and mean
%                                               distance of LOSO peaks from it
%   CVPeak_ReportingLines_<Model>_Sept2026.txt  paste-ready lines
%
% Reference for the procedure: Kriegeskorte et al. 2009, Nat Neurosci
% (circular analysis); Esterman et al. 2010, NeuroImage (LOSO ROI definition).
% =========================================================================

clear; clc;
spm('Defaults','fMRI');

%% ========== CONFIG ==========
basePath  = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData';
dicomPath = fullfile(basePath, 'Dicom');
roiPath   = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/NewResults/ROIsPB/Lat';
outDir    = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/NewResults/September';
if ~exist(outDir,'dir'), mkdir(outDir); end

OUT_TAG   = 'Sept2026';
SPHERE_MM = 6;          % radius of the sphere around the LOSO peak
ALPHA     = 0.05;
BF_R      = 0.707;
PRIMARY_BASES = {'AIns','ACC','Caud','Put'};

models = {
    'Objective',  'ResultsModelEPRiskRipe0sAllCAT'
    'Subjective', 'ResultsModelSubjective2026'
    };

subjIDs = [103:120, 122:136];
nSubj   = numel(subjIDs);

contrasts = {      % con number, label   (same numbering as the June script)
    23, 'EP_S';     35, 'EP_O'
    25, 'Risk_S';   37, 'Risk_O'
    27, 'Pain_S';   39, 'Pain_O'
    29, 'PainPE_S'; 41, 'PainPE_O'
    31, 'Surp_S';   43, 'Surp_O'
    };
pairs = {          % S, O, label   -> difference images O minus S
    'EP_S','EP_O','EP_OvsS'; 'Risk_S','Risk_O','Risk_OvsS'
    'Pain_S','Pain_O','Pain_OvsS'; 'PainPE_S','PainPE_O','PainPE_OvsS'
    'Surp_S','Surp_O','Surp_OvsS'
    };

%% ========== ROIs ==========
roiFiles = dir(fullfile(roiPath, '*.nii'));
roiFiles = roiFiles(~startsWith({roiFiles.name}, '._'));
nROI = numel(roiFiles);
roiNames = cellfun(@(f) f(1:end-4), {roiFiles.name}, 'UniformOutput', false);
fprintf('%d masks\n', nROI);

%% ========== RUN ==========
for mi = 1:size(models,1)
    modelName = models{mi,1}; firstLvlDir = models{mi,2};
    fprintf('\n%s\n  MODEL %s\n%s\n', repmat('=',1,70), modelName, repmat('=',1,70));

    % reference grid from first subject
    ref = fullfile(dicomPath, sprintf('OPP%d', subjIDs(1)), sprintf('OPP%dImages', subjIDs(1)), firstLvlDir, 'con_0001.nii');
    if ~exist(ref,'file'), fprintf('  no reference con image (%s); model skipped\n', ref); continue; end
    Vref = spm_vol(ref); DIM = Vref.dim; M = Vref.mat;
    [ix, iy, iz] = ndgrid(1:DIM(1), 1:DIM(2), 1:DIM(3));
    XYZmm = M * [ix(:)'; iy(:)'; iz(:)'; ones(1, numel(ix))];   % 4 x nvox
    XYZmm = XYZmm(1:3, :);

    % masks resampled to the con grid (nearest neighbour, as in June)
    masks = cell(nROI,1);
    for r = 1:nROI
        Vroi = spm_vol(fullfile(roiPath, roiFiles(r).name));
        Yroi = spm_read_vols(Vroi); Yroi(~isfinite(Yroi)) = 0; Yroi = Yroi > 0;
        vx = round(Vroi.mat \ [XYZmm; ones(1, size(XYZmm,2))]);
        ok = vx(1,:) >= 1 & vx(1,:) <= size(Yroi,1) & vx(2,:) >= 1 & vx(2,:) <= size(Yroi,2) & vx(3,:) >= 1 & vx(3,:) <= size(Yroi,3);
        m = false(1, size(XYZmm,2));
        lin = sub2ind(size(Yroi), vx(1,ok), vx(2,ok), vx(3,ok));
        m(ok) = Yroi(lin);
        masks{r} = find(m);
        fprintf('  %-34s %5d voxels on con grid\n', roiNames{r}, numel(masks{r}));
    end

    % load all con images: nvox x nSubj per contrast (only voxels in the union of masks)
    allvox = unique([masks{:}]);
    conData = struct();
    for c = 1:size(contrasts,1)
        lab = contrasts{c,2}; D = NaN(numel(allvox), nSubj);
        for s = 1:nSubj
            f = fullfile(dicomPath, sprintf('OPP%d', subjIDs(s)), sprintf('OPP%dImages', subjIDs(s)), firstLvlDir, sprintf('con_%04d.nii', contrasts{c,1}));
            if ~exist(f,'file'), fprintf('  missing %s\n', f); continue; end
            Y = spm_read_vols(spm_vol(f));
            D(:, s) = Y(allvox);
        end
        conData.(lab) = D;
    end
    for p = 1:size(pairs,1)
        conData.(pairs{p,3}) = conData.(pairs{p,2}) - conData.(pairs{p,1});
    end
    labels = [contrasts(:,2)', pairs(:,3)'];

    % LOSO per contrast x ROI
    rows = {};
    for L = 1:numel(labels)
        lab = labels{L}; D = conData.(lab);
        for r = 1:nROI
            [~, idx] = ismember(masks{r}, allvox);       % rows of D inside this mask
            idx = idx(idx > 0);
            if numel(idx) < 5, continue; end
            Dm = D(idx, :); xyz = XYZmm(:, masks{r});
            vals = NaN(nSubj,1); peaks = NaN(3, nSubj);
            for s = 1:nSubj
                others = setdiff(1:nSubj, s);
                X = Dm(:, others); okv = all(isfinite(X), 2);
                if sum(okv) < 5 || ~all(isfinite(Dm(:, s))), continue; end
                mu = mean(X(okv,:), 2); sd = std(X(okv,:), 0, 2); sd(sd == 0) = Inf;
                tmap = mu ./ (sd / sqrt(numel(others)));
                tv = NaN(size(Dm,1),1); tv(okv) = tmap;
                [~, pk] = max(tv);
                peaks(:, s) = xyz(:, pk);
                sph = sum((xyz - xyz(:, pk)).^2, 1) <= SPHERE_MM^2;
                vals(s) = mean(Dm(sph, s), 'omitnan');
            end
            vals = vals(isfinite(vals));
            if numel(vals) < 5, continue; end
            R = one_sample_report(vals, ALPHA, BF_R);
            % consensus peak from all subjects, and LOSO peak stability
            okv = all(isfinite(Dm), 2);
            mu = mean(Dm(okv,:), 2); sd = std(Dm(okv,:), 0, 2); sd(sd == 0) = Inf;
            tv = NaN(size(Dm,1),1); tv(okv) = mu ./ (sd / sqrt(nSubj));
            [tpk, pk] = max(tv); cons = xyz(:, pk);
            pd = sqrt(sum((peaks - cons).^2, 1)); pd = pd(isfinite(pd));
            [cls, fam] = classify_roi(roiNames{r});
            rows(end+1,:) = [{modelName, lab, roiNames{r}, cls, fam, cons(1), cons(2), cons(3), tpk, mean(pd), max(pd)}, struct2cell(R)']; %#ok
            fprintf('  %-12s %-34s consensus [%4.0f %4.0f %4.0f] T=%.2f  CV: M=%+.3f d=%.2f [%.2f,%.2f] p=%.3f BF10=%.2f  peak jitter %.1f mm\n', ...
                lab, roiNames{r}, cons, tpk, R.mean, R.d, R.d_ci_lo, R.d_ci_hi, R.p, R.BF10, mean(pd));
        end
    end

    names = [{'Model','Contrast','ROI','Class','Family','peak_x','peak_y','peak_z','peak_T_all','LOSO_peak_meanDist_mm','LOSO_peak_maxDist_mm'}, fieldnames(R)'];
    T = cell2table(rows, 'VariableNames', names);
    T.p_holm = nan(height(T),1); T.p_fdr = nan(height(T),1);
    for cn = unique(T.Contrast)'
        m = strcmp(T.Contrast, cn{1}) & strcmp(T.Class, 'primary');
        if any(m), T.p_holm(m) = holm(T.p(m)); T.p_fdr(m) = bh_fdr(T.p(m)); end
        for fm = unique(T.Family(strcmp(T.Contrast, cn{1}) & strcmp(T.Class,'functional')))'
            m = strcmp(T.Contrast, cn{1}) & strcmp(T.Class,'functional') & strcmp(T.Family, fm{1});
            if any(m), T.p_holm(m) = holm(T.p(m)); T.p_fdr(m) = bh_fdr(T.p(m)); end
        end
    end
    csvOut = fullfile(outDir, sprintf('CVPeak_EffectSizes_%s_%s.csv', modelName, OUT_TAG));
    writetable(T, csvOut); fprintf('Saved: %s\n', csvOut);

    txtOut = fullfile(outDir, sprintf('CVPeak_ReportingLines_%s_%s.txt', modelName, OUT_TAG));
    fid = fopen(txtOut, 'w');
    fprintf(fid, 'Cross-validated (leave-one-subject-out) %d mm peak-sphere effect sizes, model %s. Two-tailed, alpha = %.2f. d = Cohen''s d (dz for O-S differences). BF10 = JZS, r = %.3f.\n\n', SPHERE_MM, modelName, ALPHA, BF_R);
    for cn = unique(T.Contrast, 'stable')'
        fprintf(fid, '--- %s ---\n', cn{1});
        for i = find(strcmp(T.Contrast, cn{1}))'
            fprintf(fid, '%-34s  peak [%.0f %.0f %.0f] T(32) = %.2f; CV sphere: M = %+.3f, 95%% CI [%+.3f, %+.3f], t(%d) = %.2f, %s, d = %.2f, 95%% CI [%.2f, %.2f], BF10 = %s (BF01 = %s), p_fdr = %s\n', ...
                T.ROI{i}, T.peak_x(i), T.peak_y(i), T.peak_z(i), T.peak_T_all(i), T.mean(i), T.ci_lo(i), T.ci_hi(i), T.df(i), T.t(i), fp(T.p(i)), ...
                T.d(i), T.d_ci_lo(i), T.d_ci_hi(i), fbf(T.BF10(i)), fbf(1/T.BF10(i)), fp(T.p_fdr(i)));
        end
        fprintf(fid, '\n');
    end
    fclose(fid); fprintf('Saved: %s\n', txtOut);
end
fprintf('\nDONE\n');

%% ==================== LOCAL FUNCTIONS ====================
function R = one_sample_report(v, alpha, r)
v = v(:); n = numel(v); df = n - 1;
m = mean(v); s = std(v); se = s / sqrt(n); tc = tinv(1 - alpha/2, df);
[~, p, ~, st] = ttest(v); d = m / s;
try
    dlo = fzero(@(nc) nctcdf(st.tstat, df, nc) - (1 - alpha/2), st.tstat - 3) / sqrt(n);
    dhi = fzero(@(nc) nctcdf(st.tstat, df, nc) - alpha/2,       st.tstat + 3) / sqrt(n);
catch
    sed = sqrt(1/n + d^2/(2*n)); dlo = d - tc*sed; dhi = d + tc*sed;
end
R = struct('n', n, 'mean', m, 'sd', s, 'se', se, 'ci_lo', m - tc*se, 'ci_hi', m + tc*se, ...
           't', st.tstat, 'df', df, 'p', p, 'd', d, 'd_ci_lo', dlo, 'd_ci_hi', dhi, ...
           'BF10', jzs_bf10(st.tstat, n, r));
end

function bf = jzs_bf10(t, n, r)
nu = n - 1;
h = @(g) (1 + n*g).^(-1/2) .* (1 + t^2 ./ ((1 + n*g)*nu)).^(-(nu+1)/2) ...
         .* (r^2/2)^(1/2) / gamma(1/2) .* g.^(-3/2) .* exp(-r^2 ./ (2*g));
num = integral(h, 0, Inf, 'RelTol', 1e-8, 'AbsTol', 1e-12);
den = (1 + t^2/nu)^(-(nu+1)/2);
bf = num / den;
end

function [cls, fam] = classify_roi(nm)
if contains(nm, 'Preuschoff', 'IgnoreCase', true), cls = 'functional'; fam = 'Preuschoff';
elseif contains(nm, 'Surp_CC', 'IgnoreCase', true), cls = 'functional'; fam = 'SurpCC';
elseif contains(nm, 'Surp', 'IgnoreCase', true), cls = 'functional'; fam = 'Surp8mm';
else
    base = regexprep(nm, '_[LR]$', '');
    if ismember(base, {'AIns','ACC','Caud','Put'}), cls = 'primary'; fam = base;
    else, cls = 'other'; fam = nm; end
end
end

function ph = holm(p)
p = p(:); m = numel(p); [ps, ord] = sort(p);
adj = cummax(ps .* (m:-1:1)'); adj = min(adj, 1);
ph = nan(size(p)); ph(ord) = adj;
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
