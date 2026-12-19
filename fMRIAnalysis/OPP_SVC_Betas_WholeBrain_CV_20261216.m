%% OPP_SVC_Betas_WholeBrain_CV_20261216.m
% Group-level region-of-interest and whole-brain statistics for the four
% first-level models. Run OPP_SecondLevel_4Models_20261216.m first.
%
% Masks (ROI_NAMES): the six anatomical masks (anterior insula, caudate,
% putamen, left and right; AAL3) and the two functional anterior insula
% surprise masks.
%
%   (A) SVC        p<0.005 uncorrected cluster-forming threshold, then peak
%                  AND cluster FWE within each mask (spm_resels_vol ->
%                  spm_P). Runs on every second-level folder listed in
%                  svc_contrasts: the ten self / other contrasts, ratings,
%                  and the other > self difference folders (named from the
%                  self side, "S < O"). Reports to p<0.10, saves a
%                  thresholded NIfTI for anything with peak OR cluster
%                  FWE < 0.05.
%   (B) BETAS      mask-mean con values, one-sample and paired other minus
%                  self, reported with mean, SD, 95% CI, t(df), p, Cohen's d
%                  with noncentral-t CI and a JZS Bayes factor (r = 0.707).
%                  Holm and BH-FDR across the six anatomical masks per
%                  contrast; the functional masks are corrected within their
%                  own family. Raw per-subject tables saved.
%   (C) WHOLE-BRAIN FWE p<0.05 and p<0.001 uncorrected k=20, AAL3 labels,
%                  peak and cluster p(FWE), thresholded NIfTIs.
%   (D) CV PEAK    leave-one-subject-out 6 mm peak-sphere effect sizes
%                  (Kriegeskorte 2009; Esterman 2010) for the ten contrasts
%                  and the five other minus self differences, with the same
%                  reporting (CI, d, BF10) and the same corrections.
%   (E) JOIN       SVC rows matched to their CV effect size by contrast x
%                  mask -> one table with T(df), p(FWE peak), p(FWE cluster),
%                  k, d [CI], BF10.
%
% Outputs (savePath, tag DATE_TAG):
%   SVC_Results_<Model>_<TAG>.csv
%   Beta_Results_<Model>_<TAG>.csv, Betas_raw_<Model>_<ROI>_<TAG>.csv
%   WholeBrain_Results_<Model>_<TAG>.csv
%   CVPeak_EffectSizes_<Model>_<TAG>.csv, CVPeak_ReportingLines_<Model>_<TAG>.txt
%   SVC_withEffectSizes_<Model>_<TAG>.csv, SVC_ReportingLines_<Model>_<TAG>.txt
%   ROImask_<Model>_<ROI>_<TAG>.nii, SVC_*.nii, <Model>_<folder>_FWE_*.nii
%
% In the SVC, the cluster extent is converted to resels before spm_P.
% Requires SPM12 and the Statistics and Machine Learning Toolbox.
% =========================================================================

clear; clc;
spm('Defaults','fMRI');
spm_jobman('initcfg');

%% ========== CONFIG ==========
basePath  = '/path/to/ImagingData';
dicomPath = fullfile(basePath, 'Dicom');
preprocPath = fullfile(basePath, 'Preproc2026');   % first-level results
roiPath   = '/path/to/ROIs';
savePath  = '/path/to/Results/SecondLevel_Dec2026';
if ~exist(savePath, 'dir'), mkdir(savePath); end

DATE_TAG  = 'Dec2026';   % tag in the output file names
DUR_LABEL = 'self 0 s / other 6 s';   % printed in the reporting files
PRIMARY_BASES = {'AIns','Caud','Put'};          % anatomical family
ROI_NAMES = {'AIns_L','AIns_R','Caud_L','Caud_R','Put_L','Put_R', ...   % anatomical masks (AAL3)
             'L_AIns_Surp_CC_NII','R_AIns_Surp_CC_NII'};                 % functional surprise masks

SVC_REPORT_THRESH = 0.10;
SVC_SAVE_THRESH   = 0.05;
CLUSTER_FORMING_P = 0.005;      % SVC cluster-forming threshold
WB_UNC_P = 0.001; WB_UNC_K = 20;
SPHERE_MM = 6;                  % LOSO peak sphere radius
ALPHA = 0.05;
BF_R  = 0.707;                  % Cauchy prior scale for the JZS Bayes factor

% name | second-level directory | first-level results folder (per subject)
models = {
    'GLM2026_Orth_Physio',            fullfile(basePath, 'SecondLevel_Analyses', 'GLM2026_Orth_Physio'),            'GLM2026_Orth_Physio'
    'GLM2026_NoOrth_Physio',          fullfile(basePath, 'SecondLevel_Analyses', 'GLM2026_NoOrth_Physio'),          'GLM2026_NoOrth_Physio'
    'GLM2026_Orth_NoPhysio',          fullfile(basePath, 'SecondLevel_Analyses', 'GLM2026_Orth_NoPhysio'),          'GLM2026_Orth_NoPhysio'
    'GLM2026_Subjective_Orth_Physio', fullfile(basePath, 'SecondLevel_Analyses', 'GLM2026_Subjective_Orth_Physio'), 'GLM2026_Subjective_Orth_Physio'
    };
nModels = size(models, 1);

subjIDs = [103:120, 122:136];
nSubj   = numel(subjIDs);

%% ========== CONTRASTS ==========
% Second-level folders for SVC and whole-brain. {aliases tried in order}, label.
% Folder matching first uses exact aliases, followed by matching
% insensitive to whitespace, underscores and case (fuzzy_folder).
svc_contrasts = {
    {'EP_1_S','EP_S'},                         'EP_S'
    {'EP_1_O','EP_O'},                         'EP_O'
    {'Risk_1_S','Risk_S','Risk 1 S'},          'Risk_S'
    {'Risk_1_O','Risk_O','Risk 1 O'},          'Risk_O'
    {'Pain_S_','Pain_S'},                      'Pain_S'
    {'Pain_O'},                                'Pain_O'
    {'PainPE_S_','PainPE_S'},                  'PainPE_S'
    {'PainPE_O'},                              'PainPE_O'
    {'PainSurp_S','Surp_S'},                   'Surp_S'
    {'Pain_Surp_O','Surp_O'},                  'Surp_O'
    {'Ratings_S'},                             'Ratings_S'
    {'Ratings_O'},                             'Ratings_O'
    % ---- Other > Self difference folders (named from the S side) ----
    {'EP_1_S_<_EP_1_O','EP 1 S < EP 1 O'},                        'EP_OvsS'
    {'Risk 1 S  < Risk 1 O','Risk 1 S < Risk 1 O','Risk_1_S_<_Risk_1_O'}, 'Risk_OvsS'
    {'Pain_S_<_Pain_O','Pain S < Pain O','Pain_S<Pain_O'},        'Pain_OvsS'
    {'PainPE_S_<_PainPE_O','PainPE S < PainPE O'},                'PainPE_OvsS'
    {'PainSurp_S_<_Pain_Surp_O','Surp_S_<_Surp_O','PainSurp S < Pain Surp O'}, 'Surp_OvsS'
    };

% First-level con images for (B) and (D): contrast number in the first-level model, label.
beta_contrasts = {
    23, 'EP_S';     35, 'EP_O'
    25, 'Risk_S';   37, 'Risk_O'
    27, 'Pain_S';   39, 'Pain_O'
    29, 'PainPE_S'; 41, 'PainPE_O'
    31, 'Surp_S';   43, 'Surp_O'
    };
pairs = {   % S, O, label -> difference O minus S (positive = larger for Other)
    'EP_S','EP_O','EP_OvsS'; 'Risk_S','Risk_O','Risk_OvsS'
    'Pain_S','Pain_O','Pain_OvsS'; 'PainPE_S','PainPE_O','PainPE_OvsS'
    'Surp_S','Surp_O','Surp_OvsS'
    };

%% ========== ROIs ==========
roiFiles = dir(fullfile(roiPath, '*.nii'));
roiFiles = roiFiles(~startsWith({roiFiles.name}, '._'));
roiFiles = roiFiles(ismember({roiFiles.name}, strcat(ROI_NAMES, '.nii')));
assert(numel(roiFiles) == numel(ROI_NAMES), '%d of %d masks found in %s.', numel(roiFiles), numel(ROI_NAMES), roiPath);
nROI = numel(roiFiles);
roi_list = cell(nROI, 4);   % name | path | class | family
for r = 1:nROI
    nm = roiFiles(r).name(1:end-4);
    [cls, fam] = classify_roi(nm, PRIMARY_BASES);
    roi_list(r,:) = {nm, fullfile(roiPath, roiFiles(r).name), cls, fam};
end
fprintf('ROIs: %d  (primary=%d, functional=%d, other=%d)\n', nROI, ...
    sum(strcmp(roi_list(:,3),'primary')), sum(strcmp(roi_list(:,3),'functional')), sum(strcmp(roi_list(:,3),'other')));
for r = 1:nROI, fprintf('   %-34s [%s/%s]\n', roi_list{r,1}, roi_list{r,3}, roi_list{r,4}); end

%% ========== LOOP OVER MODELS ==========
for mi = 1:nModels
    modelName    = models{mi, 1};
    secondLvlDir = models{mi, 2};
    firstLvlDir  = models{mi, 3};
    fprintf('\n\n%s\n  MODEL: %s\n%s\n', repmat('#',1,70), modelName, repmat('#',1,70));

    if ~exist(secondLvlDir, 'dir')
        fprintf('  second-level directory not found: %s\n  model skipped\n', secondLvlDir); continue
    end
    d = dir(secondLvlDir); d = d([d.isdir] & ~startsWith({d.name}, '.'));
    fprintf('  second-level folders present:\n'); for i = 1:numel(d), fprintf('     %s\n', d(i).name); end

    %% ================================================================
    % (A) SVC
    % ================================================================
    fprintf('\n%s\n  (A) SVC  %s\n%s\n', repmat('=',1,70), modelName, repmat('=',1,70));
    svc_all = {};
    for c = 1:size(svc_contrasts, 1)
        aliases = svc_contrasts{c,1}; con_label = svc_contrasts{c,2};
        con_folder = resolve_folder(secondLvlDir, aliases);
        if isempty(con_folder), fprintf('  SKIP %-12s no folder matched (tried "%s")\n', con_label, aliases{1}); continue; end
        spm_dir = fullfile(secondLvlDir, con_folder);
        try
            xs = struct('swd',spm_dir,'Ic',1,'Im',[],'pm',[],'Ex',[],'title','','thresDesc','none','u',CLUSTER_FORMING_P,'k',0);
            [SPM2, xSPM] = spm_getSPM(xs);
        catch ME
            fprintf('  ERROR %s: %s\n', con_label, ME.message); continue
        end
        fprintf('\n  --- %s  [folder: %s | contrast: %s]\n', con_label, con_folder, SPM2.xCon(xSPM.Ic).name);
        if isempty(xSPM.Z), fprintf('  no voxels at p<%.3f\n', CLUSTER_FORMING_P); continue; end

        DIM_func = xSPM.DIM'; M_func = SPM2.xVol.M; FWHM_vox = SPM2.xVol.FWHM; u_thresh = xSPM.u;
        df_err = xSPM.df(2);
        for r = 1:nROI
            roi_name = roi_list{r,1};
            try
                Yroi_func = resample_mask(roi_list{r,2}, DIM_func, M_func);
                XYZ = xSPM.XYZ;
                lin = sub2ind(DIM_func, XYZ(1,:), XYZ(2,:), XYZ(3,:));
                in_roi = Yroi_func(lin);
                n_in = sum(in_roi);
                if n_in == 0, continue; end

                Z_in = xSPM.Z(in_roi); XYZmm_in = xSPM.XYZmm(:, in_roi); XYZ_in = XYZ(:, in_roi);
                [peak_T, pidx] = max(Z_in); peak_mm = XYZmm_in(:, pidx)';
                if size(XYZ_in, 2) > 1
                    A_roi = spm_clusters(XYZ_in); k_roi = sum(A_roi == A_roi(pidx));
                else
                    k_roi = 1;
                end

                tmp_mask = fullfile(tempdir, sprintf('tmp_%s_%s_%s.nii', modelName, con_label, roi_name));
                Vtmp = struct('fname',tmp_mask,'dim',DIM_func,'mat',M_func,'dt',[spm_type('uint8') 0],'pinfo',[1;0;0],'n',[1 1],'descrip','tmp');
                Vtmp = spm_create_vol(Vtmp); spm_write_vol(Vtmp, double(Yroi_func));
                R_svc = spm_resels_vol(spm_vol(tmp_mask), FWHM_vox)';
                if exist(tmp_mask,'file'), delete(tmp_mask); end
                S_svc = sum(Yroi_func(:));

                p_peak_fwe  = spm_P(1, 0,     peak_T,   xSPM.df, xSPM.STAT, R_svc, xSPM.n, S_svc);
                % cluster extent must be in RESELS for spm_P (voxels / resel volume), as in extract_clusters
                fw = FWHM_vox(FWHM_vox > 0);
                if isempty(fw) || any(~isfinite(fw)), k_resels = NaN; else, k_resels = k_roi / prod(fw); end
                p_clust_fwe = spm_P(1, k_resels, u_thresh, xSPM.df, xSPM.STAT, R_svc, xSPM.n, S_svc);
                p_unc = spm_Tcdf(-peak_T, df_err);
                region = get_region(peak_mm);
                sig = sigstars(p_peak_fwe);

                if p_peak_fwe < SVC_SAVE_THRESH || p_clust_fwe < SVC_SAVE_THRESH
                    Vout = struct('fname', fullfile(savePath, sprintf('SVC_%s_%s_%s_%s.nii', modelName, con_label, roi_name, DATE_TAG)), ...
                        'dim',DIM_func,'mat',M_func,'dt',[spm_type('float32') 0],'pinfo',[1;0;0],'n',[1 1],'descrip','SVC thresholded');
                    Vout = spm_create_vol(Vout);
                    dat = zeros(DIM_func); dat(sub2ind(DIM_func, XYZ_in(1,:), XYZ_in(2,:), XYZ_in(3,:))) = Z_in;
                    spm_write_vol(Vout, dat);
                    fprintf('      -> saved %s\n', Vout.fname);
                end
                if p_peak_fwe < SVC_REPORT_THRESH || p_clust_fwe < SVC_REPORT_THRESH
                    svc_all{end+1} = {con_label, con_folder, roi_name, roi_list{r,3}, roi_list{r,4}, region, ...
                        peak_T, df_err, peak_mm(1), peak_mm(2), peak_mm(3), p_peak_fwe, p_clust_fwe, k_roi, p_unc, n_in, S_svc, sig}; %#ok
                    fprintf('  %-3s %-12s | %-30s | %-24s T(%.0f)=%.2f [%4.0f %4.0f %4.0f] peakFWE=%.4f clustFWE=%.4f k=%d\n', ...
                        sig, con_label, roi_name, region, df_err, peak_T, peak_mm, p_peak_fwe, p_clust_fwe, k_roi);
                end
            catch
                % ROI without supra-threshold voxels, or outside the analysis volume
            end
        end
    end
    T_svc = table();
    if ~isempty(svc_all)
        T_svc = cell2table(vertcat(svc_all{:}), 'VariableNames', ...
            {'Contrast','Folder','ROI','Class','Family','Region','peak_T','df','X','Y','Z', ...
             'p_peak_FWE','p_cluster_FWE','k_in_ROI','p_unc','n_active','mask_voxels','Sig'});
        svc_file = fullfile(savePath, sprintf('SVC_Results_%s_%s.csv', modelName, DATE_TAG));
        writetable(T_svc, svc_file); fprintf('\n  SVC saved: %s\n', svc_file);
    else
        fprintf('\n  No SVC results below p<%.2f\n', SVC_REPORT_THRESH);
    end

    %% ================================================================
    % (B) MASK-MEAN BETAS, with effect sizes
    % ================================================================
    fprintf('\n%s\n  (B) BETAS  %s\n%s\n', repmat('=',1,70), modelName, repmat('=',1,70));
    ref_subj = sprintf('OPP%d', subjIDs(1));
    ref_con  = fullfile(preprocPath, ref_subj, firstLvlDir, 'con_0001.nii');
    if ~exist(ref_con, 'file')
        fprintf('  reference con image not found: %s\n  (B) and (D) skipped for %s\n', ref_con, modelName);
        run_C_only = true;
    else
        run_C_only = false;
    end

    T_cv = table();
    if ~run_C_only
        Vref = spm_vol(ref_con); DIM_ref = Vref.dim; M_ref = Vref.mat;
        % ---- contrast-image metadata ----
        d0 = dir(ref_con);
        fprintf('  con_0001.nii for %s last written %s\n', ref_subj, d0.date);
        roi_masks = cell(nROI, 1);
        for r = 1:nROI
            roi_masks{r} = resample_mask(roi_list{r,2}, DIM_ref, M_ref);
            Vm = Vref; Vm.fname = fullfile(savePath, sprintf('ROImask_%s_%s_%s.nii', modelName, roi_list{r,1}, DATE_TAG));
            Vm.dt = [spm_type('uint8') 0]; Vm.pinfo = [1;0;0];
            spm_write_vol(Vm, double(roi_masks{r}));
            fprintf('  %-34s %5d voxels on con grid\n', roi_list{r,1}, sum(roi_masks{r}(:)));
        end

        % load con images once: allvox x nSubj per contrast (union of masks only)
        allvox = find(any(cat(4, roi_masks{:}), 4));
        nBC = size(beta_contrasts, 1);
        conData = struct();
        for bc = 1:nBC
            lab = beta_contrasts{bc,2}; D = NaN(numel(allvox), nSubj);
            for s = 1:nSubj
                sStr = sprintf('OPP%d', subjIDs(s));
                cf = fullfile(preprocPath, sStr, firstLvlDir, sprintf('con_%04d.nii', beta_contrasts{bc,1}));
                if ~exist(cf,'file'), fprintf('  missing %s\n', cf); continue; end
                Y = spm_read_vols(spm_vol(cf)); D(:, s) = Y(allvox);
            end
            conData.(lab) = D;
        end
        for p = 1:size(pairs,1), conData.(pairs{p,3}) = conData.(pairs{p,2}) - conData.(pairs{p,1}); end
        labels = [beta_contrasts(:,2)', pairs(:,3)'];

        % mask means
        all_betas = NaN(nSubj, nBC, nROI);
        rows = {};
        for r = 1:nROI
            [~, idx] = ismember(find(roi_masks{r}), allvox); idx = idx(idx > 0);
            for L = 1:numel(labels)
                lab = labels{L};
                v = mean(conData.(lab)(idx, :), 1, 'omitnan')';
                bc = find(strcmp(beta_contrasts(:,2), lab));
                if ~isempty(bc), all_betas(:, bc, r) = v; end
                v = v(isfinite(v)); if numel(v) < 5, continue; end
                Rp = one_sample_report(v, ALPHA, BF_R);
                testType = 'one-sample'; if L > nBC, testType = 'paired O-S'; end
                rows(end+1,:) = [{modelName, lab, roi_list{r,1}, roi_list{r,3}, roi_list{r,4}, testType}, struct2cell(Rp)']; %#ok
            end
            rawT = array2table(all_betas(:,:,r), 'VariableNames', beta_contrasts(:,2)'); rawT.Subject = subjIDs';
            writetable(rawT, fullfile(savePath, sprintf('Betas_raw_%s_%s_%s.csv', modelName, roi_list{r,1}, DATE_TAG)));
        end
        T_beta = cell2table(rows, 'VariableNames', [{'Model','Contrast','ROI','Class','Family','Test'}, fieldnames(Rp)']);
        T_beta = add_corrections(T_beta);
        beta_file = fullfile(savePath, sprintf('Beta_Results_%s_%s.csv', modelName, DATE_TAG));
        writetable(T_beta, beta_file); fprintf('\n  Betas saved: %s\n', beta_file);
        fprintf('\n  mask-mean effects surviving FDR or Holm:\n');
        for i = 1:height(T_beta)
            if T_beta.p_fdr(i) < ALPHA || T_beta.p_holm(i) < ALPHA
                fprintf('   %-12s %-34s M=%+.3f t(%d)=%.2f p=%.4f d=%.2f BF10=%s pFDR=%.4f pHolm=%.4f\n', ...
                    T_beta.Contrast{i}, T_beta.ROI{i}, T_beta.mean(i), T_beta.df(i), T_beta.t(i), T_beta.p(i), T_beta.d(i), fbf(T_beta.BF10(i)), T_beta.p_fdr(i), T_beta.p_holm(i));
            end
        end

        %% ============================================================
        % (D) LOSO PEAK-SPHERE EFFECT SIZES (effect size at the SVC locus)
        % ============================================================
        fprintf('\n%s\n  (D) CV PEAK-SPHERE  %s\n%s\n', repmat('=',1,70), modelName, repmat('=',1,70));
        [ix, iy, iz] = ndgrid(1:DIM_ref(1), 1:DIM_ref(2), 1:DIM_ref(3));
        XYZmm_all = M_ref * [ix(allvox)'; iy(allvox)'; iz(allvox)'; ones(1, numel(allvox))];
        XYZmm_all = XYZmm_all(1:3, :);
        rows = {};
        for L = 1:numel(labels)
            lab = labels{L}; D = conData.(lab);
            for r = 1:nROI
                [~, idx] = ismember(find(roi_masks{r}), allvox); idx = idx(idx > 0);
                if numel(idx) < 5, continue; end
                Dm = D(idx, :); xyz = XYZmm_all(:, idx);
                vals = NaN(nSubj,1); peaks = NaN(3, nSubj);
                for s = 1:nSubj
                    others = setdiff(1:nSubj, s);
                    X = Dm(:, others); okv = all(isfinite(X), 2);
                    if sum(okv) < 5 || ~all(isfinite(Dm(:, s))), continue; end
                    mu = mean(X(okv,:), 2); sd = std(X(okv,:), 0, 2); sd(sd == 0) = Inf;
                    tv = NaN(size(Dm,1),1); tv(okv) = mu ./ (sd / sqrt(numel(others)));
                    [~, pk] = max(tv);
                    peaks(:, s) = xyz(:, pk);
                    sph = sum((xyz - xyz(:, pk)).^2, 1) <= SPHERE_MM^2;
                    vals(s) = mean(Dm(sph, s), 'omitnan');
                end
                vals = vals(isfinite(vals)); if numel(vals) < 5, continue; end
                Rp = one_sample_report(vals, ALPHA, BF_R);
                okv = all(isfinite(Dm), 2);
                mu = mean(Dm(okv,:), 2); sd = std(Dm(okv,:), 0, 2); sd(sd == 0) = Inf;
                tv = NaN(size(Dm,1),1); tv(okv) = mu ./ (sd / sqrt(nSubj));
                [tpk, pk] = max(tv); cons = xyz(:, pk);
                pd = sqrt(sum((peaks - cons).^2, 1)); pd = pd(isfinite(pd));
                rows(end+1,:) = [{modelName, lab, roi_list{r,1}, roi_list{r,3}, roi_list{r,4}, cons(1), cons(2), cons(3), tpk, mean(pd), max(pd)}, struct2cell(Rp)']; %#ok
                fprintf('  %-12s %-34s consensus [%4.0f %4.0f %4.0f] T=%.2f  CV: M=%+.3f d=%.2f [%.2f,%.2f] p=%.3f BF10=%s jitter %.1f mm\n', ...
                    lab, roi_list{r,1}, cons, tpk, Rp.mean, Rp.d, Rp.d_ci_lo, Rp.d_ci_hi, Rp.p, fbf(Rp.BF10), mean(pd));
            end
        end
        T_cv = cell2table(rows, 'VariableNames', [{'Model','Contrast','ROI','Class','Family','peak_x','peak_y','peak_z','peak_T_all','LOSO_peak_meanDist_mm','LOSO_peak_maxDist_mm'}, fieldnames(Rp)']);
        T_cv = add_corrections(T_cv);
        cv_file = fullfile(savePath, sprintf('CVPeak_EffectSizes_%s_%s.csv', modelName, DATE_TAG));
        writetable(T_cv, cv_file); fprintf('\n  CV effect sizes saved: %s\n', cv_file);

        txtOut = fullfile(savePath, sprintf('CVPeak_ReportingLines_%s_%s.txt', modelName, DATE_TAG));
        fid = fopen(txtOut, 'w');
        fprintf(fid, 'Leave-one-subject-out %d mm peak-sphere effect sizes, model %s, outcome durations %s. Two-tailed, alpha = %.2f. d = Cohen''s d (dz for O minus S). BF10 = JZS, r = %.3f. p_fdr / p_holm within family per contrast.\n\n', SPHERE_MM, modelName, DUR_LABEL, ALPHA, BF_R);
        for cn = unique(T_cv.Contrast, 'stable')'
            fprintf(fid, '--- %s ---\n', cn{1});
            for i = find(strcmp(T_cv.Contrast, cn{1}))'
                fprintf(fid, '%-34s  peak [%.0f %.0f %.0f] T(%.0f) = %.2f; CV sphere: M = %+.3f, 95%% CI [%+.3f, %+.3f], t(%.0f) = %.2f, %s, d = %.2f, 95%% CI [%.2f, %.2f], BF10 = %s (BF01 = %s), p_fdr = %s, p_holm = %s\n', ...
                    T_cv.ROI{i}, T_cv.peak_x(i), T_cv.peak_y(i), T_cv.peak_z(i), nSubj-1, T_cv.peak_T_all(i), T_cv.mean(i), T_cv.ci_lo(i), T_cv.ci_hi(i), T_cv.df(i), T_cv.t(i), fp(T_cv.p(i)), ...
                    T_cv.d(i), T_cv.d_ci_lo(i), T_cv.d_ci_hi(i), fbf(T_cv.BF10(i)), fbf(1/T_cv.BF10(i)), fp(T_cv.p_fdr(i)), fp(T_cv.p_holm(i)));
            end
            fprintf(fid, '\n');
        end
        fclose(fid); fprintf('  saved: %s\n', txtOut);
    end

    %% ================================================================
    % (C) WHOLE-BRAIN
    % ================================================================
    fprintf('\n%s\n  (C) WHOLE-BRAIN  %s\n%s\n', repmat('=',1,70), modelName, repmat('=',1,70));
    wb_all = {};
    for c = 1:size(svc_contrasts, 1)
        aliases = svc_contrasts{c,1}; con_label = svc_contrasts{c,2};
        con_folder = resolve_folder(secondLvlDir, aliases);
        if isempty(con_folder), fprintf('  SKIP %-12s no folder matched\n', con_label); continue; end
        spm_dir = fullfile(secondLvlDir, con_folder);
        fprintf('\n  --- %s [%s] ---\n', con_label, con_folder);
        try
            xs = struct('swd',spm_dir,'Ic',1,'Im',[],'pm',[],'Ex',[],'title','','thresDesc','FWE','u',0.05,'k',0);
            [~, xSPM] = spm_getSPM(xs);
            if ~isempty(xSPM.Z)
                fprintf('    FWE: %d voxels\n', numel(xSPM.Z));
                write_thresh_nii(xSPM, fullfile(savePath, sprintf('%s_%s_FWE_%s.nii', modelName, con_label, DATE_TAG)));
                wb_all = extract_clusters(xSPM, con_label, 'FWE_p05', wb_all);
            else, fprintf('    FWE: none\n');
            end
        catch ME, fprintf('    FWE error: %s\n', ME.message);
        end
        try
            xs = struct('swd',spm_dir,'Ic',1,'Im',[],'pm',[],'Ex',[],'title','','thresDesc','none','u',WB_UNC_P,'k',WB_UNC_K);
            [~, xSPM] = spm_getSPM(xs);
            if ~isempty(xSPM.Z)
                fprintf('    p<%.3f k=%d: %d voxels\n', WB_UNC_P, WB_UNC_K, numel(xSPM.Z));
                write_thresh_nii(xSPM, fullfile(savePath, sprintf('%s_%s_unc001_k%d_%s.nii', modelName, con_label, WB_UNC_K, DATE_TAG)));
                wb_all = extract_clusters(xSPM, con_label, sprintf('unc001_k%d', WB_UNC_K), wb_all);
            else, fprintf('    p<%.3f k=%d: none\n', WB_UNC_P, WB_UNC_K);
            end
        catch ME, fprintf('    unc error: %s\n', ME.message);
        end
    end
    if ~isempty(wb_all)
        T_wb = cell2table(vertcat(wb_all{:}), 'VariableNames', ...
            {'Contrast','Threshold','Region','X','Y','Z','peak_T','df','peak_pFWE','k_voxels','cluster_pFWE'});
        wb_file = fullfile(savePath, sprintf('WholeBrain_Results_%s_%s.csv', modelName, DATE_TAG));
        writetable(T_wb, wb_file); fprintf('\n  Whole-brain saved: %s\n', wb_file);
    end

    %% ================================================================
    % (E) JOIN: SVC rows + matching CV effect size
    % ================================================================
    if ~isempty(T_svc) && ~isempty(T_cv)
        J = T_svc;
        J.cv_mean = nan(height(J),1); J.cv_ci_lo = J.cv_mean; J.cv_ci_hi = J.cv_mean; J.cv_t = J.cv_mean; J.cv_df = J.cv_mean;
        J.cv_p = J.cv_mean; J.cv_d = J.cv_mean; J.cv_d_ci_lo = J.cv_mean; J.cv_d_ci_hi = J.cv_mean; J.cv_BF10 = J.cv_mean;
        J.cv_p_fdr = J.cv_mean; J.cv_peak_x = J.cv_mean; J.cv_peak_y = J.cv_mean; J.cv_peak_z = J.cv_mean;
        for i = 1:height(J)
            m = find(strcmp(T_cv.Contrast, J.Contrast{i}) & strcmp(T_cv.ROI, J.ROI{i}), 1);
            if isempty(m), continue; end
            J.cv_mean(i)=T_cv.mean(m); J.cv_ci_lo(i)=T_cv.ci_lo(m); J.cv_ci_hi(i)=T_cv.ci_hi(m); J.cv_t(i)=T_cv.t(m); J.cv_df(i)=T_cv.df(m);
            J.cv_p(i)=T_cv.p(m); J.cv_d(i)=T_cv.d(m); J.cv_d_ci_lo(i)=T_cv.d_ci_lo(m); J.cv_d_ci_hi(i)=T_cv.d_ci_hi(m); J.cv_BF10(i)=T_cv.BF10(m);
            J.cv_p_fdr(i)=T_cv.p_fdr(m); J.cv_peak_x(i)=T_cv.peak_x(m); J.cv_peak_y(i)=T_cv.peak_y(m); J.cv_peak_z(i)=T_cv.peak_z(m);
        end
        jf = fullfile(savePath, sprintf('SVC_withEffectSizes_%s_%s.csv', modelName, DATE_TAG));
        writetable(J, jf); fprintf('\n  SVC + effect sizes saved: %s\n', jf);

        txtOut = fullfile(savePath, sprintf('SVC_ReportingLines_%s_%s.txt', modelName, DATE_TAG));
        fid = fopen(txtOut, 'w');
        fprintf(fid, 'SVC, model %s, outcome durations %s. Cluster-forming p < %.3f uncorrected; peak and cluster FWE within mask. Effect size: LOSO %d mm peak sphere (d with noncentral-t 95%% CI, JZS BF10 r = %.3f).\n\n', modelName, DUR_LABEL, CLUSTER_FORMING_P, SPHERE_MM, BF_R);
        for i = 1:height(J)
            fprintf(fid, '%-12s %-34s %-24s peak [%.0f %.0f %.0f], T(%.0f) = %.2f, p(FWE) peak = %s, cluster = %s, k = %d', ...
                J.Contrast{i}, J.ROI{i}, J.Region{i}, J.X(i), J.Y(i), J.Z(i), J.df(i), J.peak_T(i), fp(J.p_peak_FWE(i)), fp(J.p_cluster_FWE(i)), J.k_in_ROI(i));
            if isfinite(J.cv_d(i))
                fprintf(fid, '; CV sphere: M = %+.3f, 95%% CI [%+.3f, %+.3f], t(%.0f) = %.2f, %s, d = %.2f, 95%% CI [%.2f, %.2f], BF10 = %s (BF01 = %s)', ...
                    J.cv_mean(i), J.cv_ci_lo(i), J.cv_ci_hi(i), J.cv_df(i), J.cv_t(i), fp(J.cv_p(i)), J.cv_d(i), J.cv_d_ci_lo(i), J.cv_d_ci_hi(i), fbf(J.cv_BF10(i)), fbf(1/J.cv_BF10(i)));
            end
            fprintf(fid, '\n');
        end
        fclose(fid); fprintf('  saved: %s\n', txtOut);
    end
end  % model loop

fprintf('\n%s\n  ALL DONE\n%s\n', repmat('=',1,70), repmat('=',1,70));

%% ==================== LOCAL FUNCTIONS ====================
function folder = resolve_folder(parentDir, aliases)
% exact alias first, then whitespace/underscore/case-insensitive match
folder = '';
for k = 1:numel(aliases)
    if exist(fullfile(parentDir, aliases{k}, 'SPM.mat'), 'file'), folder = aliases{k}; return; end
end
norm = @(s) lower(regexprep(s, '[\s_]+', ''));
d = dir(parentDir); d = d([d.isdir] & ~startsWith({d.name}, '.'));
for k = 1:numel(aliases)
    tn = norm(aliases{k});
    for i = 1:numel(d)
        if strcmp(norm(d(i).name), tn) && exist(fullfile(parentDir, d(i).name, 'SPM.mat'), 'file')
            folder = d(i).name; return
        end
    end
end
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

function [cls, fam] = classify_roi(nm, primaryBases)
if contains(nm, 'Preuschoff', 'IgnoreCase', true), cls = 'functional'; fam = 'Preuschoff';
elseif contains(nm, 'Surp_CC', 'IgnoreCase', true), cls = 'functional'; fam = 'SurpCC';
elseif contains(nm, 'Surp', 'IgnoreCase', true), cls = 'functional'; fam = 'Surp8mm';
else
    base = regexprep(nm, '_[LR]$', '');
    if ismember(base, primaryBases), cls = 'primary'; fam = base;
    else, cls = 'other'; fam = nm; end
end
end

function T = add_corrections(T)
% Holm and BH-FDR per contrast: primary family together, each functional family on its own
T.p_holm = nan(height(T),1); T.p_fdr = nan(height(T),1);
for cn = unique(T.Contrast)'
    m = strcmp(T.Contrast, cn{1}) & strcmp(T.Class, 'primary');
    if any(m), T.p_holm(m) = holm(T.p(m)); T.p_fdr(m) = bh_fdr(T.p(m)); end
    for fm = unique(T.Family(strcmp(T.Contrast, cn{1}) & strcmp(T.Class, 'functional')))'
        m = strcmp(T.Contrast, cn{1}) & strcmp(T.Class, 'functional') & strcmp(T.Family, fm{1});
        if any(m), T.p_holm(m) = holm(T.p(m)); T.p_fdr(m) = bh_fdr(T.p(m)); end
    end
end
end

function R = one_sample_report(v, alpha, r)
% mean, SD, SE, 95% CI, t(df), p, Cohen's d with noncentral-t CI, JZS BF10 (vs 0)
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
           't', st.tstat, 'df', df, 'p', p, 'd', d, 'd_ci_lo', dlo, 'd_ci_hi', dhi, 'BF10', jzs_bf10(st.tstat, n, r));
end

function bf = jzs_bf10(t, n, r)
% Rouder et al. (2009) JZS Bayes factor, one-sample t, Cauchy(0, r) prior on d
nu = n - 1;
h = @(g) (1 + n*g).^(-1/2) .* (1 + t^2 ./ ((1 + n*g)*nu)).^(-(nu+1)/2) ...
         .* (r^2/2)^(1/2) / gamma(1/2) .* g.^(-3/2) .* exp(-r^2 ./ (2*g));
num = integral(h, 0, Inf, 'RelTol', 1e-8, 'AbsTol', 1e-12);
den = (1 + t^2/nu)^(-(nu+1)/2);
bf = num / den;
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

function s = sigstars(p)
if p < 0.001, s = '***'; elseif p < 0.01, s = '**'; elseif p < 0.05, s = '*'; elseif p < 0.10, s = '~'; else, s = ''; end
end

function s = fp(p)
if isnan(p), s = 'p = n/a'; elseif p < .001, s = 'p < .001'; else, s = sprintf('p = %.3f', p); end
end

function s = fbf(b)
if isnan(b), s = 'n/a'; elseif b >= 100, s = sprintf('%.0f', b); elseif b >= 10, s = sprintf('%.1f', b); else, s = sprintf('%.2f', b); end
end

function write_thresh_nii(xSPM, fname)
V = xSPM.Vspm; V.fname = fname; V.dt = [spm_type('float32') spm_platform('bigend')];
dat = zeros(V.dim); XYZ = xSPM.XYZ;
dat(sub2ind(V.dim, XYZ(1,:), XYZ(2,:), XYZ(3,:))) = xSPM.Z;
spm_write_vol(V, dat);
fprintf('    -> %s\n', fname);
end

function wb_all = extract_clusters(xSPM, con_label, thresh_label, wb_all)
A = spm_clusters(xSPM.XYZ); nCl = max(A);
cl_data = {};
for cl = 1:nCl
    idx = find(A == cl); if isempty(idx), continue; end
    [pT, pidx] = max(xSPM.Z(idx));
    cl_data{end+1} = struct('k', numel(idx), 'peakT', pT, 'xyz', xSPM.XYZmm(:, idx(pidx))'); %#ok
end
if isempty(cl_data), return; end
[~, si] = sort(cellfun(@(c) c.k, cl_data), 'descend'); cl_data = cl_data(si);
df = xSPM.df; STAT = xSPM.STAT; R = xSPM.R; S = xSPM.S; n = xSPM.n; u = xSPM.u;
fw = xSPM.FWHM(xSPM.FWHM > 0);            % smoothness in voxels; cluster extent must be in resels
if isempty(fw) || any(~isfinite(fw)), v2r = NaN; else, v2r = 1 / prod(fw); end
for ci = 1:min(numel(cl_data), 40)
    c = cl_data{ci}; region = get_region(c.xyz);
    try, p_peak = spm_P(1, 0, c.peakT, df, STAT, R, n, S); catch, p_peak = NaN; end
    try, p_clust = spm_P(1, c.k * v2r, u, df, STAT, R, n, S); catch, p_clust = NaN; end
    wb_all{end+1} = {con_label, thresh_label, region, c.xyz(1), c.xyz(2), c.xyz(3), c.peakT, df(2), p_peak, c.k, p_clust}; %#ok
    fprintf('      %-35s T(%.0f)=%.2f peakFWE=%.4f  k=%d clustFWE=%.4f  [%d %d %d]\n', region, df(2), c.peakT, p_peak, c.k, p_clust, round(c.xyz));
end
end

function region = get_region(xyz)
region = '';
for atlas = {'AAL3','AAL','Neuromorphometrics'}
    try
        label = spm_atlas('query', atlas{1}, xyz(:));
        if ~isempty(label) && ~strcmp(label,'null'), region = label; return; end
    catch, end
end
x = xyz(1); y = xyz(2); z = xyz(3); side = 'L'; if x > 0, side = 'R'; end
if     abs(x)<10 && y>10 && z>20,                      region = [side ' ACC/mPFC'];
elseif abs(x)>25 && abs(x)<45 && y>-5 && y<15 && z<10, region = [side ' Anterior Insula'];
elseif abs(x)<20 && abs(y)<15 && z>0 && z<20,          region = [side ' Caudate'];
elseif abs(x)>15 && abs(x)<35 && abs(y)<10 && z<10,    region = [side ' Putamen'];
elseif abs(x)<15 && y<-10 && z<15 && z>-5,             region = [side ' Thalamus'];
elseif abs(x)<10 && y>0 && z>30,                       region = [side ' Mid Cingulate'];
else, region = sprintf('%s [%d %d %d]', side, round(x), round(y), round(z));
end
end
