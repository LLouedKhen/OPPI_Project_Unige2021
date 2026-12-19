%% OPP_FirstLevel_SingleTrial_CueOnset_20261216.m
% Single-trial first-level model for the cue events, on the preprocessed
% OPP data.
%
% MODEL  ResultsModel1EPRiskCATLSS_CueOnset
%   Identical to GLM2026_Orth_Physio (OPP_FirstLevel_3GLMs_Dec2026.m),
%   except that each cue event is entered as a separate regressor without
%   parametric modulators. Per session:
%     gambleOnsets (modulator GambleRT), bidOnsets (modulator bidRT),
%     one regressor per cue event, named CueOnsets_Self<k> /
%       CueOnsets_Other<k>: the first half are the cue presentations, the
%       second half the bid outcomes,
%     one pain outcome regressor with modulators Pain, PainPE, Surprise,
%     rateOnsets (modulators Rate, rateRT),
%     24 nuisance regressors (nuisance24_physio18_motion6.txt, written by
%     OPP_FirstLevel_3GLMs_Dec2026.m, which must be run first).
%
% SETTINGS
%   outcome duration self 0 s / other 6 s; all other durations 0;
%   TR 1.1, fmri_t 72, fmri_t0 36; HPF 128 s; FAST; mask_ICV, mthresh 0.3;
%   orth = 1; session 1 = self, session 2 = other (MasterOrder.FirstRun);
%   subjects with FullData ~= 1 skipped; behavioral and imaging folders
%   paired by position; 3 workers; images staged on the internal disk.
%
% Results and done files go to OUT_ROOT/<subject>/.
%
% RESUMING: completed models are marked by a done file and skipped.
% Incomplete result directories are removed before re-estimation.
%
% Requires SPM12.

clear; clc;

%% ========== CONFIG ==========
dataPathB   = '/path/to/ImagingData/Behavioral';
dataPathI   = '/path/to/ImagingData/Dicom';       % subject list only (read)
preprocPath = '/path/to/ImagingData/Preproc2026'; % preprocessed images (read)
maskICV     = fullfile(spm('Dir'), 'tpm', 'mask_ICV.nii');
LOCAL_TMP   = fullfile(getenv('HOME'), 'OPP_LSS_tmp');     % internal disk
OUT_ROOT    = fullfile(getenv('HOME'), 'Documents', 'OPP', 'LSS2026');   % results, on the internal disk
NUIS_NAME   = 'nuisance24_physio18_motion6.txt';
N_NUIS      = 24;

MODELS = struct( ...
    'resDirName',    {'ResultsModel1EPRiskCATLSS_CueOnset'}, ...
    'doneFileName',  {'resDoneModel1EPRiskCATLSS_CueOnset.txt'}, ...
    'singleCue',     {true}, ...
    'singleOutcome', {false});


DUR_OUTCOME_SELF  = 0;      % session 1 (self)
DUR_OUTCOME_OTHER = 6;      % session 2 (other)

DELETE_OLD       = false;   % true: remove the results and done files first
CLEAN_INCOMPLETE = true;    % remove results folders that have no done file
N_WORKERS        = 3;

TR = 1.1; FMRI_T = 72; FMRI_T0 = 36;

%% ========== SUBJECT LISTS ==========
load(fullfile(dataPathB, 'MasterOrder.mat'), 'order');
subjFoldersB = dir(fullfile(dataPathB, 'OPP*'));
subjFoldersB = subjFoldersB([subjFoldersB.isdir] & ~startsWith({subjFoldersB.name}, '._'));
subjFoldersI = dir(fullfile(dataPathI, 'OPP*'));
subjFoldersI = subjFoldersI([subjFoldersI.isdir] & ~startsWith({subjFoldersI.name}, '._'));
nSubj = numel(subjFoldersI);
if numel(subjFoldersB) ~= nSubj || height(order) ~= nSubj
    error('Behavioral (%d), imaging (%d) and MasterOrder (%d) subject counts differ', ...
        numel(subjFoldersB), nSubj, height(order));
end
for i = 1:nSubj
    fprintf('%2d  %-14s  %-14s\n', i, subjFoldersB(i).name, subjFoldersI(i).name);
end

S = struct('subID', {}, 'pathB', {}, 'imgDir', {}, 'outDir', {}, 'firstRun', {}, 'fullData', {});
for i = 1:nSubj
    S(i).subID    = subjFoldersI(i).name;
    S(i).pathB    = fullfile(dataPathB, subjFoldersB(i).name);
    S(i).imgDir   = fullfile(preprocPath, subjFoldersI(i).name);     % preprocessed images (read only)
    S(i).outDir   = fullfile(OUT_ROOT, subjFoldersI(i).name);        % results and done files
    S(i).firstRun = order.FirstRun{i};
    S(i).fullData = order.FullData{i};
end

%% ========== CLEAN UP ==========
for m = 1:numel(MODELS)
    if DELETE_OLD
        for i = 1:nSubj
            t = fullfile(S(i).outDir, MODELS(m).doneFileName); if exist(t, 'file'), delete(t); end
            f = fullfile(S(i).outDir, MODELS(m).resDirName);   if exist(f, 'dir'),  rmdir(f, 's'); end
        end
        fprintf('Old %s folders and done files removed\n', MODELS(m).resDirName);
    end
    if CLEAN_INCOMPLETE
        nClean = 0;
        for i = 1:nSubj
            t = fullfile(S(i).outDir, MODELS(m).doneFileName);
            f = fullfile(S(i).outDir, MODELS(m).resDirName);
            if exist(f, 'dir') && ~exist(t, 'file'), rmdir(f, 's'); nClean = nClean + 1; end
        end
        fprintf('%s: %d incomplete results folders removed\n', MODELS(m).resDirName, nClean);
    end
end
if ~exist(LOCAL_TMP, 'dir'), mkdir(LOCAL_TMP); end
if ~exist(OUT_ROOT, 'dir'), mkdir(OUT_ROOT); end

%% ========== RUN ==========
status = cell(nSubj, 1);
if N_WORKERS > 1
    pool = gcp('nocreate');
    if isempty(pool) || pool.NumWorkers ~= N_WORKERS
        delete(pool); pool = parpool('local', N_WORKERS); %#ok<NASGU>
    end
    parfor i = 1:nSubj
        status{i} = run_one_subject(S(i), MODELS, maskICV, DUR_OUTCOME_SELF, DUR_OUTCOME_OTHER, ...
            LOCAL_TMP, NUIS_NAME, N_NUIS, TR, FMRI_T, FMRI_T0);
    end
else
    for i = 1:nSubj
        status{i} = run_one_subject(S(i), MODELS, maskICV, DUR_OUTCOME_SELF, DUR_OUTCOME_OTHER, ...
            LOCAL_TMP, NUIS_NAME, N_NUIS, TR, FMRI_T, FMRI_T0);
    end
end

%% ========== REPORT ==========
fprintf('\n%s\n  SUMMARY\n%s\n', repmat('=',1,60), repmat('=',1,60));
for i = 1:nSubj, fprintf('  %s\n', status{i}); end
repFile = fullfile(getenv('HOME'), 'Documents', 'OPP', 'iScienceRevision', ...
    ['OPP_LSS_2Models_summary_' datestr(now, 'yyyymmdd_HHMM') '.txt']);
try
    if ~exist(fileparts(repFile), 'dir'), mkdir(fileparts(repFile)); end
    fid = fopen(repFile, 'w'); for i = 1:nSubj, fprintf(fid, '%s\n', status{i}); end; fclose(fid);
    fprintf('\nSummary saved: %s\n', repFile);
catch
end
fprintf('\nDONE\n');

%% ==================== WORKER FUNCTION ====================
function msg = run_one_subject(s, MODELS, maskICV, durSelf, durOther, localTmp, nuisName, nNuis, TR, fmriT, fmriT0)
% Stage subject images once and estimate all pending models.

subTmp = '';
msg = '';
try
    if s.fullData ~= 1
        msg = sprintf('%s: skipped (FullData ~= 1)', s.subID); return;
    end
    todo = false(1, numel(MODELS));
    for m = 1:numel(MODELS)
        todo(m) = ~exist(fullfile(s.outDir, MODELS(m).doneFileName), 'file');
    end
    if ~any(todo)
        msg = sprintf('%s: already done, skipped', s.subID); return;
    end
    if ~exist(s.imgDir, 'dir'), error('No Preproc2026 folder for %s', s.subID); end
    if ~exist(s.outDir, 'dir'), mkdir(s.outDir); end

    spm('Defaults', 'fMRI');
    spm_jobman('initcfg');
    spm_get_defaults('cmdline', true);

    % ---- regressors ----
    sReg = dir(fullfile(s.pathB, '*selfRegressors2024*'));  sReg = sReg(~startsWith({sReg.name}, '._'));
    oReg = dir(fullfile(s.pathB, '*otherRegressors2024*')); oReg = oReg(~startsWith({oReg.name}, '._'));
    tmpS = load(fullfile(s.pathB, sReg(1).name)); Regs1n = tmpS.allRegs; trnumS = height(Regs1n);
    tmpO = load(fullfile(s.pathB, oReg(1).name)); Regs2n = tmpO.allRegs; trnumO = height(Regs2n);

    % ---- run folders (session 1 = self, session 2 = other) ----
    if s.firstRun == 1,     run1Tag = 'Run1*'; run2Tag = 'Run2*';
    elseif s.firstRun == 2, run1Tag = 'Run2*'; run2Tag = 'Run1*';
    else, error('FirstRun is %s', mat2str(s.firstRun));
    end
    r1 = dir(fullfile(s.imgDir, run1Tag)); r1 = r1([r1.isdir] & ~startsWith({r1.name}, '._'));
    r2 = dir(fullfile(s.imgDir, run2Tag)); r2 = r2([r2.isdir] & ~startsWith({r2.name}, '._'));
    if isempty(r1) || isempty(r2), error('Run folders not found in %s', s.imgDir); end
    EPI1Full = fullfile(s.imgDir, r1(1).name);
    EPI2Full = fullfile(s.imgDir, r2(1).name);

    % ---- stage on the internal disk ----
    subTmp = fullfile(localTmp, s.subID);
    if exist(subTmp, 'dir'), rmdir(subTmp, 's'); end
    EPI1Loc = fullfile(subTmp, 'sess1'); EPI2Loc = fullfile(subTmp, 'sess2');
    mkdir(EPI1Loc); mkdir(EPI2Loc);
    copy_run(EPI1Full, EPI1Loc, nuisName); copy_run(EPI2Full, EPI2Loc, nuisName);

    EP1Files = cellstr(spm_select('FPList', EPI1Loc, '^s8.*\.nii$'));
    EP2Files = cellstr(spm_select('FPList', EPI2Loc, '^s8.*\.nii$'));
    if isempty(EP1Files{1}) || isempty(EP2Files{1})
        error('No s8*.nii files found for %s', s.subID);
    end
    nuis1 = fullfile(EPI1Loc, nuisName); nuis2 = fullfile(EPI2Loc, nuisName);
    check_nuisance(nuis1, numel(EP1Files), nNuis, s.subID, 'self');
    check_nuisance(nuis2, numel(EP2Files), nNuis, s.subID, 'other');

    parts = {};
    for m = find(todo)
        M = MODELS(m);
        finalResDir = fullfile(s.outDir, M.resDirName);
        if exist(finalResDir, 'dir'), rmdir(finalResDir, 's'); end   % no done file, so incomplete
        resDir = fullfile(subTmp, M.resDirName);
        mkdir(resDir);

        matlabbatch = {};
        matlabbatch{1}.spm.stats.fmri_spec.dir = {resDir};
        matlabbatch{1}.spm.stats.fmri_spec.timing.units   = 'secs';
        matlabbatch{1}.spm.stats.fmri_spec.timing.RT      = TR;
        matlabbatch{1}.spm.stats.fmri_spec.timing.fmri_t  = fmriT;
        matlabbatch{1}.spm.stats.fmri_spec.timing.fmri_t0 = fmriT0;

        matlabbatch{1}.spm.stats.fmri_spec.sess(1) = build_session(EP1Files, Regs1n, trnumS, 'Self',  durSelf,  nuis1, M.singleCue, M.singleOutcome);
        matlabbatch{1}.spm.stats.fmri_spec.sess(2) = build_session(EP2Files, Regs2n, trnumO, 'Other', durOther, nuis2, M.singleCue, M.singleOutcome);

        matlabbatch{1}.spm.stats.fmri_spec.fact = struct('name', {}, 'levels', {});
        matlabbatch{1}.spm.stats.fmri_spec.bases.hrf.derivs = [0 0];
        matlabbatch{1}.spm.stats.fmri_spec.volt    = 1;
        matlabbatch{1}.spm.stats.fmri_spec.global  = 'None';
        matlabbatch{1}.spm.stats.fmri_spec.mthresh = 0.3;
        matlabbatch{1}.spm.stats.fmri_spec.mask    = {maskICV};
        matlabbatch{1}.spm.stats.fmri_spec.cvi     = 'FAST';

        matlabbatch{2}.spm.stats.fmri_est.spmmat = {fullfile(resDir, 'SPM.mat')};
        matlabbatch{2}.spm.stats.fmri_est.write_residuals = 0;
        matlabbatch{2}.spm.stats.fmri_est.method.Classical = 1;

        fprintf('[%s] %s: estimating (%d self trials, %d other trials)\n', s.subID, M.resDirName, trnumS, trnumO);
        spm_jobman('run', matlabbatch);

        % ---- verify the durations SPM used ----
        tmp = load(fullfile(resDir, 'SPM.mat'), 'SPM');
        if M.singleOutcome, pS = 'trialOOnsets_Self'; pO = 'trialOOnsets_Other';
        else,               pS = 'trialOOnsets';      pO = 'trialOOnsets';
        end
        dSelf  = outcome_durations(tmp.SPM.Sess(1), pS);
        dOther = outcome_durations(tmp.SPM.Sess(2), pO);
        nBeta  = numel(dir(fullfile(resDir, 'beta_*.nii')));
        nCol   = size(tmp.SPM.xX.X, 2);

        % ---- transfer results and update file paths in SPM.mat ----
        movefile(resDir, finalResDir);
        try
            spm_changepath(fullfile(finalResDir, 'SPM.mat'), EPI1Loc, EPI1Full);
            spm_changepath(fullfile(finalResDir, 'SPM.mat'), EPI2Loc, EPI2Full);
            spm_changepath(fullfile(finalResDir, 'SPM.mat'), resDir, finalResDir);
        catch
        end

        fid = fopen(fullfile(s.outDir, M.doneFileName), 'w');
        fprintf(fid, ['Done on %s\nself outcome duration(s) used: %s\nother outcome duration(s) used: %s\n' ...
            'betas: %d\ndesign columns: %d\nnuisance file: %s (%d columns per session)\n'], ...
            datestr(now), mat2str(dSelf), mat2str(dOther), nBeta, nCol, nuisName, nNuis);
        fclose(fid);

        parts{end+1} = sprintf('%s OK (self dur %s, other dur %s, %d betas)', ...
            M.resDirName, mat2str(dSelf), mat2str(dOther), nBeta); %#ok<AGROW>
    end

    rmdir(subTmp, 's'); subTmp = '';
    msg = sprintf('%s: %s', s.subID, strjoin(parts, ' | '));

catch ME
    if ~isempty(subTmp) && exist(subTmp, 'dir'), try, rmdir(subTmp, 's'); catch, end, end
    if ~isempty(ME.stack)
        msg = sprintf('%s: FAILED  %s (%s line %d)  %s', s.subID, ME.message, ME.stack(1).name, ME.stack(1).line, msg);
    else
        msg = sprintf('%s: FAILED  %s  %s', s.subID, ME.message, msg);
    end
    fprintf('%s\n', msg);
end
end

%% ==================== SESSION BUILDER ====================
function sess = build_session(EPFiles, Regs, trnum, tag, durOutcome, nuisFile, singleCue, singleOutcome)
% One session.
% singleCue     = true : one regressor per cue event (cue presentations, then bid outcomes).
% singleCue     = false: one cue regressor with modulators EP and Risk.
% singleOutcome = true : one regressor per pain outcome.
% singleOutcome = false: one outcome regressor with modulators Pain, PainPE, Surprise.

sess.scans = EPFiles;
c = 0;

c = c + 1;
sess.cond(c).name = 'gambleOnsets';
sess.cond(c).onset = Regs.gambleOnsets;
sess.cond(c).duration = 0;
sess.cond(c).tmod = 0;
sess.cond(c).pmod = struct('name', {'GambleRT'}, 'param', {Regs.gambleRT}, 'poly', {1});
sess.cond(c).orth = 1;

c = c + 1;
sess.cond(c).name = 'bidOnsets';
sess.cond(c).onset = Regs.bidOnsets;
sess.cond(c).duration = 0;
sess.cond(c).tmod = 0;
sess.cond(c).pmod = struct('name', {'bidRT'}, 'param', {Regs.bidRT}, 'poly', {1});
sess.cond(c).orth = 1;

cueOnsets = [Regs.cueOnsets; Regs.bidOOnsets];      % first half cue, second half bid outcome
if singleCue
    for k = 1:trnum*2
        c = c + 1;
        sess.cond(c).name = sprintf('CueOnsets_%s%d', tag, k);
        sess.cond(c).onset = cueOnsets(k);
        sess.cond(c).duration = 0;
        sess.cond(c).tmod = 0;
        sess.cond(c).pmod = struct('name', {}, 'param', {}, 'poly', {});
        sess.cond(c).orth = 1;
    end
else
    c = c + 1;
    sess.cond(c).name = 'cueOnsets';
    sess.cond(c).onset = cueOnsets;
    sess.cond(c).duration = 0;
    sess.cond(c).tmod = 0;
    sess.cond(c).pmod = struct('name', {'EP', 'Risk'}, ...
        'param', {[Regs.EP1; Regs.EP2], [Regs.Risk1; Regs.Risk2]}, 'poly', {1, 1});
    sess.cond(c).orth = 1;
end

if singleOutcome
    for k = 1:trnum
        c = c + 1;
        sess.cond(c).name = sprintf('trialOOnsets_%s%d', tag, k);
        sess.cond(c).onset = Regs.trialOOnsets(k);
        sess.cond(c).duration = durOutcome;
        sess.cond(c).tmod = 0;
        sess.cond(c).pmod = struct('name', {}, 'param', {}, 'poly', {});
        sess.cond(c).orth = 1;
    end
else
    c = c + 1;
    sess.cond(c).name = 'trialOOnsets';
    sess.cond(c).onset = Regs.trialOOnsets;
    sess.cond(c).duration = durOutcome;
    sess.cond(c).tmod = 0;
    sess.cond(c).pmod = struct('name', {'Pain', 'PainPE', 'Surprise'}, ...
        'param', {Regs.PainOutcome, Regs.PainPE, Regs.PainRiPE}, 'poly', {1, 1, 1});
    sess.cond(c).orth = 1;
end

c = c + 1;
sess.cond(c).name = 'rateOnsets';
sess.cond(c).onset = Regs.rateOnsets;
sess.cond(c).duration = 0;
sess.cond(c).tmod = 0;
sess.cond(c).pmod = struct('name', {'Rate', 'rateRT'}, 'param', {Regs.Rate, Regs.rateRT}, 'poly', {1, 1});
sess.cond(c).orth = 1;

sess.multi     = {''};
sess.regress   = struct('name', {}, 'val', {});
sess.multi_reg = {nuisFile};
sess.hpf       = 128;
end

%% ==================== HELPERS ====================
function copy_run(src, dst, nuisName)
% Stage smoothed EPI images and the 24-column nuisance-regressor file.
f = dir(fullfile(src, 's8*.nii'));
f = f(~startsWith({f.name}, '._'));
if isempty(f), error('No s8*.nii in %s', src); end
if ~exist(fullfile(src, nuisName), 'file')
    error('%s is missing in %s (it is written by OPP_FirstLevel_3GLMs_Dec2026.m)', nuisName, src);
end
for k = 1:numel(f)
    copyfile(fullfile(src, f(k).name), fullfile(dst, f(k).name));
end
copyfile(fullfile(src, nuisName), fullfile(dst, nuisName));
end

function check_nuisance(nuisFile, nScans, nNuis, subID, tag)
% The nuisance file must have one row per volume and 24 columns.
x = readmatrix(nuisFile);
if size(x, 1) ~= nScans || size(x, 2) ~= nNuis
    error('%s %s: nuisance file is %d x %d, expected %d x %d', subID, tag, size(x, 1), size(x, 2), nScans, nNuis);
end
if any(~isfinite(x(:))), error('%s %s: non-finite values in the nuisance file', subID, tag); end
end

function d = outcome_durations(sessStruct, prefix)
% Unique durations of the regressors whose name starts with prefix.
d = [];
for u = 1:numel(sessStruct.U)
    nm = sessStruct.U(u).name{1};
    if startsWith(nm, prefix)
        d = [d; sessStruct.U(u).dur(:)]; %#ok<AGROW>
    end
end
d = unique(d)';
end
