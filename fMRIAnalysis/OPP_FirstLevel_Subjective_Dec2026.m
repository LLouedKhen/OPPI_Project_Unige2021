%% OPP_FirstLevel_Subjective_Dec2026.m
% First-level subjective (Prelec) model on the preprocessed OPP data.
% Uses the same subject selection and design as the objective models.
%
% Run after OPP_FirstLevel_3GLMs_Dec2026.m; both scripts default to two workers.
%
% THE MODEL
%   Same design as GLM2026_Orth_Physio (OPP_FirstLevel_3GLMs_Dec2026.m),
%   with the objective modulators replaced by their subjective versions,
%   computed with the participant's Prelec probability-weighting parameters.
%
%   From the *selfRegressors2026* / *otherRegressors2026* files:
%     sEP1, sEP2       -> modulator "EP"    on the cue event
%     sRisk1, sRisk2   -> modulator "Risk1" on the cue event
%     sPE              -> modulator "PainPE" on the outcome event
%     sSurprise        -> modulator "Surp"   on the outcome event
%   From the *selfRegressors2024* / *otherRegressors2024* files:
%     all onsets, gambleRT, bidRT, rateRT, PainOutcome, Rate
%
%   Everything else is identical to GLM2026_Orth_Physio:
%     - session 1 = self, session 2 = other (run order from MasterOrder.mat)
%     - event durations: 0 s, except Other pain outcome (6 s)
%     - orthogonalization ON
%     - 24 nuisance regressors per session (18 PhysIO + 6 motion)
%     - HRF without derivatives, high-pass 128 s, FAST, mask_ICV
%     - the first 46 contrasts of ModelEPRiskCAT_ConMatrix.csv
%
% OUTPUTS
%   Results: Preproc2026/<subject>/GLM2026_Subjective_Orth_Physio/
%   Completed subjects are marked by DONE_GLM2026_Subjective_Orth_Physio.txt
%   and skipped on rerun.
%   Log: Preproc2026/OPP_GLMsubj2026_log_<date>_<time>.txt
%
% Requires SPM12.

clear; clc;

%% ======================= SETTINGS ========================================
S.ROOT       = '/path/to/ImagingData';
S.RAW_ROOT   = fullfile(S.ROOT, 'Dicom');             % raw run folders (nuisance files with the PhysIO regressors)
S.PRE_ROOT   = fullfile(S.ROOT, 'Preproc2026');       % preprocessed images
S.BEH_ROOT   = fullfile(S.ROOT, 'Behavioral');        % regressor files, MasterOrder.mat
S.CON_CSV    = fullfile(S.ROOT, 'Imaging_Analysis', 'ModelEPRiskCAT_ConMatrix.csv');
% Temporary directory for image staging and estimation, separate from
% the objective-model work directory. Results are transferred to PRE_ROOT
% before the temporary directory is cleared.
S.WORK_ROOT  = fullfile(getenv('HOME'), 'Documents', 'OPP_GLMsubj2026_work');

% Subjects processed at the same time (same value as the three-GLM script).
% Each needs about 5-8 GB on the internal disk while running. 1 = no pool.
S.N_WORKERS   = 2;
S.MIN_FREE_GB = 10;     % per worker

% {} = all subjects with FullData == 1, or a list, e.g. {'OPP107'}
S.SUBJECTS = {};

S.MODEL_NAME = 'GLM2026_Subjective_Orth_Physio';
S.ORTH       = 1;       % orthogonalization ON

% Design constants, same values as the three-GLM script
S.TR          = 1.1;    % seconds
S.MICRO_T     = 72;     % microtime resolution (time bins per TR)
S.MICRO_T0    = 36;     % microtime onset = bin 36 of 72 = mid-TR
S.HPF         = 128;    % high-pass filter cutoff in seconds (SPM default)
S.DUR_OUT_SELF  = 0;    % pain outcome duration, self (laser pulse)
S.DUR_OUT_OTHER = 6;    % pain outcome duration, other: 6 s, to match the objective model
S.N_CON       = 46;     % number of contrasts taken from the CSV
S.N_PHYSIO    = 18;     % PhysIO columns in the nuisance file of the raw run folder
S.N_MOTION    = 6;      % motion parameters
S.N_TASK      = 14;     % task columns per session (3 cue, 2 gamble, 2 bid, 4 outcome, 3 rating)

% Constant parametric modulators are not estimable. safe_pmod adds
% noise of scale 1e-6 when the standard deviation is below 1e-10.
% Each substitution is logged.
S.PMOD_MIN_SD = 1e-10;
S.PMOD_NOISE  = 1e-6;
%% ===================== END OF SETTINGS ====================================

assert(exist('spm', 'file') == 2, 'SPM12 is not on the MATLAB path.');
spm('Defaults', 'fMRI');
spm_jobman('initcfg');
if ~exist(S.WORK_ROOT, 'dir'), mkdir(S.WORK_ROOT); end
S.logFile = fullfile(S.PRE_ROOT, ['OPP_GLMsubj2026_log_' datestr(now, 'yyyymmdd_HHMMSS') '.txt']);

%% Contrasts from the CSV
conmat   = readtable(S.CON_CSV);
conNames = conmat{:, 1};
if ~iscell(conNames), conNames = cellstr(string(conNames)); end
W0 = table2array(conmat(:, 2:end));
W0(isnan(W0)) = 0;
nCon = min(size(W0, 1), S.N_CON);
S.conNames = conNames(1:nCon);
S.W0       = W0(1:nCon, :);
S.N_NUIS   = S.N_PHYSIO + S.N_MOTION;
S.csvNuis  = detect_csv_layout(S.W0, S.N_TASK, [S.N_NUIS, S.N_MOTION]);
logmsg(S.logFile, sprintf('Contrast CSV: %d contrasts used, written for %d nuisance columns per session.', ...
    nCon, S.csvNuis));

%% Subject lists
tmp   = load(fullfile(S.BEH_ROOT, 'MasterOrder.mat'));
order = tmp.order;
dB = dir(fullfile(S.BEH_ROOT, 'OPP*'));
dB = dB([dB.isdir] & ~startsWith({dB.name}, '._'));
dI = dir(fullfile(S.RAW_ROOT, 'OPP*'));
dI = dI([dI.isdir] & ~startsWith({dI.name}, '._'));
assert(numel(dB) == numel(dI), ...
    '%d behavioral folders but %d imaging folders.', numel(dB), numel(dI));
assert(numel(order.FullData) >= numel(dI), 'MasterOrder has fewer rows than subjects.');

jobs = {};
for i = 1:numel(dI)
    if order.FullData{i} ~= 1, continue; end
    if ~isempty(S.SUBJECTS) && ~ismember(dI(i).name, S.SUBJECTS), continue; end
    j.sub      = dI(i).name;
    j.behDir   = fullfile(S.BEH_ROOT, dB(i).name);
    j.firstRun = order.FirstRun{i};
    j.seed     = i;
    jobs{end+1} = j; %#ok<SAGROW>
end
logmsg(S.logFile, sprintf('%d subject(s) to process.', numel(jobs)));

%% Loop over subjects (parfor over subjects; each worker does one subject)
nJ = numel(jobs);
if S.N_WORKERS > 1
    gb = free_gb(S.WORK_ROOT);
    assert(isnan(gb) || gb >= S.N_WORKERS * S.MIN_FREE_GB, ...
        '%.1f GB free on the internal disk; %d workers need %d GB.', ...
        gb, S.N_WORKERS, S.N_WORKERS * S.MIN_FREE_GB);
    pool = gcp('nocreate');
    if isempty(pool) || pool.NumWorkers ~= S.N_WORKERS
        delete(pool);
        parpool(S.N_WORKERS);
    end
    maxWorkers = S.N_WORKERS;
else
    maxWorkers = 0;
end

ok = false(nJ, 1);
parfor (k = 1:nJ, maxWorkers)
    ok(k) = run_subject_safely(jobs{k}, S);
end

subs = cellfun(@(j) j.sub, jobs, 'UniformOutput', false);
if all(ok)
    logmsg(S.logFile, 'All subjects finished without error.');
else
    logmsg(S.logFile, sprintf('Finished. Failed: %s', strjoin(subs(~ok), ' ')));
end
fprintf('Log file: %s\n', S.logFile);


%% ==========================================================================
%  WORKER FUNCTIONS
%  ==========================================================================

function ok = run_subject_safely(j, S)
    ok = true;
    try
        spm('Defaults', 'fMRI');
        spm_jobman('initcfg');
        spm_get_defaults('cmdline', true);
        t0 = tic;
        logmsg(S.logFile, sprintf('%s: START', j.sub));
        run_subject(j, S);
        logmsg(S.logFile, sprintf('%s: DONE in %.0f minutes.', j.sub, toc(t0)/60));
    catch ME
        ok = false;
        logmsg(S.logFile, sprintf('%s: ERROR. %s', j.sub, ...
            getReport(ME, 'extended', 'hyperlinks', 'off')));
    end
end


function run_subject(j, S)
    sub    = j.sub;
    outSub = fullfile(S.PRE_ROOT, sub);
    rawSub = fullfile(S.RAW_ROOT, sub, [sub 'Images']);
    assert(exist(fullfile(outSub, 'preproc2026_DONE.txt'), 'file') == 2, ...
        'Preprocessing is not finished for %s.', sub);

    doneFile = fullfile(outSub, ['DONE_' S.MODEL_NAME '.txt']);
    if exist(doneFile, 'file')
        logmsg(S.logFile, sprintf('%s: already done, skipped.', sub));
        return;
    end

    % ---- 2024 files: onsets, RTs, PainOutcome, Rate ----
    R = cell(1, 2);
    pats = {'*selfRegressors2024*', '*otherRegressors2024*'};
    for s = 1:2
        d = dir(fullfile(j.behDir, pats{s}));
        d = d(~startsWith({d.name}, '._'));
        assert(numel(d) == 1, '%s: %d files match %s', sub, numel(d), pats{s});
        tmp  = load(fullfile(j.behDir, d.name));
        R{s} = tmp.allRegs;
    end
    % For all-zero Other ratings, the Rate modulator is replaced by seeded
    % random values to permit estimation in SPM. The seed matches the
    % objective-model script.
    if sum(R{2}.Rate) == 0
        rng(j.seed);
        R{2}.Rate = rand(height(R{2}), 1);
        logmsg(S.logFile, sprintf('%s: OTHER ratings all 0, Rate modulator set to random numbers.', sub));
    end

    % ---- 2026 files: subjective (Prelec) EP, Risk, PE, Surprise ----
    sessLabel = {'SELF', 'OTHER'};
    P = cell(1, 2);
    pats = {'*selfRegressors2026*', '*otherRegressors2026*'};
    rng(1000 + j.seed);     % fixed seed for the 1e-6 noise
    for s = 1:2
        d = dir(fullfile(j.behDir, pats{s}));
        d = d(~startsWith({d.name}, '._'));
        assert(numel(d) == 1, '%s: %d files match %s', sub, numel(d), pats{s});
        sR = load(fullfile(j.behDir, d.name));
        need = {'sEP1', 'sEP2', 'sRisk1', 'sRisk2', 'sPE', 'sSurprise'};
        miss = need(~isfield(sR, need));
        assert(isempty(miss), '%s: %s has no variable %s.', sub, d.name, strjoin(miss, ', '));

        tag = sprintf('%s %s', sub, sessLabel{s});
        P{s}.EP   = safe_pmod([sR.sEP1(:);   sR.sEP2(:)],   [tag ' EP'],       S);
        P{s}.Risk = safe_pmod([sR.sRisk1(:); sR.sRisk2(:)], [tag ' Risk'],     S);
        P{s}.PE   = safe_pmod(sR.sPE,                       [tag ' PE'],       S);
        P{s}.Surp = safe_pmod(sR.sSurprise,                 [tag ' Surprise'], S);

        % One modulator value per event is required
        nCue = numel(R{s}.cueOnsets) + numel(R{s}.bidOOnsets);
        nOut = numel(R{s}.trialOOnsets);
        assert(numel(P{s}.EP) == nCue && numel(P{s}.Risk) == nCue, ...
            '%s: %d cue events but %d sEP and %d sRisk values.', tag, nCue, numel(P{s}.EP), numel(P{s}.Risk));
        assert(numel(P{s}.PE) == nOut && numel(P{s}.Surp) == nOut, ...
            '%s: %d outcome events but %d sPE and %d sSurprise values.', tag, nOut, numel(P{s}.PE), numel(P{s}.Surp));
        allv = [P{s}.EP; P{s}.Risk; P{s}.PE; P{s}.Surp];
        assert(all(isfinite(allv)), '%s: NaN or Inf in the subjective regressors.', tag);
    end

    % ---- Run folders: session 1 = self, session 2 = other ----
    if j.firstRun == 1
        runPat = {'Run1*', 'Run2*'};
    else
        runPat = {'Run2*', 'Run1*'};
    end

    workSub = fullfile(S.WORK_ROOT, sub);
    if exist(workSub, 'dir'), rmdir(workSub, 's'); end
    mkdir(workSub);

    scans = cell(1, 2);
    nuis  = cell(1, 2);
    for s = 1:2
        dNew = dir(fullfile(outSub, runPat{s}));
        dNew = dNew([dNew.isdir]);
        assert(numel(dNew) == 1, '%s: %d folders match %s in Preproc2026.', sub, numel(dNew), runPat{s});
        runName = dNew.name;
        newRun  = fullfile(outSub, runName);
        oldRun  = fullfile(rawSub, runName);
        workRun = fullfile(workSub, runName);
        mkdir(workRun);

        % Motion parameters from the preprocessing (6 columns)
        rpNew = select_files(newRun, '^rp_.*\.txt$');
        assert(numel(rpNew) == 1, '%s %s: %d new rp files.', sub, runName, numel(rpNew));
        mot = load(rpNew{1}, '-ascii');
        assert(size(mot, 2) == S.N_MOTION, '%s %s: new rp file has %d columns.', sub, runName, size(mot, 2));

        % Nuisance file of the raw run folder: 18 PhysIO columns + 6 motion columns
        rpOld = select_files(oldRun, '^rp.*\.txt$');
        assert(numel(rpOld) == 1, '%s %s: %d old rp files.', sub, runName, numel(rpOld));
        old = readmatrix(rpOld{1});
        assert(size(old, 2) == S.N_NUIS, ...
            '%s %s: old rp file has %d columns, expected %d (physio not in it).', ...
            sub, runName, size(old, 2), S.N_NUIS);
        assert(size(old, 1) == size(mot, 1), ...
            '%s %s: old rp file has %d rows, new one %d.', sub, runName, size(old, 1), size(mot, 1));
        phys = old(:, 1:S.N_PHYSIO);
        assert(~any(isnan(phys(:))), '%s %s: NaN in the physio columns.', sub, runName);

        % Copy the smoothed images to the work folder
        copyfile(fullfile(newRun, 's8w*.nii'), workRun);
        scans{s} = select_files(workRun, '^s8w.*\.nii$');
        assert(numel(scans{s}) == size(mot, 1), ...
            '%s %s: %d images but %d rows of motion parameters.', ...
            sub, runName, numel(scans{s}), size(mot, 1));

        % Same nuisance file as GLM2026_Orth_Physio (18 PhysIO + 6 motion)
        nuis{s} = fullfile(workRun, 'nuisance24_physio18_motion6.txt');
        writematrix([phys mot], nuis{s}, 'Delimiter', ' ');
        if ~exist(fullfile(newRun, 'nuisance24_physio18_motion6.txt'), 'file')
            copyfile(nuis{s}, newRun);
        end
        logmsg(S.logFile, sprintf('%s: session %d = %s, %d volumes.', sub, s, runName, numel(scans{s})));
    end

    % ---- The model ----
    resDir = fullfile(workSub, S.MODEL_NAME);
    mkdir(resDir);

    spec = struct;
    spec.dir            = {resDir};
    spec.timing.units   = 'secs';
    spec.timing.RT      = S.TR;
    spec.timing.fmri_t  = S.MICRO_T;
    spec.timing.fmri_t0 = S.MICRO_T0;
    durOut  = [S.DUR_OUT_SELF S.DUR_OUT_OTHER];
    epNames = {'EP ', 'EP1 '};          % modulator names
    for s = 1:2
        T = R{s};
        spec.sess(s).scans = scans{s};
        spec.sess(s).cond(1) = make_cond('cueOnsets', [T.cueOnsets; T.bidOOnsets], 0, ...
            {epNames{s}, P{s}.EP; 'Risk1', P{s}.Risk}, S.ORTH);
        spec.sess(s).cond(2) = make_cond('gambleOnsets', T.gambleOnsets, 0, ...
            {'GambleRT', T.gambleRT}, S.ORTH);
        spec.sess(s).cond(3) = make_cond('bidOnsets', T.bidOnsets, 0, ...
            {'bidRT', T.bidRT}, S.ORTH);
        spec.sess(s).cond(4) = make_cond('trialOOnsets', T.trialOOnsets, durOut(s), ...
            {'PainOutcome', T.PainOutcome; 'PainPE', P{s}.PE; 'Surp', P{s}.Surp}, S.ORTH);
        spec.sess(s).cond(5) = make_cond('rateOnsets', T.rateOnsets, 0, ...
            {'rateRT', T.rateRT; 'Rate', T.Rate}, S.ORTH);
        spec.sess(s).multi     = {''};
        spec.sess(s).regress   = struct('name', {}, 'val', {});
        spec.sess(s).multi_reg = nuis(s);
        spec.sess(s).hpf       = S.HPF;
    end
    spec.fact             = struct('name', {}, 'levels', {});
    spec.bases.hrf.derivs = [0 0];
    spec.volt             = 1;
    spec.global           = 'None';
    spec.mthresh          = 0.3;
    spec.mask             = {fullfile(spm('Dir'), 'tpm', 'mask_ICV.nii')};
    spec.cvi              = 'FAST';

    mb = {}; mb{1}.spm.stats.fmri_spec = spec;
    spm_jobman('run', mb);

    spmMat = fullfile(resDir, 'SPM.mat');
    mb = {};
    mb{1}.spm.stats.fmri_est.spmmat           = {spmMat};
    mb{1}.spm.stats.fmri_est.write_residuals  = 0;
    mb{1}.spm.stats.fmri_est.method.Classical = 1;
    spm_jobman('run', mb);

    % Check the design has the expected number of columns before writing
    % contrasts: 2 x (14 task + 24 nuisance) + 2 session constants = 78.
    tmp = load(spmMat, 'SPM');
    nExp = 2 * (S.N_TASK + S.N_NUIS) + 2;
    assert(size(tmp.SPM.xX.X, 2) == nExp, ...
        '%s: design has %d columns, expected %d.', sub, size(tmp.SPM.xX.X, 2), nExp);

    W = remap_contrasts(S.W0, S.N_TASK, S.csvNuis, S.N_NUIS);
    mb = {};
    mb{1}.spm.stats.con.spmmat = {spmMat};
    for c = 1:size(W, 1)
        mb{1}.spm.stats.con.consess{c}.tcon.name    = S.conNames{c};
        mb{1}.spm.stats.con.consess{c}.tcon.weights = W(c, :);
        mb{1}.spm.stats.con.consess{c}.tcon.sessrep = 'none';
    end
    mb{1}.spm.stats.con.delete = 0;
    spm_jobman('run', mb);

    % Transfer results and update file paths in SPM.mat
    outRes = fullfile(outSub, S.MODEL_NAME);
    if exist(outRes, 'dir'), rmdir(outRes, 's'); end
    movefile(resDir, outRes);
    try
        spm_changepath(fullfile(outRes, 'SPM.mat'), workSub, outSub);
    catch ME
        logmsg(S.logFile, sprintf('%s: WARNING, paths in SPM.mat not updated (%s).', sub, ME.message));
    end
    fid = fopen(doneFile, 'w');
    fprintf(fid, 'Model: %s\nFinished: %s\nOrthogonalization: %d\nNuisance columns per session: %d\n', ...
        S.MODEL_NAME, datestr(now), S.ORTH, S.N_NUIS);
    fprintf(fid, 'Pain outcome duration: self %g s, other %g s\n', S.DUR_OUT_SELF, S.DUR_OUT_OTHER);
    fprintf(fid, 'Subjective regressors: sEP1/sEP2, sRisk1/sRisk2, sPE, sSurprise (Regressors2026 files)\n');
    fclose(fid);
    logmsg(S.logFile, sprintf('%s: %s finished.', sub, S.MODEL_NAME));

    rmdir(workSub, 's');
end


function v = safe_pmod(v, label, S)
% Add noise of scale 1e-6 to constant modulators to permit estimation.
% Each substitution is logged.
    v = double(v(:));
    if std(v) < S.PMOD_MIN_SD
        v = v + randn(size(v)) * S.PMOD_NOISE;
        logmsg(S.logFile, sprintf('%s: same value on every trial, noise of %g added.', label, S.PMOD_NOISE));
    end
end


function c = make_cond(name, onset, duration, pmods, orthFlag)
% One condition. pmods = {name, values; name, values; ...}
    c.name     = name;
    c.onset    = double(onset(:));
    c.duration = duration;
    c.tmod     = 0;
    c.pmod     = struct('name', {}, 'param', {}, 'poly', {});
    for k = 1:size(pmods, 1)
        c.pmod(k).name  = pmods{k, 1};
        c.pmod(k).param = double(pmods{k, 2}(:));
        c.pmod(k).poly  = 1;
    end
    c.orth = orthFlag;
end


function nNuis = detect_csv_layout(W0, nTask, candidates)
% Detect the nuisance-column layout of the contrast CSV.
% Valid layouts contain nonzero weights only in task columns
% (columns 1-14 of session 1 or of session 2).
    fits = false(size(candidates));
    for k = 1:numel(candidates)
        per  = nTask + candidates(k);
        task = [1:nTask, per + (1:nTask)];
        rest = setdiff(1:size(W0, 2), task);
        fits(k) = all(all(W0(:, rest) == 0));
    end
    assert(any(fits), ['The contrast CSV does not fit a layout with %s nuisance columns ' ...
        'per session: some weights sit on nuisance or constant columns.'], mat2str(candidates));
    nNuis = candidates(find(fits, 1, 'first'));
end


function W = remap_contrasts(W0, nTask, nNuisCsv, nNuisNew)
% Map contrast weights to a design with nNuisNew nuisance
% columns per session. Session constants (last 2 columns) get weight 0.
    perCsv = nTask + nNuisCsv;
    perNew = nTask + nNuisNew;
    W = zeros(size(W0, 1), 2 * perNew + 2);
    W(:, 1:nTask) = W0(:, 1:nTask);
    nAvail = min(nTask, size(W0, 2) - perCsv);
    if nAvail > 0
        W(:, perNew + (1:nAvail)) = W0(:, perCsv + (1:nAvail));
    end
end


function files = select_files(folder, pattern)
    p = spm_select('FPList', folder, pattern);
    if isempty(p), files = {}; else, files = cellstr(p); end
end


function gb = free_gb(folder)
    try
        gb = double(java.io.File(folder).getUsableSpace) / 1e9;
    catch
        gb = NaN;
    end
end


function logmsg(logFile, msg)
    line = sprintf('[%s] %s', datestr(now, 'yyyy-mm-dd HH:MM:SS'), msg);
    fprintf('%s\n', line);
    fid = fopen(logFile, 'a');
    if fid > 0
        fprintf(fid, '%s\n', line);
        fclose(fid);
    end
end
