%% OPP_GLME_Reporting_Sept2026.m
% =========================================================================
% Re-fits the three mixed-effects models of Figure 2B-D from the long table
% BehavioralDataOPPI_20250206.csv and writes every coefficient in the
% Communications Psychology format: estimate, SE, 95% CI, t(df), p, plus an
% odds ratio (with CI) for the binomial model and marginal / conditional R2
% (Nakagawa & Schielzeth) for each model.
%
% Models (predictor sets read off Figure 2; random intercept per subject):
%   M1 choices ~ EP1*target + Risk1*target + choiceRT*target + Gender + (1|subject)   binomial, logit
%   M2 bids    ~ EP1*target + Risk1*target + choices*target + bidRT*target + Gender + (1|subject)
%   M3 ratings ~ painO*target + PainPE*target + Surp*target + bids*target + Gender + (1|subject)
%   M3orth     same as M3 with PainPE_orth (PE orthogonalized to delivered pain)
%   M3EP2      same as M3 with EP2 in place of PainPE (PE = painO - EP2, so
%              with painO in the model the two are the same test, sign flipped)
%
% EP1, Risk1, EP2, PainPE, Surp are already z-scored in the CSV; bids, painO
% and ratings are raw. target: 0 = self, 1 = other. Gender as nuisance.
%
% Outputs (NewResults/September):
%   GLME_Coefficients_Sept2026.csv     all models, all terms
%   GLME_ReportingLines_Sept2026.txt   paste-ready lines + R2 + fit info
%
% Check before trusting: CHOICE_SURE_CODE below. The paper reports
% "higher likelihood of sure-option selection"; set which value of
% 'choices' is the sure option (the script prints the sure rate per target
% so you can match it against what you know).
% =========================================================================

clear; clc;

%% ========== CONFIG ==========
csvFile = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData/Behavioral/BehavioralDataOPPI_20250206.csv';
outDir  = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/NewResults/September';
if ~exist(outDir,'dir'), mkdir(outDir); end
OUT_TAG = 'Sept2026';
CHOICE_SURE_CODE = 1;          % value of 'choices' that means the SURE option
RANDOM = '(1|subject)';        % change to e.g. '(1 + target|subject)' if that is what was fit
ALPHA = 0.05;

%% ========== DATA ==========
D = readtable(csvFile);
D.subject = categorical(D.subject);
D.sure = double(D.choices == CHOICE_SURE_CODE);
fprintf('N trials = %d, N subjects = %d\n', height(D), numel(categories(D.subject)));
fprintf('Sure-option rate: self %.3f, other %.3f  (CHOICE_SURE_CODE = %d)\n', ...
    mean(D.sure(D.target==0)), mean(D.sure(D.target==1)), CHOICE_SURE_CODE);
if any(D.Age < 18)
    fprintf('WARNING: Age < 18 in %d rows (min %.1f); check the Age column.\n', sum(D.Age<18), min(D.Age));
end
fprintf('r(PainPE, painO) = %.3f; r(PainPE_orth, painO) = %.3f; r(EP2, painO) = %.3f\n', ...
    corr(D.PainPE, D.painO), corr(D.PainPE_orth, D.painO), corr(D.EP2, D.painO));

%% ========== MODELS ==========
models = {
 'M1_choices', 'sure',    ['sure ~ EP1*target + Risk1*target + choiceRT*target + Gender + ' RANDOM],           'binomial'
 'M2_bids',    'bids',    ['bids ~ EP1*target + Risk1*target + sure*target + bidRT*target + Gender + ' RANDOM],  'normal'
 'M3_ratings', 'ratings', ['ratings ~ painO*target + PainPE*target + Surp*target + bids*target + Gender + ' RANDOM], 'normal'
 'M3_ratings_PEorth', 'ratings', ['ratings ~ painO*target + PainPE_orth*target + Surp*target + bids*target + Gender + ' RANDOM], 'normal'
 'M3_ratings_EP2',    'ratings', ['ratings ~ painO*target + EP2*target + Surp*target + bids*target + Gender + ' RANDOM], 'normal'
};

rows = {};
fid = fopen(fullfile(outDir, sprintf('GLME_ReportingLines_%s.txt', OUT_TAG)), 'w');
fprintf(fid, 'Mixed-effects models, %s. Two-tailed, alpha = %.2f. Random effects: %s. Satterthwaite df not available in fitglme; df are residual df as reported by fitglme.\n', ...
    datestr(now, 'yyyy-mm-dd'), ALPHA, RANDOM);
fprintf(fid, 'M1: coefficients on the logit scale, OR = exp(b). EP1, Risk1, PainPE, Surp, EP2 are z-scored; bids, painO, ratings raw. target 0 = self, 1 = other.\n\n');

for m = 1:size(models,1)
    name = models{m,1}; formula = models{m,3}; dist = models{m,4};
    fprintf('\n=== %s ===\n%s\n', name, formula);
    if strcmp(dist, 'binomial')
        mdl = fitglme(D, formula, 'Distribution', 'Binomial', 'Link', 'logit', 'FitMethod', 'Laplace');
    else
        mdl = fitglme(D, formula, 'Distribution', 'Normal', 'FitMethod', 'REMPL');
    end
    disp(mdl.Coefficients);

    C  = mdl.Coefficients;
    CI = coefCI(mdl, 'Alpha', ALPHA);
    R2 = nakagawa_r2(mdl, D, models{m,2}, dist);

    fprintf(fid, '--- %s ---\n%s\n', name, formula);
    fprintf(fid, 'N obs = %d, N subjects = %d, AIC = %.1f, BIC = %.1f, logLik = %.1f\n', ...
        mdl.NumObservations, numel(categories(D.subject)), mdl.ModelCriterion.AIC, mdl.ModelCriterion.BIC, mdl.LogLikelihood);
    fprintf(fid, 'R2 marginal = %.3f, R2 conditional = %.3f; random-intercept SD = %.3f', R2.marginal, R2.conditional, sqrt(R2.var_rand));
    if strcmp(dist,'normal'), fprintf(fid, ', residual SD = %.3f', sqrt(R2.var_resid)); end
    fprintf(fid, '\n');
    for i = 1:height(C)
        term = C.Name{i}; b = C.Estimate(i); se = C.SE(i); t = C.tStat(i); df = C.DF(i); p = C.pValue(i);
        lo = CI(i,1); hi = CI(i,2);
        if strcmp(dist, 'binomial')
            line = sprintf('%-22s b = %+.3f, SE = %.3f, 95%% CI [%+.3f, %+.3f], OR = %.2f, 95%% CI [%.2f, %.2f], t(%d) = %.2f, %s', ...
                term, b, se, lo, hi, exp(b), exp(lo), exp(hi), df, t, fp(p));
            orv = exp(b); orlo = exp(lo); orhi = exp(hi);
        else
            line = sprintf('%-22s b = %+.3f, SE = %.3f, 95%% CI [%+.3f, %+.3f], t(%d) = %.2f, %s', ...
                term, b, se, lo, hi, df, t, fp(p));
            orv = NaN; orlo = NaN; orhi = NaN;
        end
        fprintf(fid, '%s\n', line); fprintf('%s\n', line);
        rows(end+1,:) = {name, term, b, se, lo, hi, t, df, p, orv, orlo, orhi, R2.marginal, R2.conditional}; %#ok
    end
    fprintf(fid, '\n');
end
fclose(fid);

T = cell2table(rows, 'VariableNames', {'Model','Term','Estimate','SE','CI_lo','CI_hi','t','df','p','OR','OR_lo','OR_hi','R2_marginal','R2_conditional'});
writetable(T, fullfile(outDir, sprintf('GLME_Coefficients_%s.csv', OUT_TAG)));
fprintf('\nSaved to %s\n', outDir);

%% ==================== LOCAL FUNCTIONS ====================
function R = nakagawa_r2(mdl, D, yname, dist)
% Nakagawa & Schielzeth (2013) marginal / conditional R2 for a random-intercept model.
% var_fixed = variance of the fixed-effect linear predictor; var_rand = intercept
% variance; var_resid = residual variance (normal) or pi^2/3 (binomial logit).
X = designMatrix(mdl, 'Fixed');
vf = var(X * fixedEffects(mdl));
[~, ~, stats] = covarianceParameters(mdl);
vr = 0;
for k = 1:numel(stats)
    s = stats{k};
    if istable(s) && all(ismember({'Name1','Name2','Estimate'}, s.Properties.VariableNames))
        for j = 1:height(s)
            if strcmp(char(s.Name1(j)), char(s.Name2(j)))   % variance terms only (Type = std)
                vr = vr + s.Estimate(j)^2;
            end
        end
    end
end
if strcmp(dist, 'binomial'), ve = pi^2/3; else, ve = mdl.Dispersion; end
R = struct('var_fixed', vf, 'var_rand', vr, 'var_resid', ve, ...
           'marginal', vf/(vf+vr+ve), 'conditional', (vf+vr)/(vf+vr+ve));
end

function s = fp(p)
if isnan(p), s = 'p = n/a';
elseif p < .001, s = 'p < .001';
else, s = sprintf('p = %.3f', p); end
end
