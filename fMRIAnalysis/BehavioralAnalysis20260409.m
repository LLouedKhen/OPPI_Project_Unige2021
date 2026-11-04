%% SubjectivePrelecModels.m
%
% Fits Prelec probability weighting to bids using fminsearch (base MATLAB).
% No toolboxes required.
%
% What the Prelec function does:
%   w(p) = exp( -(-log(p))^alpha )
%   It transforms objective probability p into subjective decision weight w.
%   alpha = 1 means no distortion (w = p, objective = subjective).
%   alpha < 1 means overweighting small probabilities (typical finding).
%   alpha > 1 means overweighting large probabilities.
%
% What we fit per subject per target:
%   Bid = b0 + b1 * w(p)*pain + b2 * w(p)*pain^2*(1-w(p)) + noise
%   i.e. bids are predicted by subjective expected pain and subjective risk.
%   Free parameters: alpha, b0, b1, b2, sigma (noise).
%   Fit by minimizing negative log-likelihood (Gaussian noise assumption).
%
% fminsearch is unconstrained, so we use parameter transforms:
%   alpha = 0.1 + 2.9 * sigmoid(x)   -> keeps alpha in [0.1, 3.0]
%   sigma = exp(x)                    -> keeps sigma positive
%   b0, b1, b2 are unconstrained
%
% =========================================================================

clear; clc;

dataPath = '/Volumes/T7 Shield/UniGe_ToPLaB/Recovered/ImagingData/Behavioral';
cd(dataPath);
load('AllSubject_Behavioral2024.mat');

nSubj = length(allSubjects);
oppmIDs = [103:120, 122:136];  % 33 subjects, skipping OPPM121

%% ========== QUICK SANITY CHECK ==========
% Verify fminsearch works at all before the big loop
fprintf('Testing fminsearch... ');
[xtest, ftest] = fminsearch(@(x) x(1)^2 + x(2)^2, [3, 4]);
fprintf('OK (found minimum at [%.2f, %.2f])\n\n', xtest(1), xtest(2));

%% ========== FIT PRELEC ALPHA TO BIDS ==========

alphaBid    = NaN(nSubj, 2);  % column 1=self, 2=other
allParams   = NaN(nSubj, 2, 5);
allNLL      = NaN(nSubj, 2);
allNLL_null = NaN(nSubj, 2);

nRestarts = 20;
opts = optimset('MaxFunEvals', 5000, 'MaxIter', 3000, 'Display', 'off', 'TolFun', 1e-8);

for i = 1:nSubj
    for t = 1:2
        if t == 1, S = allSubjects(i).self; else, S = allSubjects(i).other; end

        p1   = double(S.pPain(:));
        pain = double(S.Pain(:));
        bids = double(S.Bids(:));
        ch   = double(S.Choice(:));

        % Remove no-response trials
        valid = ch ~= -1;
        p1 = p1(valid); pain = pain(valid); bids = bids(valid);

        if max(bids) == 0
            fprintf('Subj %2d %-5s: bids all zero, skip\n', i, tlab(t));
            continue
        end

        % --- Full model: fit alpha + b0 + b1 + b2 + sigma ---
        bestNLL = Inf;
        bestX = [];

        for r = 1:nRestarts
            x0 = randn(1, 5) * 0.5;  % start near zero in transformed space

            [xOpt, fVal, exitflag] = fminsearch( ...
                @(x) nll_bid_full(x, p1, pain, bids), x0, opts);

            if isfinite(fVal) && fVal < bestNLL
                bestNLL = fVal;
                bestX = xOpt;
            end
        end

        if isempty(bestX)
            fprintf('Subj %2d %-5s: fit failed\n', i, tlab(t));
            continue
        end

        params = back_transform(bestX);
        alphaBid(i, t) = params(1);
        allParams(i, t, :) = params;
        allNLL(i, t) = bestNLL;

        % --- Null model: alpha = 1, fit only b0, b1, b2, sigma ---
        bestNLL0 = Inf;
        for r = 1:nRestarts
            x0 = randn(1, 4) * 0.5;
            [~, fVal] = fminsearch( ...
                @(x) nll_bid_alpha1(x, p1, pain, bids), x0, opts);
            if isfinite(fVal) && fVal < bestNLL0
                bestNLL0 = fVal;
            end
        end
        allNLL_null(i, t) = bestNLL0;

        fprintf('Subj %2d %-5s: alpha=%.3f  b_ep=%.2f  b_risk=%.2f  NLL=%.1f  null=%.1f\n', ...
            i, tlab(t), params(1), params(3), params(4), bestNLL, bestNLL0);
    end
end

%% ========== SUMMARY ==========
fprintf('\n========== FIT SUMMARY ==========\n');
fprintf('Alphas recovered: %d / %d\n', sum(~isnan(alphaBid(:))), numel(alphaBid));

for t = 1:2
    v = alphaBid(~isnan(alphaBid(:,t)), t);
    if ~isempty(v)
        fprintf('  %-5s: n=%d, median=%.3f, mean=%.3f, [%.3f, %.3f]\n', ...
            tlab(t), length(v), median(v), mean(v), min(v), max(v));
    else
        fprintf('  %-5s: no fits\n', tlab(t));
    end
end

% AIC
AIC_full = 2*5 + 2*allNLL;
AIC_null = 2*4 + 2*allNLL_null;
dAIC = AIC_full - AIC_null;
for t = 1:2
    ok = ~isnan(dAIC(:,t));
    fprintf('  %-5s: subjective AIC wins %d / %d\n', tlab(t), sum(dAIC(ok,t)<0), sum(ok));
end

paired = ~isnan(alphaBid(:,1)) & ~isnan(alphaBid(:,2));
if sum(paired) >= 6
    [p_w, ~] = signrank(alphaBid(paired,1), alphaBid(paired,2));
    fprintf('  Alpha self vs other: Wilcoxon p=%.4f (n=%d)\n', p_w, sum(paired));
end

%% ========== FIT CHOICE MODEL ==========
% Model: P(sure) = sigmoid( beta * (V_sure - V_gamble) )
%   where V = -(sEP + theta * sRisk)
%   Sure option:   keep probability p, reduce pain by 1 level
%   Gamble option:  halve probability to p/2, keep pain
%
% Free parameters:
%   alpha : Prelec curvature (same meaning as bid model)
%   beta  : inverse temperature (how noisy are choices)
%   theta : risk attitude (positive = risk averse, weighs risk more)
%
% This is the model that gives us the theta self-vs-other comparison.
% Subjects who always chose the same option cannot be fitted.

fprintf('\n========== CHOICE MODEL ==========\n');

alphaChoice = NaN(nSubj, 2);
betaChoice  = NaN(nSubj, 2);
thetaChoice = NaN(nSubj, 2);
choiceNLL   = NaN(nSubj, 2);
choiceNLL_null = NaN(nSubj, 2);

for i = 1:nSubj
    for t = 1:2
        if t == 1, S = allSubjects(i).self; else, S = allSubjects(i).other; end

        p1      = double(S.pPain(:));
        pain    = double(S.Pain(:));
        choices = double(S.Choice(:));   % 1=sure, 0=gamble, -1=no response

        % Remove no-response trials
        valid = choices ~= -1;
        p1 = p1(valid); pain = pain(valid); choices = choices(valid);

        % Need variability in choices to fit
        if length(unique(choices)) < 2
            fprintf('Subj %2d %-5s: no choice variability, skip\n', i, tlab(t));
            continue
        end

        nTrials = length(choices);

        % --- Full model: alpha, beta, theta ---
        bestNLL = Inf;
        bestX = [];

        for r = 1:nRestarts
            x0 = randn(1,3) * 0.5;
            [xOpt, fVal, ef] = fminsearch( ...
                @(x) nll_choice_full(x, p1, pain, choices), x0, opts);
            if isfinite(fVal) && fVal < bestNLL
                bestNLL = fVal;
                bestX = xOpt;
            end
        end

        if isempty(bestX)
            fprintf('Subj %2d %-5s: choice fit failed\n', i, tlab(t));
            continue
        end

        % Back-transform
        cp = choice_back_transform(bestX);
        alphaChoice(i,t) = cp(1);
        betaChoice(i,t)  = cp(2);
        thetaChoice(i,t) = cp(3);
        choiceNLL(i,t)   = bestNLL;

        % --- Null model: alpha=1, theta=0, only beta free ---
        bestNLL0 = Inf;
        for r = 1:nRestarts
            x0 = randn(1,1) * 0.5;
            [~, fVal] = fminsearch( ...
                @(x) nll_choice_null(x, p1, pain, choices), x0, opts);
            if isfinite(fVal) && fVal < bestNLL0
                bestNLL0 = fVal;
            end
        end
        choiceNLL_null(i,t) = bestNLL0;

        fprintf('Subj %2d %-5s: alpha=%.3f  beta=%.2f  theta=%.3f  NLL=%.1f  null=%.1f\n', ...
            i, tlab(t), cp(1), cp(2), cp(3), bestNLL, bestNLL0);
    end
end

%% ========== CHOICE MODEL SUMMARY ==========
fprintf('\n========== CHOICE MODEL SUMMARY ==========\n');
fprintf('Fitted: %d / %d\n', sum(~isnan(thetaChoice(:))), numel(thetaChoice));

for t = 1:2
    aV = alphaChoice(~isnan(alphaChoice(:,t)), t);
    tV = thetaChoice(~isnan(thetaChoice(:,t)), t);
    if ~isempty(tV)
        fprintf('  %-5s: n=%d\n', tlab(t), length(tV));
        fprintf('         alpha  median=%.3f [%.3f, %.3f]\n', median(aV), min(aV), max(aV));
        fprintf('         theta  median=%.3f [%.3f, %.3f]  mean=%.3f\n', ...
            median(tV), min(tV), max(tV), mean(tV));
    end
end

% THE KEY TEST: is theta different for self vs other?
pairedC = ~isnan(thetaChoice(:,1)) & ~isnan(thetaChoice(:,2));
if sum(pairedC) >= 6
    tS = thetaChoice(pairedC, 1);
    tO = thetaChoice(pairedC, 2);
    [p_theta, ~] = signrank(tS, tO);
    fprintf('\n  >>> THETA self vs other: Wilcoxon p=%.4f (n=%d) <<<\n', p_theta, sum(pairedC));
    fprintf('      Self  median=%.3f  mean=%.3f\n', median(tS), mean(tS));
    fprintf('      Other median=%.3f  mean=%.3f\n', median(tO), mean(tO));
end

% AIC for choice model
cAIC_full = 2*3 + 2*choiceNLL;
cAIC_null = 2*1 + 2*choiceNLL_null;
cdAIC = cAIC_full - cAIC_null;
for t = 1:2
    ok = ~isnan(cdAIC(:,t));
    fprintf('  %-5s: choice AIC wins %d / %d\n', tlab(t), sum(cdAIC(ok,t)<0), sum(ok));
end

%% ========== GENERATE REGRESSORS + COMPARE ==========
fprintf('\n========== REGRESSORS ==========\n');

corrEP   = NaN(nSubj, 2);
corrRisk = NaN(nSubj, 2);
madEP    = NaN(nSubj, 2);
madRisk  = NaN(nSubj, 2);

for i = 1:nSubj
    for t = 1:2
        if t==1, S=allSubjects(i).self; else, S=allSubjects(i).other; end

        % Filter out no-response trials (Choice == -1) to match 2024 regressors
        valid = double(S.Choice(:)) ~= -1;

        p1v  = double(S.pPain(valid));   pain1 = double(S.Pain(valid));
        p2v  = double(S.pPain2(valid));  pain2 = double(S.Pain2(valid));
        pOut = double(S.PainOutcome(valid));

        a = alphaBid(i,t);
        if isnan(a), a = 1.0; end

        % Objective
        oEP1 = p1v.*pain1;           oR1 = p1v.*(pain1.^2).*(1-p1v);
        oEP2 = p2v.*pain2;           oR2 = p2v.*(pain2.^2).*(1-p2v);
        oPE  = pOut - oEP2;          oSu = oPE.^2 - oR2;

        % Subjective
        w1 = prelec_w(p1v, a);       w2 = prelec_w(p2v, a);
        sEP1 = w1.*pain1;            sR1 = w1.*(pain1.^2).*(1-w1);
        sEP2 = w2.*pain2;            sR2 = w2.*(pain2.^2).*(1-w2);
        sPE  = pOut - sEP2;          sSu = sPE.^2 - sR2;

        corrEP(i,t)   = safe_corr(oEP1, sEP1);
        corrRisk(i,t) = safe_corr(oR1, sR1);
        madEP(i,t)    = mean(abs(oEP1 - sEP1));
        madRisk(i,t)  = mean(abs(oR1 - sR1));

        % Save (only valid trials — matches 2024 onset count)
        oppmStr = sprintf('OPPM%d', oppmIDs(i));
        nValid = sum(valid);
        fprintf('  Subj %2d %-5s: %d valid trials (alpha=%.3f)\n', i, tlab(t), nValid, a);
        reg = struct('alpha',a, 'sEP1',sEP1, 'sRisk1',sR1, 'sEP2',sEP2, 'sRisk2',sR2, ...
            'sPE',sPE, 'sSurprise',sSu, ...
            'EP1_obj',oEP1, 'Risk1_obj',oR1, 'EP2_obj',oEP2, 'Risk2_obj',oR2, ...
            'PE_obj',oPE, 'Surp_obj',oSu);
        save(fullfile(dataPath, oppmStr, [oppmStr '_' tlab(t) 'Regressors2026.mat']), '-struct', 'reg');
    end
end

fprintf('\n--- Objective vs Subjective ---\n');
for t = 1:2
    eV = corrEP(~isnan(corrEP(:,t)),t);   rV = corrRisk(~isnan(corrRisk(:,t)),t);
    mE = madEP(~isnan(madEP(:,t)),t);      mR = madRisk(~isnan(madRisk(:,t)),t);
    fprintf('  %-5s EP1  r=%.4f [%.4f,%.4f]  MAD=%.4f\n', tlab(t), median(eV), min(eV), max(eV), mean(mE));
    fprintf('  %-5s Risk r=%.4f [%.4f,%.4f]  MAD=%.4f\n', tlab(t), median(rV), min(rV), max(rV), mean(mR));
end

%% ========== PLOTS ==========
pR = linspace(0.01, 0.99, 200);

figure('Color','w','Position',[100 100 1000 450]);
for t = 1:2
    subplot(1,2,t); hold on;
    av = alphaBid(~isnan(alphaBid(:,t)), t);
    if isempty(av), title([tlab(t) ' — no fits']); continue; end
    C = zeros(length(av), length(pR));
    for j = 1:length(av)
        c = prelec_w(pR, av(j)); C(j,:) = c;
        plot(pR, c, 'Color', [0.27 0.51 0.71 0.15], 'LineWidth', 0.8);
    end
    plot(pR, mean(C,1), 'Color', [0.7 0.1 0.1], 'LineWidth', 2.5);
    plot([0 1],[0 1],'k--'); axis square; xlim([0 1]); ylim([0 1]);
    xlabel('Objective p'); ylabel('w(p)');
    title(sprintf('%s (n=%d)', tlab(t), length(av)), 'FontWeight','bold');
    hold off;
end
sgtitle('Prelec Curves — Bid Model','FontWeight','bold');
saveas(gcf, fullfile(dataPath, 'prelec_curves.png'));

figure('Color','w','Position',[100 100 450 400]); hold on;
if sum(paired) > 0
    scatter(alphaBid(paired,1), alphaBid(paired,2), 50, [.27 .51 .71], 'filled');
    plot([0 3.2],[0 3.2],'k--'); axis square; xlim([0 3.2]); ylim([0 3.2]);
    xlabel('\alpha Self'); ylabel('\alpha Other');
    title(sprintf('n=%d', sum(paired)),'FontWeight','bold');
end
hold off;
saveas(gcf, fullfile(dataPath, 'alpha_scatter.png'));

% Figure 3: Theta self vs other (THE KEY PLOT)
figure('Color','w','Position',[100 100 500 450]); hold on;
if sum(pairedC) > 0
    scatter(thetaChoice(pairedC,1), thetaChoice(pairedC,2), 50, [0.85 0.33 0.1], 'filled');
    lims = [min([thetaChoice(pairedC,1); thetaChoice(pairedC,2)])-0.5, ...
            max([thetaChoice(pairedC,1); thetaChoice(pairedC,2)])+0.5];
    plot(lims, lims, 'k--');
    axis square; xlim(lims); ylim(lims);
    xlabel('\theta Self (risk attitude)'); ylabel('\theta Other (risk attitude)');
    title(sprintf('Risk attitude: Self vs Other (n=%d)', sum(pairedC)), 'FontWeight', 'bold');
    text(0.05, 0.95, sprintf('Wilcoxon p=%.4f', p_theta), ...
        'Units','normalized','VerticalAlignment','top','FontSize',11);
end
hold off;
saveas(gcf, fullfile(dataPath, 'theta_self_vs_other.png'));

% Figure 4: Theta distributions
figure('Color','w','Position',[100 100 500 400]);
if sum(pairedC) > 0
    boxplot([thetaChoice(pairedC,1), thetaChoice(pairedC,2)], ...
        'Labels', {'Self','Other'});
    ylabel('\theta (risk attitude)');
    title('Risk Attitude by Target', 'FontWeight','bold');
    yline(0, 'k--', 'LineWidth', 0.5);
end
saveas(gcf, fullfile(dataPath, 'theta_boxplot.png'));

save(fullfile(dataPath, 'PrelecModelResults2026.mat'), ...
    'alphaBid', 'allParams', 'allNLL', 'allNLL_null', 'oppmIDs', ...
    'alphaChoice', 'betaChoice', 'thetaChoice', 'choiceNLL', 'choiceNLL_null');
fprintf('\nAll done.\n');

%% ==================== LOCAL FUNCTIONS ====================

function w = prelec_w(p, alpha)
    p = max(min(double(p), 1-1e-10), 1e-10);
    w = exp(-(-log(p)).^alpha);
end

function params = back_transform(x)
    % Transform unconstrained x back to interpretable params
    alpha = 0.1 + 2.9 / (1 + exp(-x(1)));   % -> [0.1, 3.0]
    b0    = x(2);
    b1    = x(3);
    b2    = x(4);
    sigma = exp(x(5));                        % -> (0, inf)
    params = [alpha, b0, b1, b2, sigma];
end

function nll = nll_bid_full(x, p1, pain, bids)
    % Full model: 5 free params in transformed space
    params = back_transform(x);
    alpha = params(1); b0 = params(2); b1 = params(3);
    b2 = params(4); sigma = params(5);

    p1 = max(min(double(p1), 1-1e-10), 1e-10);
    w = exp(-(-log(p1)).^alpha);
    sEP   = w .* pain;
    sRisk = w .* (pain.^2) .* (1 - w);

    pred  = b0 + b1*sEP + b2*sRisk;
    resid = double(bids) - pred;
    n = length(bids);

    nll = 0.5*n*log(2*pi*sigma^2) + 0.5*sum(resid.^2)/sigma^2;
    if ~isfinite(nll), nll = 1e10; end
end

function nll = nll_bid_alpha1(x, p1, pain, bids)
    % Null model: alpha fixed at 1, 4 free params
    b0 = x(1); b1 = x(2); b2 = x(3); sigma = exp(x(4));

    sEP   = double(p1) .* double(pain);
    sRisk = double(p1) .* (double(pain).^2) .* (1 - double(p1));

    pred  = b0 + b1*sEP + b2*sRisk;
    resid = double(bids) - pred;
    n = length(bids);

    nll = 0.5*n*log(2*pi*sigma^2) + 0.5*sum(resid.^2)/sigma^2;
    if ~isfinite(nll), nll = 1e10; end
end

function r = safe_corr(x, y)
    if std(x)==0 || std(y)==0, r=NaN; return; end
    R = corrcoef(x,y); r = R(1,2);
end

function cp = choice_back_transform(x)
    % x(1) -> alpha in [0.1, 3.0]
    % x(2) -> beta > 0  (inverse temperature)
    % x(3) -> theta unconstrained (risk attitude)
    alpha = 0.1 + 2.9 / (1 + exp(-x(1)));
    beta  = exp(x(2));
    theta = x(3);
    cp = [alpha, beta, theta];
end

function nll = nll_choice_full(x, p1, pain, choices)
    % Full choice model: alpha, beta, theta
    %   Sure option:   keep probability p1, reduce pain by 1
    %   Gamble option:  halve probability to p1/2, keep pain
    %   V = -(sEP + theta * sRisk)
    %   P(sure) = sigmoid(beta * (V_sure - V_gamble))

    cp = choice_back_transform(x);
    alpha = cp(1); beta = cp(2); theta = cp(3);

    p1 = max(min(double(p1), 1-1e-10), 1e-10);
    pain = double(pain);

    % Sure option: probability unchanged, pain reduced by 1
    w_sure = exp(-(-log(p1)).^alpha);
    pain_sure = pain - 1;
    sEP_sure   = w_sure .* pain_sure;
    sRisk_sure = w_sure .* (pain_sure.^2) .* (1 - w_sure);
    V_sure = -(sEP_sure + theta * sRisk_sure);

    % Gamble option: probability halved, pain unchanged
    p_gamble = max(min(p1/2, 1-1e-10), 1e-10);
    w_gamble = exp(-(-log(p_gamble)).^alpha);
    sEP_gamble   = w_gamble .* pain;
    sRisk_gamble = w_gamble .* (pain.^2) .* (1 - w_gamble);
    V_gamble = -(sEP_gamble + theta * sRisk_gamble);

    % P(sure) via logistic
    dV = beta * (V_sure - V_gamble);
    p_sure = 1 ./ (1 + exp(-dV));
    p_sure = max(min(p_sure, 1-1e-10), 1e-10);

    % Negative log-likelihood (Bernoulli)
    ll = choices .* log(p_sure) + (1 - choices) .* log(1 - p_sure);
    nll = -sum(ll);
    if ~isfinite(nll), nll = 1e10; end
end

function nll = nll_choice_null(x, p1, pain, choices)
    % Null: alpha=1, theta=0, only beta free
    beta = exp(x(1));
    p1 = max(min(double(p1), 1-1e-10), 1e-10);
    pain = double(pain);

    % Sure: w(p)=p when alpha=1, theta=0
    pain_sure = pain - 1;
    V_sure = -(p1 .* pain_sure);   % just -EP, no risk term

    % Gamble: w(p/2)=p/2 when alpha=1
    V_gamble = -((p1/2) .* pain);

    dV = beta * (V_sure - V_gamble);
    p_sure = 1 ./ (1 + exp(-dV));
    p_sure = max(min(p_sure, 1-1e-10), 1e-10);

    ll = choices .* log(p_sure) + (1 - choices) .* log(1 - p_sure);
    nll = -sum(ll);
    if ~isfinite(nll), nll = 1e10; end
end

function s = tlab(t)
    if t==1, s='self'; else, s='other'; end
end
