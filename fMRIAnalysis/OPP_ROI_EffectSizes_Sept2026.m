%% OPP_ROI_EffectSizes_Sept2026.m
% =========================================================================
% Communications Psychology reporting layer for the ROI results and the
% Prelec fits. No re-extraction: reads the per-ROI raw beta tables written
% by OPP_SVC_Betas_WholeBrain_June2026.m
%     NewResults/June/Betas_raw_<Model>_<ROI>_June2026.csv
% (subjects x contrasts: EP_S EP_O Risk_S Risk_O Pain_S Pain_O PainPE_S
%  PainPE_O Surp_S Surp_O) and PrelecModelResults2026.mat.
%
% For every contrast x ROI it reports, in the journal's format:
%   mean beta, SD, 95% CI, t(df), p (two-tailed), Cohen's d with 95% CI,
%   and a JZS Bayes factor (BF10; BF01 = 1/BF10 for the null claims).
% For every Self-vs-Other pair it reports the paired test the same way
% (mean difference, CI, t(df), p, dz with CI, BF10). Direction is O minus S,
% so a positive difference = larger for Other.
% Corrections: Holm and BH-FDR across the primary anatomical family
% (AIns/ACC/Caud/Put, L+R) and within each functional family (Preuschoff,
% SurpCC, Surp8mm), per contrast, as in June. Unadjusted p is kept too.
%
% Outputs (NewResults/September):
%   ROI_EffectSizes_<Model>_Sept2026.csv       full table
%   ROI_ReportingLines_<Model>_Sept2026.txt    paste-ready sentences
%   Prelec_Reporting_Sept2026.txt              alpha vs 1, theta S vs O
%
% Everything is base MATLAB + Statistics Toolbox (ttest, tinv, integral).
% Bayes factor: JZS one-sample/paired t with Cauchy prior scale r = 0.707
% (Rouder et al., 2009), computed by numerical integration below.
% =========================================================================

clear; clc;

%% ========== CONFIG ==========
juneDir  = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/NewResults/June';
outDir   = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/NewResults/September';
behavDir = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData/Behavioral';
if ~exist(outDir,'dir'), mkdir(outDir); end

IN_TAG   = 'June2026';
OUT_TAG  = 'Sept2026';
MODELS   = {'Objective', 'Subjective'};   % Objective is the reported one
BF_R     = 0.707;                          % Cauchy prior scale
ALPHA    = 0.05;

pairs = {   % S column, O column, label
    'EP_S',     'EP_O',     'EP_OvsS'
    'Risk_S',   'Risk_O',   'Risk_OvsS'
    'Pain_S',   'Pain_O',   'Pain_OvsS'
    'PainPE_S', 'PainPE_O', 'PainPE_OvsS'
    'Surp_S',   'Surp_O',   'Surp_OvsS'
    };

%% ========== ROI TABLES ==========
for mi = 1:numel(MODELS)
    modelName = MODELS{mi};
    files = dir(fullfile(juneDir, sprintf('Betas_raw_%s_*_%s.csv', modelName, IN_TAG)));
    files = files(~startsWith({files.name}, '._'));
    if isempty(files)
        fprintf('No Betas_raw files for %s in %s\n', modelName, juneDir); continue
    end
    fprintf('\n%s\n  MODEL %s: %d ROI files\n%s\n', repmat('=',1,70), modelName, numel(files), repmat('=',1,70));

    rows = {};
    for f = 1:numel(files)
        fn  = files(f).name;
        roi = regexprep(fn, sprintf('^Betas_raw_%s_(.*)_%s\\.csv$', modelName, IN_TAG), '$1');
        [cls, fam] = classify_roi(roi);
        T = readtable(fullfile(juneDir, fn));
        cons = setdiff(T.Properties.VariableNames, {'Subject'}, 'stable');

        % one-sample per contrast
        for c = 1:numel(cons)
            v = T.(cons{c}); v = v(isfinite(v));
            if numel(v) < 5, continue; end
            R = one_sample_report(v, ALPHA, BF_R);
            rows(end+1,:) = [{modelName, roi, cls, fam, cons{c}, 'one-sample'}, struct2cell(R)']; %#ok
        end
        % paired O minus S
        for p = 1:size(pairs,1)
            if ~ismember(pairs{p,1}, cons) || ~ismember(pairs{p,2}, cons), continue; end
            d = T.(pairs{p,2}) - T.(pairs{p,1}); d = d(isfinite(d));
            if numel(d) < 5, continue; end
            R = one_sample_report(d, ALPHA, BF_R);
            rows(end+1,:) = [{modelName, roi, cls, fam, pairs{p,3}, 'paired O-S'}, struct2cell(R)']; %#ok
        end
    end

    names = [{'Model','ROI','Class','Family','Contrast','Test'}, fieldnames(R)'];
    Tout = cell2table(rows, 'VariableNames', names);

    % corrections per contrast within family
    Tout.p_holm = nan(height(Tout),1); Tout.p_fdr = nan(height(Tout),1);
    for cn = unique(Tout.Contrast)'
        m = strcmp(Tout.Contrast, cn{1}) & strcmp(Tout.Class, 'primary');
        if any(m), Tout.p_holm(m) = holm(Tout.p(m)); Tout.p_fdr(m) = bh_fdr(Tout.p(m)); end
        for fm = unique(Tout.Family(strcmp(Tout.Contrast, cn{1}) & strcmp(Tout.Class,'functional')))'
            m = strcmp(Tout.Contrast, cn{1}) & strcmp(Tout.Class,'functional') & strcmp(Tout.Family, fm{1});
            if any(m), Tout.p_holm(m) = holm(Tout.p(m)); Tout.p_fdr(m) = bh_fdr(Tout.p(m)); end
        end
    end

    csvOut = fullfile(outDir, sprintf('ROI_EffectSizes_%s_%s.csv', modelName, OUT_TAG));
    writetable(Tout, csvOut);
    fprintf('Saved: %s\n', csvOut);

    % paste-ready lines
    txtOut = fullfile(outDir, sprintf('ROI_ReportingLines_%s_%s.txt', modelName, OUT_TAG));
    fid = fopen(txtOut, 'w');
    fprintf(fid, 'ROI reporting lines, model %s. Two-tailed, alpha = %.2f. d = Cohen''s d (paired: dz). BF10 = JZS Bayes factor, r = %.3f.\n', modelName, ALPHA, BF_R);
    fprintf(fid, 'p_fdr / p_holm corrected across the family listed (primary = 8 anatomical ROIs; functional families separately).\n\n');
    for cn = unique(Tout.Contrast, 'stable')'
        fprintf(fid, '--- %s ---\n', cn{1});
        m = find(strcmp(Tout.Contrast, cn{1}));
        for i = m'
            fprintf(fid, '%-34s  M = %+.3f, 95%% CI [%+.3f, %+.3f], t(%d) = %.2f, %s, d = %.2f, 95%% CI [%.2f, %.2f], BF10 = %s (BF01 = %s), p_fdr = %s, p_holm = %s\n', ...
                Tout.ROI{i}, Tout.mean(i), Tout.ci_lo(i), Tout.ci_hi(i), Tout.df(i), Tout.t(i), fp(Tout.p(i)), ...
                Tout.d(i), Tout.d_ci_lo(i), Tout.d_ci_hi(i), fbf(Tout.BF10(i)), fbf(1/Tout.BF10(i)), fp(Tout.p_fdr(i)), fp(Tout.p_holm(i)));
        end
        fprintf(fid, '\n');
    end
    fclose(fid);
    fprintf('Saved: %s\n', txtOut);
    type(txtOut);
end

%% ========== PRELEC ==========
pf = fullfile(behavDir, 'PrelecModelResults2026.mat');
if exist(pf, 'file')
    P = load(pf);
    txtOut = fullfile(outDir, sprintf('Prelec_Reporting_%s.txt', OUT_TAG));
    fid = fopen(txtOut, 'w');
    fprintf(fid, 'Prelec bid model: alpha per target, tested against 1 (no distortion). Two-tailed. Alpha = 1 means w(p) = p.\n');
    lab = {'Self', 'Other'};
    for t = 1:2
        a = P.alphaBid(:,t); a = a(isfinite(a));
        R = one_sample_report(a - 1, ALPHA, BF_R);
        fprintf(fid, 'alpha %-5s (n = %d): M = %.3f, SD = %.3f, 95%% CI [%.3f, %.3f]; vs 1: t(%d) = %.2f, %s, d = %.2f [%.2f, %.2f], BF10 = %s, BF01 = %s\n', ...
            lab{t}, numel(a), mean(a), std(a), R.ci_lo+1, R.ci_hi+1, R.df, R.t, fp(R.p), R.d, R.d_ci_lo, R.d_ci_hi, fbf(R.BF10), fbf(1/R.BF10));
    end
    ok = all(isfinite(P.alphaBid), 2);
    R = one_sample_report(P.alphaBid(ok,2) - P.alphaBid(ok,1), ALPHA, BF_R);
    fprintf(fid, 'alpha Other minus Self (n = %d): M = %+.3f, 95%% CI [%+.3f, %+.3f], t(%d) = %.2f, %s, dz = %.2f [%.2f, %.2f], BF10 = %s\n', ...
        sum(ok), R.mean, R.ci_lo, R.ci_hi, R.df, R.t, fp(R.p), R.d, R.d_ci_lo, R.d_ci_hi, fbf(R.BF10));
    % model comparison: AIC full (5 params) vs null (4 params), bid model
    if isfield(P, 'allNLL') && isfield(P, 'allNLL_null')
        for t = 1:2
            nll = P.allNLL(:,t); nll0 = P.allNLL_null(:,t); ok = isfinite(nll) & isfinite(nll0);
            aicF = 2*5 + 2*nll(ok); aic0 = 2*4 + 2*nll0(ok);
            fprintf(fid, 'Bid model %-5s: AIC full < AIC null (alpha = 1) in %d/%d participants; mean dAIC (null - full) = %+.2f\n', ...
                lab{t}, sum(aicF < aic0), sum(ok), mean(aic0 - aicF));
        end
    end
    if isfield(P, 'thetaChoice')
        ok = all(isfinite(P.thetaChoice), 2);
        R = one_sample_report(P.thetaChoice(ok,2) - P.thetaChoice(ok,1), ALPHA, BF_R);
        fprintf(fid, 'theta (risk attitude, choice model) Other minus Self (n = %d): M = %+.3f, 95%% CI [%+.3f, %+.3f], t(%d) = %.2f, %s, dz = %.2f [%.2f, %.2f], BF10 = %s\n', ...
            sum(ok), R.mean, R.ci_lo, R.ci_hi, R.df, R.t, fp(R.p), R.d, R.d_ci_lo, R.d_ci_hi, fbf(R.BF10));
    end
    fclose(fid);
    fprintf('Saved: %s\n', txtOut); type(txtOut);
else
    fprintf('PrelecModelResults2026.mat not found in %s; Prelec block skipped.\n', behavDir);
end

fprintf('\nDONE\n');

%% ==================== LOCAL FUNCTIONS ====================
function R = one_sample_report(v, alpha, r)
% mean, SD, CI, t(df), p, Cohen's d with CI, JZS BF10 for a one-sample test vs 0
v = v(:); n = numel(v); df = n - 1;
m = mean(v); s = std(v); se = s / sqrt(n);
tc = tinv(1 - alpha/2, df);
[~, p, ~, st] = ttest(v);
d = m / s;
% CI on d via the noncentral-t pivot (exact), falling back to the large-sample
% approximation if the root finder fails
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
% Rouder et al. (2009) JZS Bayes factor, one-sample t, Cauchy(0, r) prior on d
nu = n - 1;
% integrate over g with the inverse-gamma(1/2, r^2/2) prior density
h = @(g) (1 + n*g).^(-1/2) .* (1 + t^2 ./ ((1 + n*g)*nu)).^(-(nu+1)/2) ...
         .* (r^2/2)^(1/2) / gamma(1/2) .* g.^(-3/2) .* exp(-r^2 ./ (2*g));
num = integral(h, 0, Inf, 'RelTol', 1e-8, 'AbsTol', 1e-12);
den = (1 + t^2/nu)^(-(nu+1)/2);
bf = num / den;
end

function [cls, fam] = classify_roi(nm)
if contains(nm, 'Preuschoff', 'IgnoreCase', true)
    cls = 'functional'; fam = 'Preuschoff';
elseif contains(nm, 'Surp_CC', 'IgnoreCase', true)
    cls = 'functional'; fam = 'SurpCC';
elseif contains(nm, 'Surp', 'IgnoreCase', true)
    cls = 'functional'; fam = 'Surp8mm';
else
    base = regexprep(nm, '_[LR]$', '');
    if ismember(base, {'AIns','ACC','Caud','Put'})
        cls = 'primary'; fam = base;
    else
        cls = 'other'; fam = nm;
    end
end
end

function ph = holm(p)
p = p(:); m = numel(p); [ps, ord] = sort(p);
adj = cummax(ps .* (m:-1:1)'); adj = min(adj, 1);
ph = nan(size(p)); ph(ord) = adj;
end

function q = bh_fdr(p)
p = p(:); m = numel(p); [ps, ord] = sort(p);
adj = ps .* m ./ (1:m)'; adj = min(adj, 1);
adj = flipud(cummin(flipud(adj)));
q = nan(size(p)); q(ord) = adj;
end

function s = fp(p)
if isnan(p), s = 'p = n/a';
elseif p < .001, s = 'p < .001';
else, s = sprintf('p = %.3f', p); end
end

function s = fbf(b)
if isnan(b), s = 'n/a';
elseif b >= 100, s = sprintf('%.0f', b);
elseif b >= 10, s = sprintf('%.1f', b);
else, s = sprintf('%.2f', b); end
end
