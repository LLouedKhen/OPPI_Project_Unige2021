%% OPP_FirstLevel_3GLMs_Dec2026.m
% First-level models for data processed by OPP_Preprocess_STC_Dec2026.m.
%
% THE MODEL
%   - session 1 = self, session 2 = other (run order from MasterOrder.mat)
%   - five conditions per session, 14 task columns:
%       cue (cue presentation onsets, then bid-outcome onsets, in one
%           regressor) with modulators EP and Risk
%       gamble with modulator GambleRT
%       bid with modulator bidRT
%       pain outcome with modulators PainOutcome, PainPE, Surp
%       rating with modulators rateRT, Rate
%   - regressors from the *selfRegressors2024* / *otherRegressors2024* files
%     (EP1/EP2, Risk1/Risk2, PainOutcome, PainPE, PainRiPE = Surp)
%   - event durations: 0 s, except Other pain outcome (6 s)
%   - HRF without derivatives, high-pass 128 s, FAST, mask_ICV
%   - the first 46 contrasts of ModelEPRiskCAT_ConMatrix.csv
%
% THE THREE VERSIONS (same design, three settings)
%   GLM2026_Orth_Physio    orthogonalization ON,  24 nuisance regressors
%   GLM2026_NoOrth_Physio  orthogonalization OFF, 24 nuisance regressors
%   GLM2026_Orth_NoPhysio  orthogonalization ON,   6 nuisance regressors
%   GLM2026_Orth_Physio is the model reported in the main text.
%
% NUISANCE REGRESSORS
%   The nuisance file in each raw run folder (rp*.txt) holds 24 columns:
%   columns 1-18 = the TAPAS PhysIO cardiac/respiratory regressors,
%   columns 19-24 = motion parameters.
%   The 18 PhysIO columns depend only on the physiological recording and
%   the scan timing. They are combined with the 6 motion parameters written
%   by OPP_Preprocess_STC_Dec2026.m, and the result is saved as
%   nuisance24_physio18_motion6.txt in each preprocessed run folder.
%   "NoPhysio" uses the 6 motion parameters only.
%
% CONTRASTS
%   Contrast weights in the CSV are indexed by design-matrix column.
%   The nuisance-column layout (24 or 6 per session) is detected and
%   weights are mapped to each model. Nonzero nuisance or constant
%   weights trigger an error.
%
% OUTPUTS
%   Results: Preproc2026/<subject>/<model name>/
%   Completed models are marked by DONE_<model name>.txt and skipped on rerun.
%
% Requires SPM12.

clear; clc;

%% ======================= SETTINGS ========================================
S.ROOT       = '/path/to/ImagingData';
S.RAW_ROOT   = fullfile(S.ROOT, 'Dicom');             % raw run folders (nuisance files with the PhysIO regressors)
S.PRE_ROOT   = fullfile(S.ROOT, 'Preproc2026');       % preprocessed images
S.BEH_ROOT   = fullfile(S.ROOT, 'Behavioral');        % regressor files, MasterOrder.mat
S.CON_CSV    = fullfile(S.ROOT, 'Imaging_Analysis', 'ModelEPRiskCAT_ConMatrix.csv');
% Temporary directory for image staging and model estimation. Results
% are transferred to PRE_ROOT before the temporary directory is cleared.
S.WORK_ROOT  = fullfile(getenv('HOME'), 'Documents', 'OPP_GLM2026_work');

% Subjects processed at the same time. Each needs about 5-8 GB on the
% internal disk while running. 1 = no parallel pool.
S.N_WORKERS   = 2;
S.MIN_FREE_GB = 10;     % per worker

% {} = all subjects with FullData == 1, or a list, e.g. {'OPP107'}
S.SUBJECTS = {};

% Design constants
S.TR          = 1.1;    % seconds
S.MICRO_T     = 72;     % microtime resolution (time bins per TR)
S.MICRO_T0    = 36;     % microtime onset = bin 36 of 72 = mid-TR
S.HPF         = 128;    % high-pass filter cutoff in seconds (SPM default)
S.DUR_OUT_SELF  = 0;    % pain outcome duration, self (laser pulse)
S.DUR_OUT_OTHER = 6;    % pain outcome duration, other (symbol on screen)
S.N_CON       = 46;     % number of contrasts taken from the CSV
S.N_PHYSIO    = 18;     % PhysIO columns in the nuisance file of the raw run folder
S.N_MOTION    = 6;      % motion parameters

% The three models: name, orthogonalization (1/0), physio regressors (true/false)
S.MODELS = struct( ...
    'name',   {'GLM2026_Orth_Physio', 'GLM2026_NoOrth_Physio', 'GLM2026_Orth_NoPhysio'}, ...
    'orth',   {1, 0, 1}, ...
    'physio', {true, true, false});
%% ===================== END OF SETTINGS ====================================

assert(exist('spm', 'file') == 2, 'SPM12 is not on the MATLAB path.');
spm('Defaults', 'fMRI');
spm_jobman('initcfg');
if ~exist(S.WORK_ROOT, 'dir'), mkdir(S.WORK_ROOT); end
S.logFile = fullfile(S.PRE_ROOT, ['OPP_GLM2026_log_' datestr(now, 'yyyymmdd_HHMMSS') '.txt']);

%% Contrasts from the CSV
conmat   = readtable(S.CON_CSV);
conNames = conmat{:, 1};
if ~iscell(conNames), conNames = cellstr(string(conNames)); end
W0 = table2array(conmat(:, 2:end));
W0(isnan(W0)) = 0;
nCon = min(size(W0, 1), S.N_CON);
S.conNames = conNames(1:nCon);
S.W0       = W0(1:nCon, :);
% 14 task columns per session: cue 3 (event, EP, Risk), gamble 2, bid 2,
% outcome 4 (event, PainOutcome, PainPE, Surp), rating 3.
S.N_TASK = 14;
S.csvNuis = detect_csv_layout(S.W0, S.N_TASK, [S.N_PHYSIO + S.N_MOTION, S.N_MOTION]);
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

    % Models pending estimation
    todo = false(1, numel(S.MODELS));
    for m = 1:numel(S.MODELS)
        todo(m) = ~exist(fullfile(outSub, ['DONE_' S.MODELS(m).name '.txt']), 'file');
    end
    if ~any(todo)
        logmsg(S.logFile, sprintf('%s: all models already done, skipped.', sub));
        return;
    end

    % ---- Regressors (2024 files, objective) ----
    R = cell(1, 2);
    pats = {'*selfRegressors2024*', '*otherRegressors2024*'};
    for s = 1:2
        d = dir(fullfile(j.behDir, pats{s}));
        d = d(~startsWith({d.name}, '._'));
        assert(numel(d) == 1, '%s: %d files match %s', sub, numel(d), pats{s});
        tmp  = load(fullfile(j.behDir, d.name));
        R{s} = tmp.allRegs;
    end
    % For all-zero Other ratings, the Rate modulator is replaced by
    % seeded random values to permit estimation in SPM. The subject-specific
    % seed is identical across the three model variants.
    if sum(R{2}.Rate) == 0
        rng(j.seed);
        R{2}.Rate = rand(height(R{2}), 1);
        logmsg(S.logFile, sprintf('%s: OTHER ratings all 0, Rate modulator set to random numbers.', sub));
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
    nuis  = cell(2, 2);    % {session, 1} = 24 columns, {session, 2} = 6 columns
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
        assert(size(old, 2) == S.N_PHYSIO + S.N_MOTION, ...
            '%s %s: old rp file has %d columns, expected %d (physio not in it).', ...
            sub, runName, size(old, 2), S.N_PHYSIO + S.N_MOTION);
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

        nuis{s, 1} = fullfile(workRun, 'nuisance24_physio18_motion6.txt');
        nuis{s, 2} = fullfile(workRun, 'nuisance6_motion.txt');
        writematrix([phys mot], nuis{s, 1}, 'Delimiter', ' ');
        writematrix(mot,        nuis{s, 2}, 'Delimiter', ' ');
        copyfile(nuis{s, 1}, newRun);
        copyfile(nuis{s, 2}, newRun);
        logmsg(S.logFile, sprintf('%s: session %d = %s, %d volumes.', sub, s, runName, numel(scans{s})));
    end

    % ---- The three models ----
    for m = find(todo)
        M      = S.MODELS(m);
        resDir = fullfile(workSub, M.name);
        if exist(resDir, 'dir'), rmdir(resDir, 's'); end
        mkdir(resDir);
        if M.physio, nCol = 1; nNuis = S.N_PHYSIO + S.N_MOTION;
        else,        nCol = 2; nNuis = S.N_MOTION;
        end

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
                {epNames{s}, [T.EP1; T.EP2]; 'Risk1', [T.Risk1; T.Risk2]}, M.orth);
            spec.sess(s).cond(2) = make_cond('gambleOnsets', T.gambleOnsets, 0, ...
                {'GambleRT', T.gambleRT}, M.orth);
            spec.sess(s).cond(3) = make_cond('bidOnsets', T.bidOnsets, 0, ...
                {'bidRT', T.bidRT}, M.orth);
            spec.sess(s).cond(4) = make_cond('trialOOnsets', T.trialOOnsets, durOut(s), ...
                {'PainOutcome', T.PainOutcome; 'PainPE', T.PainPE; 'Surp', T.PainRiPE}, M.orth);
            spec.sess(s).cond(5) = make_cond('rateOnsets', T.rateOnsets, 0, ...
                {'rateRT', T.rateRT; 'Rate', T.Rate}, M.orth);
            spec.sess(s).multi     = {''};
            spec.sess(s).regress   = struct('name', {}, 'val', {});
            spec.sess(s).multi_reg = nuis(s, nCol);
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

        % Check the design has the expected number of columns before
        % writing contrasts: 2 x (14 task + nuisance) + 2 session constants.
        tmp = load(spmMat, 'SPM');
        nExp = 2 * (S.N_TASK + nNuis) + 2;
        assert(size(tmp.SPM.xX.X, 2) == nExp, ...
            '%s %s: design has %d columns, expected %d.', sub, M.name, size(tmp.SPM.xX.X, 2), nExp);

        W = remap_contrasts(S.W0, S.N_TASK, S.csvNuis, nNuis);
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
        outRes = fullfile(outSub, M.name);
        if exist(outRes, 'dir'), rmdir(outRes, 's'); end
        movefile(resDir, outRes);
        try
            spm_changepath(fullfile(outRes, 'SPM.mat'), workSub, outSub);
        catch ME
            logmsg(S.logFile, sprintf('%s %s: WARNING, paths in SPM.mat not updated (%s).', ...
                sub, M.name, ME.message));
        end
        fid = fopen(fullfile(outSub, ['DONE_' M.name '.txt']), 'w');
        fprintf(fid, 'Model: %s\nFinished: %s\nOrthogonalization: %d\nNuisance columns per session: %d\n', ...
            M.name, datestr(now), M.orth, nNuis);
        fprintf(fid, 'Pain outcome duration: self %g s, other %g s\n', S.DUR_OUT_SELF, S.DUR_OUT_OTHER);
        fclose(fid);
        logmsg(S.logFile, sprintf('%s: %s finished.', sub, M.name));
    end

    rmdir(workSub, 's');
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
