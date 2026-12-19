%% OPP_SecondLevel_4Models_20261216.m
% Second-level models for the four first-level models
% (GLM2026_Orth_Physio, GLM2026_NoOrth_Physio, GLM2026_Orth_NoPhysio,
% GLM2026_Subjective_Orth_Physio).
%
% For each model and each contrast k = 1..46 of ModelEPRiskCAT_ConMatrix.csv:
%   - folder name      = conMat.con{k}
%   - design           = one-sample t-test (des.t1)
%   - images           = con_000k.nii of the 33 participants
%                        (OPP103-OPP120, OPP122-OPP136)
%   - no covariates
%   - threshold masking none, implicit mask yes, no explicit mask
%   - no global calculation, no grand mean scaling, no normalisation
%   - classical estimation, residuals not written
%   - one t-contrast, weight 1, named conMat.con{k}
%
% First-level con images are read from
%     Preproc2026/<subject>/<model>/con_000k.nii
% Results go to
%     SecondLevel_Analyses/<model>/<contrast name>/
%
% RESUMING
%   Contrast directories containing spmT_0001.nii are skipped on rerun.
%
% CHECK
%   All required contrast images (33 subjects x 46 contrasts x 4 models)
%   are checked before estimation. Missing images are listed by subject
%   and model and trigger an error.
%
% Run OPP_SVC_Betas_WholeBrain_CV_20261216.m after this one.
% Requires SPM12.

clear; clc;

%% ========== SETTINGS ==========
basePath    = '/path/to/ImagingData';
conMatPath  = fullfile(basePath, 'Imaging_Analysis');
preprocPath = fullfile(basePath, 'Preproc2026');
secondPath  = fullfile(basePath, 'SecondLevel_Analyses');

models = {'GLM2026_Orth_Physio', 'GLM2026_NoOrth_Physio', ...
          'GLM2026_Orth_NoPhysio', 'GLM2026_Subjective_Orth_Physio'};

subjIDs = [103:120, 122:136];   % the 33 participants
N_CON   = 46;                   % contrasts 1 to 46 of the contrast CSV
%% ========== END OF SETTINGS ==========

spm('Defaults','fMRI');
spm_jobman('initcfg');
spm_get_defaults('cmdline', true);

conMat = readtable(fullfile(conMatPath, 'ModelEPRiskCAT_ConMatrix.csv'));
assert(height(conMat) >= N_CON, 'The contrast CSV has %d rows, %d needed.', height(conMat), N_CON);
nSubj   = numel(subjIDs);
nModels = numel(models);

%% ========== CHECK THAT ALL CON IMAGES EXIST ==========
missing = {};
for mi = 1:nModels
    for s = 1:nSubj
        sStr = sprintf('OPP%d', subjIDs(s));
        nMiss = 0;
        for k = 1:N_CON
            f = fullfile(preprocPath, sStr, models{mi}, sprintf('con_%04d.nii', k));
            if ~exist(f, 'file'), nMiss = nMiss + 1; end
        end
        if nMiss > 0
            missing{end+1} = sprintf('%s  %s  (%d of %d con images missing)', sStr, models{mi}, nMiss, N_CON); %#ok<SAGROW>
        end
    end
end
if ~isempty(missing)
    fprintf('\nCon images are missing. Nothing was estimated.\n');
    fprintf('  %s\n', missing{:});
    error('Missing first-level con images: see the list above.');
end
fprintf('All con images found: %d subjects x %d contrasts x %d models.\n', nSubj, N_CON, nModels);

%% ========== LOOP OVER MODELS AND CONTRASTS ==========
logFile = fullfile(secondPath, ['OPP_SecondLevel_4Models_log_' datestr(now, 'yyyymmdd_HHMMSS') '.txt']);
if ~exist(secondPath, 'dir'), mkdir(secondPath); end
nDone = 0; nSkip = 0; failed = {};

for mi = 1:nModels
    modelName    = models{mi};
    analysisPath = fullfile(secondPath, modelName);
    if ~exist(analysisPath, 'dir'), mkdir(analysisPath); end
    fprintf('\n%s\n  MODEL: %s\n%s\n', repmat('#',1,70), modelName, repmat('#',1,70));

    for k = 1:N_CON
        conName = conMat.con{k};
        conDir  = fullfile(analysisPath, conName);

        if exist(fullfile(conDir, 'spmT_0001.nii'), 'file')
            nSkip = nSkip + 1;
            continue
        end
        % Clear incomplete contrast directories before estimation to avoid
        % SPM overwrite prompts.
        if exist(conDir, 'dir'), rmdir(conDir, 's'); end
        mkdir(conDir);

        scans = cell(nSubj, 1);
        for s = 1:nSubj
            sStr = sprintf('OPP%d', subjIDs(s));
            scans{s} = [fullfile(preprocPath, sStr, modelName, sprintf('con_%04d.nii', k)) ',1'];
        end

        try
            % ---- one-sample t-test ----
            matlabbatch = {};
            matlabbatch{1}.spm.stats.factorial_design.dir = {conDir};
            matlabbatch{1}.spm.stats.factorial_design.des.t1.scans = scans;
            matlabbatch{1}.spm.stats.factorial_design.cov = struct('c', {}, 'cname', {}, 'iCFI', {}, 'iCC', {});
            matlabbatch{1}.spm.stats.factorial_design.multi_cov = struct('files', {}, 'iCFI', {}, 'iCC', {});
            matlabbatch{1}.spm.stats.factorial_design.masking.tm.tm_none = 1;
            matlabbatch{1}.spm.stats.factorial_design.masking.im = 1;
            matlabbatch{1}.spm.stats.factorial_design.masking.em = {''};
            matlabbatch{1}.spm.stats.factorial_design.globalc.g_omit = 1;
            matlabbatch{1}.spm.stats.factorial_design.globalm.gmsca.gmsca_no = 1;
            matlabbatch{1}.spm.stats.factorial_design.globalm.glonorm = 1;
            matlabbatch{2}.spm.stats.fmri_est.spmmat(1) = cfg_dep('Factorial design specification: SPM.mat File', substruct('.','val', '{}',{1}, '.','val', '{}',{1}, '.','val', '{}',{1}), substruct('.','spmmat'));
            matlabbatch{2}.spm.stats.fmri_est.write_residuals = 0;
            matlabbatch{2}.spm.stats.fmri_est.method.Classical = 1;
            matlabbatch{3}.spm.stats.con.spmmat(1) = cfg_dep('Model estimation: SPM.mat File', substruct('.','val', '{}',{2}, '.','val', '{}',{1}, '.','val', '{}',{1}), substruct('.','spmmat'));
            matlabbatch{3}.spm.stats.con.consess{1}.tcon.name = conName;
            matlabbatch{3}.spm.stats.con.consess{1}.tcon.weights = 1;
            matlabbatch{3}.spm.stats.con.consess{1}.tcon.sessrep = 'none';
            matlabbatch{3}.spm.stats.con.delete = 0;
            spm_jobman('run', matlabbatch);
            nDone = nDone + 1;
            logline(logFile, sprintf('%s | %2d | %s | done', modelName, k, conName));
        catch ME
            failed{end+1} = sprintf('%s | %d | %s | %s', modelName, k, conName, ME.message); %#ok<SAGROW>
            logline(logFile, ['FAILED: ' failed{end}]);
        end
    end
end

fprintf('\n%s\n', repmat('=',1,70));
fprintf('  Estimated now: %d   already there (skipped): %d   failed: %d\n', nDone, nSkip, numel(failed));
if ~isempty(failed), fprintf('  %s\n', failed{:}); end
fprintf('  Second-level folders: %s/<model>/<contrast>\n', secondPath);
fprintf('  Log: %s\n%s\n', logFile, repmat('=',1,70));

%% ==================== LOCAL FUNCTION ====================
function logline(logFile, msg)
line = sprintf('[%s] %s', datestr(now, 'yyyy-mm-dd HH:MM:SS'), msg);
fprintf('%s\n', line);
fid = fopen(logFile, 'a');
if fid > 0, fprintf(fid, '%s\n', line); fclose(fid); end
end
