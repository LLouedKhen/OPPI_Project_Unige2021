%% OPP_Preprocess_STC_Dec2026.m
% Preprocessing of the OPP fMRI data in SPM12, all subjects, in parallel over
% subjects (parfor, N_WORKERS at a time; set N_WORKERS = 1 for no parallel).
% Subject-level parallel processing is optional.
%
% Acquisition: Siemens Prisma 3T, multiband factor 6, 72 slices, TR 1.1 s,
% 2 mm isotropic voxels, phase encoding A >> P.
%
% PREPROCESSING PIPELINE
%   0. Copies the raw images (f*.nii of each Run folder, the fieldmap phase
%      and magnitude, the T1) to a work folder on the internal disk.
%      Nothing in the raw subject folders is modified or deleted.
%   1. Slice timing with the slice acquisition times in ms.
%   2. Voxel displacement map (VDM) from the phase-difference image and the
%      short-echo magnitude image of the fieldmap.
%   3. Realign & Unwarp.
%   4. Bias correction of the functional images.
%   5. Coregistration of the T1 to the mean functional image.
%   6. Segmentation of the T1.
%   7. Normalization to MNI, 2 mm voxels.
%   8. Smoothing, 8 mm.
%   9. Copies the results to OUT_ROOT/<subject>/ and deletes the work folder.
%
% RESULT NAMES
%   Smoothed normalized images: s8wbuaf*.nii
%   Motion parameters:          rp_*.txt in each run folder of OUT_ROOT.
%
% RESUMING
%   Completed subjects are marked by preproc2026_STC_DONE.txt and
%   skipped on rerun. Subject-specific failures are logged; processing
%   continues for the remaining subjects.
%
% Requires SPM12 and the SPM bias-correction toolbox (spm.tools.biasCorrect).

clear; clc;

%% ======================= SETTINGS ==========================================

% ---- Folders ----
% Raw subject directories (read only).
S.RAW_ROOT  = '/path/to/ImagingData/Dicom';
% Preprocessed data directory. Existing subject results are replaced
% only after successful preprocessing.
S.OUT_ROOT  = '/path/to/ImagingData/Preproc2026';
% Temporary processing directory, cleared after each subject.
S.WORK_ROOT = fullfile(getenv('HOME'), 'Documents', 'OPP_Preproc2026STC_work');
% Minimum free disk space in GB; approximately 10-15 GB per subject.
S.MIN_FREE_GB = 15;

% ---- Parallel processing ----
% Number of subjects processed at the same time (parfor over subjects).
% 1 = serial execution (no parallel pool).
% Each subject being processed needs about 10-15 GB on the internal disk
% and about 2-3 GB of RAM.
S.N_WORKERS = 2;

% ---- Which subjects ----
% {} = all folders named OPP followed by three digits.
% Or a list, e.g. S.SUBJECTS = {'OPP107'};
S.SUBJECTS = {};

% ---- Acquisition (read from the image headers of OPP107) ----
S.TR_S     = 1.1;   % seconds; header says TR=1100ms
S.N_SLICES = 72;    % header says 112 x 112 x 72

% ---- Slice timing ----
% SLICE_TIMES_MS = the time in milliseconds, counted from the start of the
% volume, at which each of the 72 slices was acquired, read from the DICOM
% header (field MosaicRefAcqTimes). The 12 numbers are the times of slices
% 1 to 12. The header repeats the same 12 numbers for slices 13-24, 25-36,
% 37-48, 49-60 and 61-72, because the multiband factor is 6: six slices,
% 12 slices apart, are acquired at the same time.
% repmat(..., 1, 6) expands the 12 acquisition times to 72 slices.
S.DO_SLICE_TIMING = true;
S.SLICE_TIMES_MS  = repmat([807.5 0 540 90 627.5 180 717.5 360 897.5 450 987.5 270], 1, 6);
% Reference time in ms. 550 = half of the TR (1100 ms), i.e. mid-volume.
% The first-level models use microtime resolution 72 and onset bin 36,
% corresponding to the middle of the TR.
S.REF_TIME_MS     = 550;

% ---- Fieldmap ----
% true  = compute a VDM and use it in Realign & Unwarp.
% false = Realign & Unwarp without a fieldmap (corrects motion and the
%         motion-related changes in distortion, not the static distortion).
S.USE_FIELDMAP = true;
% Echo times of the fieldmap in ms. Read from the headers:
% the two magnitude images say TE=4.92ms and TE=7.38ms.
S.TE_SHORT_MS = 4.92;
S.TE_LONG_MS  = 7.38;
% Blip direction: -1 or +1. The protocol gives phase encoding A >> P;
% -1 is also the value in SPM's pm_defaults.m.
S.BLIP_DIR = -1;
% Total EPI readout time in ms = echo spacing (ms) x number of
% phase-encode lines / in-plane acceleration factor. From the scanner
% protocol: echo spacing 0.59 ms, EPI factor 112, no in-plane acceleration.
% 0.59 x 112 / 1 = 66.08 ms.
S.TOTAL_READOUT_MS = 66.08;
% Brain masking of the fieldmap. 0 = off, the value in SPM's pm_defaults.m.
S.MASK_BRAIN = 0;
% Which functional volume of each run the VDM is matched to.
S.VDM_REF_VOLUME = 5;

% ---- Bias correction of the functional images ----
% 'toolbox' = the SPM bias-correction add-on toolbox
%             (spm.tools.biasCorrect), called once per run and once for
%             the mean image. Prefix 'b'.
% 'spm'     = the same operation with standard SPM only: the mean
%             functional image is segmented, SPM saves its bias field,
%             and every volume is multiplied by it. Prefix 'b'.
% 'none'    = no bias correction.
S.BIAS_METHOD = 'toolbox';

% ---- Normalization and smoothing ----
S.VOX_MM      = [2 2 2];                    % output voxel size in mm
S.BB          = [-78 -112 -70; 78 76 85];   % SPM default bounding box, mm
S.SMOOTH_FWHM = [8 8 8];                    % smoothing kernel in mm
% true = also keep the normalized, unsmoothed images (wb*.nii).
% Retaining unsmoothed volumes increases storage requirements.
S.KEEP_UNSMOOTHED = false;

%% ========================= END OF SETTINGS ================================

%% Checks before starting
assert(exist('spm', 'file') == 2, 'SPM12 is not on the MATLAB path.');
spm('Defaults', 'fMRI');
spm_jobman('initcfg');

assert(exist(S.RAW_ROOT, 'dir') == 7, 'RAW_ROOT not found: %s', S.RAW_ROOT);
if S.DO_SLICE_TIMING
    assert(numel(S.SLICE_TIMES_MS) == S.N_SLICES, ...
        'SLICE_TIMES_MS must contain %d numbers (one per slice).', S.N_SLICES);
    assert(all(S.SLICE_TIMES_MS >= 0) && all(S.SLICE_TIMES_MS < S.TR_S*1000), ...
        'SLICE_TIMES_MS must be in milliseconds, between 0 and the TR.');
end
if S.USE_FIELDMAP
    assert(~isnan(S.TOTAL_READOUT_MS), ['TOTAL_READOUT_MS is not filled in. ' ...
        'Enter the value from the protocol, or set USE_FIELDMAP = false.']);
    assert(ismember(S.BLIP_DIR, [-1 1]), 'BLIP_DIR must be -1 or 1.');
end
if ~exist(S.OUT_ROOT,  'dir'), mkdir(S.OUT_ROOT);  end
if ~exist(S.WORK_ROOT, 'dir'), mkdir(S.WORK_ROOT); end

S.logFile = fullfile(S.OUT_ROOT, ...
    ['OPP_Preproc2026_log_' datestr(now, 'yyyymmdd_HHMMSS') '.txt']);

%% Subject list
d     = dir(fullfile(S.RAW_ROOT, 'OPP*'));
d     = d([d.isdir]);
names = {d.name};
names = names(~cellfun(@isempty, regexp(names, '^OPP\d{3}$', 'once')));
names = sort(names);
if ~isempty(S.SUBJECTS)
    missing = setdiff(S.SUBJECTS, names);
    assert(isempty(missing), 'Subject folder(s) not found: %s', strjoin(missing, ', '));
    names = intersect(names, S.SUBJECTS, 'stable');
end
logmsg(S.logFile, sprintf('%d subject(s) to process: %s', numel(names), strjoin(names, ' ')));
logmsg(S.logFile, sprintf(['Settings: slice timing = %d, fieldmap = %d, blip = %d, ' ...
    'readout = %.3f ms, mask brain = %d, bias correction = %s'], ...
    S.DO_SLICE_TIMING, S.USE_FIELDMAP, S.BLIP_DIR, S.TOTAL_READOUT_MS, ...
    S.MASK_BRAIN, S.BIAS_METHOD));

%% Loop over subjects
% Parallel processing is performed over subjects. N_WORKERS = 1 uses
% serial execution (parfor with 0 workers).
nSub = numel(names);
if S.N_WORKERS > 1
    gbStart = free_gb(S.WORK_ROOT);
    assert(isnan(gbStart) || gbStart >= S.N_WORKERS * S.MIN_FREE_GB, ...
        ['%.1f GB free on the internal disk; %d workers need %d GB. ' ...
         'Lower N_WORKERS or free some space.'], ...
        gbStart, S.N_WORKERS, S.N_WORKERS * S.MIN_FREE_GB);
    pool = gcp('nocreate');
    if isempty(pool) || pool.NumWorkers ~= S.N_WORKERS
        delete(pool);
        parpool(S.N_WORKERS);
    end
    maxWorkers = S.N_WORKERS;
else
    maxWorkers = 0;
end

ok = false(nSub, 1);
parfor (iS = 1:nSub, maxWorkers)
    ok(iS) = run_subject_safely(names{iS}, iS, nSub, S);
end
failed = names(~ok);

if isempty(failed)
    logmsg(S.logFile, 'All subjects finished without error.');
else
    logmsg(S.logFile, sprintf('Finished. %d subject(s) failed: %s', ...
        numel(failed), strjoin(failed, ' ')));
end
fprintf('Log file: %s\n', S.logFile);


%% ==========================================================================
%  WORKER FUNCTIONS
%  ==========================================================================

function ok = run_subject_safely(sub, iS, nSub, S)
% Process one subject and handle subject-specific failures.
    ok = true;
    doneFile = fullfile(S.OUT_ROOT, sub, 'preproc2026_STC_DONE.txt');
    if exist(doneFile, 'file')
        logmsg(S.logFile, sprintf('%s: already done, skipped.', sub));
        return;
    end
    try
        % Initialize SPM in each parallel MATLAB worker.
        spm('Defaults', 'fMRI');
        spm_jobman('initcfg');
        spm_get_defaults('cmdline', true);   % no windows on the workers
        tStart = tic;
        logmsg(S.logFile, sprintf('%s: START (%d of %d)', sub, iS, nSub));
        preprocess_one_subject(sub, S);
        logmsg(S.logFile, sprintf('%s: DONE in %.0f minutes.', sub, toc(tStart)/60));
    catch ME
        ok = false;
        logmsg(S.logFile, sprintf('%s: ERROR. %s', sub, ...
            getReport(ME, 'extended', 'hyperlinks', 'off')));
    end
end


function preprocess_one_subject(sub, S)

    rawSub = fullfile(S.RAW_ROOT, sub, [sub 'Images']);
    assert(exist(rawSub, 'dir') == 7, 'Folder not found: %s', rawSub);

    gb = free_gb(S.WORK_ROOT);
    assert(isnan(gb) || gb >= S.MIN_FREE_GB, ...
        'Only %.1f GB free on the internal disk (need %d).', gb, S.MIN_FREE_GB);

    workSub = fullfile(S.WORK_ROOT, sub);
    if exist(workSub, 'dir'), rmdir(workSub, 's'); end
    mkdir(workSub);

    % ---------------- 0. Copy the raw images to the work folder ------------
    runDirs = dir(fullfile(rawSub, 'Run*'));
    runDirs = runDirs([runDirs.isdir]);
    assert(~isempty(runDirs), 'No Run* folder in %s', rawSub);
    [~, ix] = sort({runDirs.name});
    runDirs = runDirs(ix);
    nRun    = numel(runDirs);

    runWork = cell(nRun, 1);   % work folder of each run
    func    = cell(nRun, 1);   % raw functional files of each run (cellstr)
    for r = 1:nRun
        src        = fullfile(rawSub, runDirs(r).name);
        runWork{r} = fullfile(workSub, runDirs(r).name);
        mkdir(runWork{r});
        copyfile(fullfile(src, 'f*.nii'), runWork{r});
        func{r} = select_files(runWork{r}, '^f\d.*\.nii$');
        assert(numel(func{r}) > S.VDM_REF_VOLUME, ...
            'Run %s has only %d raw volumes.', runDirs(r).name, numel(func{r}));
        logmsg(S.logFile, sprintf('%s: %s, %d volumes copied.', ...
            sub, runDirs(r).name, numel(func{r})));
    end

    t1Dirs = dir(fullfile(rawSub, 't1*'));
    t1Dirs = t1Dirs([t1Dirs.isdir]);
    assert(~isempty(t1Dirs), 'No t1* folder in %s', rawSub);
    t1Src = select_files(fullfile(rawSub, t1Dirs(1).name), '^s\d.*\.nii$');
    assert(~isempty(t1Src), 'No T1 image (s<digits>*.nii) in %s', t1Dirs(1).name);
    if numel(t1Src) > 1
        logmsg(S.logFile, sprintf('%s: WARNING, %d T1 candidates, using %s', ...
            sub, numel(t1Src), t1Src{1}));
    end
    t1Dir = fullfile(workSub, 't1');
    mkdir(t1Dir);
    copyfile(t1Src{1}, t1Dir);
    [~, t1Name, t1Ext] = fileparts(t1Src{1});
    t1 = fullfile(t1Dir, [t1Name t1Ext]);

    fmDir = fullfile(workSub, 'fmap');
    if S.USE_FIELDMAP
        mkdir(fmDir);
        [phaseSrc, magSrc] = find_fieldmap_images(rawSub, sub, S);
        phase = fullfile(fmDir, 'fm_phase.nii');
        mag   = fullfile(fmDir, 'fm_mag_short.nii');
        copyfile(phaseSrc, phase);
        copyfile(magSrc,   mag);
    end

    % ---------------- 1. Slice timing (optional) ----------------------------
    if S.DO_SLICE_TIMING
        mb = {};
        mb{1}.spm.temporal.st.scans    = func;              % one cell per run
        mb{1}.spm.temporal.st.nslices  = S.N_SLICES;
        mb{1}.spm.temporal.st.tr       = S.TR_S;
        mb{1}.spm.temporal.st.ta       = 0;                 % not used with times in ms
        mb{1}.spm.temporal.st.so       = S.SLICE_TIMES_MS;  % slice times in ms
        mb{1}.spm.temporal.st.refslice = S.REF_TIME_MS;     % reference time in ms
        mb{1}.spm.temporal.st.prefix   = 'a';
        spm_jobman('run', mb);
        funcIn = cellfun(@(c) add_prefix(c, 'a'), func, 'UniformOutput', false);
    else
        funcIn = func;
    end

    % ---------------- 2. Voxel displacement map ----------------------------
    vdm = cell(nRun, 1);
    if S.USE_FIELDMAP
        dv.et        = [S.TE_SHORT_MS S.TE_LONG_MS];
        dv.maskbrain = S.MASK_BRAIN;
        dv.blipdir   = S.BLIP_DIR;
        dv.tert      = S.TOTAL_READOUT_MS;
        dv.epifm     = 0;      % 0 = the fieldmap is not an EPI
        dv.ajm       = 0;      % no Jacobian modulation (SPM default)
        dv.uflags.method = 'Mark3D';   % phase unwrapping method (SPM default)
        dv.uflags.fwhm   = 10;         % SPM default
        dv.uflags.pad    = 0;          % SPM default
        dv.uflags.ws     = 1;          % SPM default
        dv.mflags.template = {fullfile(spm('Dir'), 'toolbox', 'FieldMap', 'T1.nii')};
        dv.mflags.fwhm     = 5;        % brain-mask settings: all SPM defaults
        dv.mflags.nerode   = 2;
        dv.mflags.ndilate  = 4;
        dv.mflags.thresh   = 0.5;
        dv.mflags.reg      = 0.02;

        vd = struct;
        vd.data.presubphasemag.phase     = {phase};
        vd.data.presubphasemag.magnitude = {mag};
        vd.defaults.defaultsval          = dv;
        for r = 1:nRun
            vd.session(r).epi = func{r}(S.VDM_REF_VOLUME);
        end
        vd.matchvdm      = 1;
        vd.sessname      = 'session';
        vd.writeunwarped = 0;
        vd.anat          = '';
        vd.matchanat     = 0;

        mb = {};
        mb{1}.spm.tools.fieldmap.calculatevdm.subj = vd;
        spm_jobman('run', mb);

        for r = 1:nRun
            v = select_files(fmDir, sprintf('^vdm5_.*session%d\\.nii$', r));
            if isempty(v) && nRun == 1
                v = select_files(fmDir, '^vdm5_.*\.nii$');
            end
            assert(numel(v) == 1, 'VDM file for run %d not found in %s', r, fmDir);
            vdm{r} = v{1};
        end
    end

    % ---------------- 3. Realign & Unwarp ------------------------------------
    ru = struct;
    for r = 1:nRun
        ru.data(r).scans = funcIn{r};
        if S.USE_FIELDMAP
            ru.data(r).pmscan = vdm(r);
        else
            ru.data(r).pmscan = '';
        end
    end
    ru.eoptions.quality = 0.9;
    ru.eoptions.sep     = 4;
    ru.eoptions.fwhm    = 5;
    ru.eoptions.rtm     = 0;
    ru.eoptions.einterp = 2;
    ru.eoptions.ewrap   = [0 0 0];
    ru.eoptions.weight  = '';
    ru.uweoptions.basfcn   = [12 12];
    ru.uweoptions.regorder = 1;
    ru.uweoptions.lambda   = 100000;
    ru.uweoptions.jm       = 0;
    ru.uweoptions.fot      = [4 5];
    ru.uweoptions.sot      = [];
    ru.uweoptions.uwfwhm   = 4;
    ru.uweoptions.rem      = 1;
    ru.uweoptions.noi      = 5;
    ru.uweoptions.expround = 'Average';
    ru.uwroptions.uwwhich  = [2 1];
    ru.uwroptions.rinterp  = 4;
    ru.uwroptions.wrap     = [0 0 0];
    ru.uwroptions.mask     = 1;
    ru.uwroptions.prefix   = 'u';

    mb = {};
    mb{1}.spm.spatial.realignunwarp = ru;
    spm_jobman('run', mb);

    uFiles = cellfun(@(c) add_prefix(c, 'u'), funcIn, 'UniformOutput', false);
    [d1, n1, e1] = fileparts(funcIn{1}{1});
    meanU = fullfile(d1, ['meanu' n1 e1]);
    assert(exist(meanU, 'file') == 2, 'Mean image not found: %s', meanU);
    assert(exist(uFiles{end}{end}, 'file') == 2, 'Unwarped images not written.');

    % ---------------- 4. Bias correction of the functional images -----------
    assert(ismember(S.BIAS_METHOD, {'toolbox', 'spm', 'none'}), ...
        'BIAS_METHOD must be ''toolbox'', ''spm'' or ''none''.');
    [dm, nm, em] = fileparts(meanU);
    if strcmp(S.BIAS_METHOD, 'toolbox')
        % One call per run, one for the mean image.
        for r = 1:nRun
            mb = {};
            mb{1}.spm.tools.biasCorrect.data = {uFiles{r}};
            spm_jobman('run', mb);
        end
        mb = {};
        mb{1}.spm.tools.biasCorrect.data = {{meanU}};
        spm_jobman('run', mb);
        funcFinal = cellfun(@(c) add_prefix(c, 'b'), uFiles, 'UniformOutput', false);
        meanFinal = fullfile(dm, ['b' nm em]);
        assert(exist(meanFinal, 'file') == 2 && exist(funcFinal{end}{end}, 'file') == 2, ...
            'Bias-corrected images (prefix b) were not written by the toolbox.');
    elseif strcmp(S.BIAS_METHOD, 'spm')
        mb = {};
        mb{1}.spm.spatial.preproc = segment_job(meanU, 'epi');
        spm_jobman('run', mb);
        bfFile = fullfile(dm, ['BiasField_' nm em]);
        assert(exist(bfFile, 'file') == 2, 'Bias field not written: %s', bfFile);
        BF = spm_read_vols(spm_vol(bfFile));

        apply_bias(meanU, BF);
        for r = 1:nRun
            for k = 1:numel(uFiles{r})
                apply_bias(uFiles{r}{k}, BF);
            end
        end
        funcFinal = cellfun(@(c) add_prefix(c, 'b'), uFiles, 'UniformOutput', false);
        meanFinal = fullfile(dm, ['b' nm em]);
    else
        funcFinal = uFiles;
        meanFinal = meanU;
    end

    % ---------------- 5. Coregister the T1 to the mean functional -----------
    mb = {};
    mb{1}.spm.spatial.coreg.estimate.ref    = {meanFinal};
    mb{1}.spm.spatial.coreg.estimate.source = {t1};
    mb{1}.spm.spatial.coreg.estimate.other  = {''};
    mb{1}.spm.spatial.coreg.estimate.eoptions.cost_fun = 'nmi';
    mb{1}.spm.spatial.coreg.estimate.eoptions.sep      = [4 2];
    mb{1}.spm.spatial.coreg.estimate.eoptions.tol      = ...
        [0.02 0.02 0.02 0.001 0.001 0.001 0.01 0.01 0.01 0.001 0.001 0.001];
    mb{1}.spm.spatial.coreg.estimate.eoptions.fwhm     = [7 7];
    spm_jobman('run', mb);

    % ---------------- 6. Segment the T1 --------------------------------------
    mb = {};
    mb{1}.spm.spatial.preproc = segment_job(t1, 't1');
    spm_jobman('run', mb);
    yDef = fullfile(t1Dir, ['y_' t1Name t1Ext]);
    assert(exist(yDef, 'file') == 2, 'Deformation field not written: %s', yDef);

    % ---------------- 7. Normalize to MNI ------------------------------------
    toNorm = [vertcat(funcFinal{:}); {meanFinal}];
    mb = {};
    mb{1}.spm.spatial.normalise.write.subj.def      = {yDef};
    mb{1}.spm.spatial.normalise.write.subj.resample = toNorm;
    mb{1}.spm.spatial.normalise.write.woptions.bb     = S.BB;
    mb{1}.spm.spatial.normalise.write.woptions.vox    = S.VOX_MM;
    mb{1}.spm.spatial.normalise.write.woptions.interp = 4;
    mb{1}.spm.spatial.normalise.write.woptions.prefix = 'w';
    spm_jobman('run', mb);
    wFiles = cellfun(@(c) add_prefix(c, 'w'), funcFinal, 'UniformOutput', false);
    wMean  = add_prefix({meanFinal}, 'w');

    % ---------------- 8. Smooth ----------------------------------------------
    mb = {};
    mb{1}.spm.spatial.smooth.data   = vertcat(wFiles{:});
    mb{1}.spm.spatial.smooth.fwhm   = S.SMOOTH_FWHM;
    mb{1}.spm.spatial.smooth.dtype  = 0;
    mb{1}.spm.spatial.smooth.im     = 0;
    mb{1}.spm.spatial.smooth.prefix = 's8';
    spm_jobman('run', mb);
    sFiles = cellfun(@(c) add_prefix(c, 's8'), wFiles, 'UniformOutput', false);

    % ---------------- 9. Copy the results, then empty the work folder -------
    % Replace existing subject results only after successful preprocessing.
    outSub = fullfile(S.OUT_ROOT, sub);
    assert(all(cellfun(@(f) exist(f, 'file') == 2, sFiles{end})), ...
        'Smoothed images missing in the work folder; old folder kept.');
    if exist(outSub, 'dir')
        rmdir(outSub, 's');
        logmsg(S.logFile, sprintf('%s: old folder deleted, writing the new results.', sub));
    end
    mkdir(outSub);
    for r = 1:nRun
        outRun = fullfile(outSub, runDirs(r).name);
        if ~exist(outRun, 'dir'), mkdir(outRun); end
        copy_list(sFiles{r}, outRun);
        if S.KEEP_UNSMOOTHED
            copy_list(wFiles{r}, outRun);
        end
        copy_list(select_files(runWork{r}, '^rp_.*\.txt$'),  outRun);
        copy_list(select_files(runWork{r}, '.*_uw\.mat$'),   outRun);
        nOut = numel(select_files(outRun, '^s8w.*\.nii$'));
        assert(nOut == numel(func{r}), ...
            '%s: %d smoothed volumes copied, %d expected.', ...
            runDirs(r).name, nOut, numel(func{r}));
    end
    % Mean images (native and normalized) go in the first run folder.
    outRun1 = fullfile(outSub, runDirs(1).name);
    copy_list(unique([{meanU}; {meanFinal}; wMean(:)]), outRun1);
    copy_list(select_files(runWork{1}, '^BiasField_.*\.nii$'), outRun1);
    % T1 folder: coregistered T1, c1-c5, y_ deformation, seg8.mat.
    copyfile(t1Dir, fullfile(outSub, 't1'));
    if S.USE_FIELDMAP
        copyfile(fmDir, fullfile(outSub, 'fmap'));
    end

    % Record of what was done for this subject.
    fid = fopen(fullfile(outSub, 'preproc2026_DONE.txt'), 'w');
    fprintf(fid, 'Subject: %s\nFinished: %s\n', sub, datestr(now));
    fprintf(fid, 'SPM: %s\n', spm('Version'));
    fprintf(fid, 'Slice timing: %d (reference time %g ms)\n', S.DO_SLICE_TIMING, S.REF_TIME_MS);
    if S.DO_SLICE_TIMING
        fprintf(fid, 'Slice times (ms): %s\n', mat2str(S.SLICE_TIMES_MS));
    end
    fprintf(fid, 'Fieldmap used: %d\n', S.USE_FIELDMAP);
    if S.USE_FIELDMAP
        fprintf(fid, 'Phase image: %s\nMagnitude image: %s\n', phaseSrc, magSrc);
        fprintf(fid, 'Echo times: %g / %g ms, blip %d, readout %g ms, mask brain %d\n', ...
            S.TE_SHORT_MS, S.TE_LONG_MS, S.BLIP_DIR, S.TOTAL_READOUT_MS, S.MASK_BRAIN);
    end
    fprintf(fid, 'Bias correction: %s\n', S.BIAS_METHOD);
    fprintf(fid, 'Voxel size: %s mm, smoothing: %s mm\n', ...
        mat2str(S.VOX_MM), mat2str(S.SMOOTH_FWHM));
    for r = 1:nRun
        fprintf(fid, '%s: %d volumes\n', runDirs(r).name, numel(func{r}));
    end
    fclose(fid);
    % Completion marker for this script and the marker required by the
    % first-level scripts.
    copyfile(fullfile(outSub, 'preproc2026_DONE.txt'), ...
             fullfile(outSub, 'preproc2026_STC_DONE.txt'));

    rmdir(workSub, 's');
end


function [phaseFile, magFile] = find_fieldmap_images(rawSub, sub, S)
% Identify the phase-difference and short-echo magnitude images among
% the original fieldmap files (names starting with s + digit) in all gre*
% folders and their subfolders.
%   Phase-difference image: Siemens stores it from -4096 to +4095, so it is
%     the only fieldmap image that contains negative numbers.
%   Magnitude images: no negative numbers. The one with the smaller echo
%     time (read from the header description) is the short-echo image.
    greDirs = dir(fullfile(rawSub, 'gre*'));
    greDirs = greDirs([greDirs.isdir]);
    assert(~isempty(greDirs), 'No gre* folder in %s', rawSub);

    files = {};
    for g = 1:numel(greDirs)
        L = dir(fullfile(rawSub, greDirs(g).name, '**', '*.nii'));
        for k = 1:numel(L)
            if ~isempty(regexp(L(k).name, '^s\d', 'once'))
                files{end+1, 1} = fullfile(L(k).folder, L(k).name); %#ok<AGROW>
            end
        end
    end
    assert(~isempty(files), 'No original fieldmap images found for %s', sub);

    n       = numel(files);
    isPhase = false(n, 1);
    te      = nan(n, 1);
    for k = 1:n
        V  = spm_vol(files{k});
        Y  = spm_read_vols(V(1));
        mn = min(Y(:));
        mx = max(Y(:));
        isPhase(k) = mn < 0;
        tok = regexp(V(1).descrip, 'TE=([\d\.]+)ms', 'tokens', 'once');
        if ~isempty(tok), te(k) = str2double(tok{1}); end
        kind = 'magnitude';
        if isPhase(k), kind = 'PHASE'; end
        logmsg(S.logFile, sprintf('%s: fieldmap file %s | TE %.2f ms | min %.0f max %.0f | %s', ...
            sub, files{k}, te(k), mn, mx, kind));
    end

    iPhase = find(isPhase);
    iMag   = find(~isPhase);
    assert(numel(iPhase) == 1, ['%s: expected exactly 1 phase-difference image ' ...
        '(an image with negative values), found %d. See the log.'], sub, numel(iPhase));
    assert(~isempty(iMag), '%s: no magnitude image found.', sub);
    assert(all(~isnan(te(iMag))), '%s: echo time missing in a magnitude header.', sub);

    [teMin, j] = min(te(iMag));
    phaseFile  = files{iPhase};
    magFile    = files{iMag(j)};

    if abs(teMin - S.TE_SHORT_MS) > 0.05
        logmsg(S.logFile, sprintf('%s: WARNING, short echo is %.2f ms, setting says %.2f.', ...
            sub, teMin, S.TE_SHORT_MS));
    end
    if ~isnan(te(iPhase)) && abs(te(iPhase) - S.TE_LONG_MS) > 0.05
        logmsg(S.logFile, sprintf('%s: WARNING, phase image TE is %.2f ms, setting says %.2f.', ...
            sub, te(iPhase), S.TE_LONG_MS));
    end
    logmsg(S.logFile, sprintf('%s: phase = %s', sub, phaseFile));
    logmsg(S.logFile, sprintf('%s: magnitude = %s', sub, magFile));
end


function job = segment_job(img, mode)
% SPM12 Segment job.
%   mode 't1'  : settings for the T1 (tissue maps c1-c5 written,
%                forward deformation y_ written).
%   mode 'epi' : used only to get the bias field of the mean functional
%                image (bias field written, nothing else).
    tpm   = fullfile(spm('Dir'), 'tpm', 'TPM.nii');
    ngaus = [1 1 2 3 4 2];          % SPM defaults
    job.channel.vols     = {img};
    job.channel.biasreg  = 0.001;   % SPM default
    job.channel.biasfwhm = 60;      % SPM default
    if strcmp(mode, 'epi')
        job.channel.write = [1 0];  % save the bias field
    else
        job.channel.write = [0 0];
    end
    for t = 1:6
        job.tissue(t).tpm   = {sprintf('%s,%d', tpm, t)};
        job.tissue(t).ngaus = ngaus(t);
        if strcmp(mode, 't1') && t <= 5
            job.tissue(t).native = [1 0];
        else
            job.tissue(t).native = [0 0];
        end
        job.tissue(t).warped = [0 0];
    end
    job.warp.mrf     = 1;
    job.warp.cleanup = 1;
    job.warp.reg     = [0 0.001 0.5 0.05 0.2];
    job.warp.affreg  = 'mni';
    job.warp.fwhm    = 0;
    job.warp.samp    = 3;
    if strcmp(mode, 't1')
        job.warp.write = [0 1];     % forward deformation y_
    else
        job.warp.write = [0 0];
    end
end


function apply_bias(file, BF)
% Multiplies one image by the bias field and writes it with prefix 'b'.
    V = spm_vol(file);
    Y = spm_read_vols(V);
    assert(isequal(size(Y), size(BF)), 'Bias field and image differ in size: %s', file);
    [d, n, e] = fileparts(file);
    Vo = struct('fname', fullfile(d, ['b' n e]), ...
                'dim',   V.dim, ...
                'dt',    V.dt, ...
                'mat',   V.mat, ...
                'descrip', 'bias corrected');
    % Omit pinfo to allow SPM to determine volume scaling.
    spm_write_vol(Vo, Y .* BF);
end


function files = select_files(folder, pattern)
% Full paths of the files in a folder whose names match a regular
% expression, as a column cell array. Empty cell if there are none.
    p = spm_select('FPList', folder, pattern);
    if isempty(p)
        files = {};
    else
        files = cellstr(p);
    end
end


function out = add_prefix(files, prefix)
% Adds a prefix to the file name of every path in a cell array.
    out = cell(size(files));
    for i = 1:numel(files)
        [d, n, e] = fileparts(files{i});
        out{i} = fullfile(d, [prefix n e]);
    end
end


function copy_list(files, destFolder)
    for i = 1:numel(files)
        copyfile(files{i}, destFolder);
    end
end


function gb = free_gb(folder)
% Free space on the disk that holds 'folder', in GB. NaN if it cannot be read.
    try
        gb = double(java.io.File(folder).getUsableSpace) / 1e9;
    catch
        gb = NaN;
    end
end


function logmsg(logFile, msg)
% Prints a message with the time, and appends it to the log file.
    line = sprintf('[%s] %s', datestr(now, 'yyyy-mm-dd HH:MM:SS'), msg);
    fprintf('%s\n', line);
    fid = fopen(logFile, 'a');
    if fid > 0
        fprintf(fid, '%s\n', line);
        fclose(fid);
    end
end
