% OPP_MotionCheck_FirstLevel_20261218.m
%
% Head-motion diagnostics and edge-related signal in first-level maps.
% Preprocessed data and first-level results are read-only inputs.
%
%   A. Head motion per run, from the realignment files (rp*.txt):
%      framewise displacement (FD), the displacement of the head between
%      consecutive volumes, in mm.
%
%   B. First-level T maps of every participant, for every T contrast of the
%      model: concentration of the signal at the edge of the brain.
%      Motion artifacts can produce elevated |T| at the brain edge. For each map the
%      script compares the outer shell of the brain mask (the "rim") with
%      the inside, in gray matter (SPM's tpm/TPM.nii, probability >
%      S.GM_THRESH):
%        ratio_rim_inner_GM = mean |T| in the rim / mean |T| inside
%        frac_supra_rim_GM  = share of the voxels with |T| > threshold that
%                             lie in the rim
%        rim_share_GM       = share of the gray matter that is rim
%      The same three values over the whole mask are saved without the _GM
%      suffix.
%
%   C. Across participants: Spearman correlation between mean FD and the
%      ratio.
%
%   D. (optional, S.MAKE_PNG) one PNG per contrast with one panel per
%      participant (the largest |T| along the vertical axis).
%
% SETTINGS
%   S.FD_RADIUS_MM = 50   Rotations are converted to mm on a sphere of
%                         radius 50 mm (Power et al. 2012, NeuroImage
%                         59:2142).
%   S.FD_THRESH_MM = 0.5  A volume counts as "high motion" above 0.5 mm
%                         (Power et al. 2012).
%   S.RIM_VOXELS   = 2    Thickness of the rim: 2 voxels = 4 mm.
%   S.T_THRESH     = 3.1  |T| > 3.1 is p < .001 uncorrected at these degrees
%                         of freedom.
%   S.FLAG_Z       = 3    A participant is flagged when the ratio is more
%                         than 3 robust standard deviations above the group
%                         median.
%   S.GM_THRESH    = 0.5  Gray matter probability threshold.
%
% OUTPUT (S.OUT)
%   MotionCheck_FD_perRun.csv
%   MotionCheck_Maps_perSubjectContrast.csv
%   MotionCheck_Maps_perContrast.csv
%   MotionCheck_summary.txt
%
% Requires SPM12.

clear; clc;

S.PREPROC      = '/path/to/ImagingData/Preproc2026';
S.MODEL        = 'GLM2026_Orth_Physio';
S.OUT          = fullfile(getenv('HOME'), 'Documents', 'OPP', 'iScienceRevision', 'MotionCheck_Dec2026');
S.SUBJECTS     = {};        % {} = all participants, or a list, e.g. {'OPP107','OPP126'}
S.FD_RADIUS_MM = 50;
S.FD_THRESH_MM = 0.5;
S.RIM_VOXELS   = 2;
S.T_THRESH     = 3.1;
S.FLAG_Z       = 3;
S.MAKE_PNG     = false;     % true: also write the pictures (part D)
S.PNG_CLIM     = [0 8];     % color range of the pictures, in |T|
S.GM_THRESH    = 0.5;
if ~exist(S.PREPROC, 'dir'), error('Folder not found: %s', S.PREPROC); end
if isempty(which('spm_vol')), error('SPM12 is not on the MATLAB path.'); end
if ~exist(S.OUT, 'dir'), mkdir(S.OUT); end
Vtpm = spm_vol([fullfile(spm('Dir'), 'tpm', 'TPM.nii') ',1']);   % SPM gray matter probability map

% ---------------------------------------------------------------- subjects
if isempty(S.SUBJECTS)
    dd = dir(fullfile(S.PREPROC, 'OPP*'));
    dd = dd([dd.isdir]);
    subs = {dd.name};
else
    subs = S.SUBJECTS;
end
keep = false(size(subs));
for i = 1:numel(subs)
    keep(i) = exist(fullfile(S.PREPROC, subs{i}, S.MODEL, 'SPM.mat'), 'file') == 2;
end
subs = subs(keep);
nS = numel(subs);
fprintf('%d subjects with %s\n', nS, S.MODEL);
if nS == 0, error('No subject has %s/SPM.mat', S.MODEL); end

% ------------------------------------------------------- A. head motion
fdRows = {};                         % subject, run, n_vol, mean, median, max, pct
meanFD = nan(nS, 1);
for i = 1:nS
    rr = dir(fullfile(S.PREPROC, subs{i}, 'Run*', 'rp*.txt'));
    allfd = [];
    for r = 1:numel(rr)
        rp = load(fullfile(rr(r).folder, rr(r).name));
        d  = diff(rp(:, 1:6));
        d(:, 4:6) = d(:, 4:6) * S.FD_RADIUS_MM;      % radians -> mm
        fd = sum(abs(d), 2);
        [~, runName] = fileparts(rr(r).folder);
        fdRows(end+1, :) = {subs{i}, runName, size(rp, 1), mean(fd), median(fd), max(fd), ...
                            100 * mean(fd > S.FD_THRESH_MM)}; %#ok<SAGROW>
        allfd = [allfd; fd]; %#ok<AGROW>
    end
    if ~isempty(allfd), meanFD(i) = mean(allfd); end
end
Tfd = cell2table(fdRows, 'VariableNames', ...
    {'subject', 'run', 'n_volumes', 'mean_FD_mm', 'median_FD_mm', 'max_FD_mm', 'pct_volumes_over_threshold'});
writetable(Tfd, fullfile(S.OUT, 'MotionCheck_FD_perRun.csv'));

% ------------------------------------------- B. first-level T maps
K = zeros(3, 3, 3);                  % a voxel and its 6 face neighbors
K(2, 2, 2) = 1; K(1, 2, 2) = 1; K(3, 2, 2) = 1; K(2, 1, 2) = 1; K(2, 3, 2) = 1; K(2, 2, 1) = 1; K(2, 2, 3) = 1;

conNames = {};
mapRows  = {};                       % subject, contrast_no, contrast, ratio, fracRim, rimShare, nSupra
MIP      = {};                       % MIP{contrast}{subject}
for i = 1:nS
    d1 = fullfile(S.PREPROC, subs{i}, S.MODEL);
    L  = load(fullfile(d1, 'SPM.mat'), 'SPM');
    xCon = L.SPM.xCon;
    Vm   = spm_vol(fullfile(d1, 'mask.nii'));
    mask = spm_read_vols(Vm) > 0;
    % gray matter map brought onto the grid of this participant's maps
    [gx, gy, gz] = ndgrid(1:Vm.dim(1), 1:Vm.dim(2), 1:Vm.dim(3));
    mmc  = Vm.mat * [gx(:)'; gy(:)'; gz(:)'; ones(1, numel(gx))];
    vxt  = Vtpm.mat \ mmc;
    gray = reshape(spm_sample_vol(Vtpm, vxt(1, :), vxt(2, :), vxt(3, :), 1), Vm.dim) > S.GM_THRESH;
    inner = mask;
    for k = 1:S.RIM_VOXELS
        inner = convn(double(inner), K, 'same') == 7;   % keep a voxel only if all 6 neighbors are in
    end
    rim = mask & ~inner;
    rimShare = nnz(rim) / nnz(mask);
    rimG = rim & gray; innerG = inner & gray;
    rimShareG = nnz(rimG) / nnz(mask & gray);
    for c = 1:numel(xCon)
        if ~strcmp(xCon(c).STAT, 'T'), continue; end
        f = fullfile(d1, sprintf('spmT_%04d.nii', c));
        if ~exist(f, 'file'), continue; end
        A = abs(spm_read_vols(spm_vol(f)));
        A(~isfinite(A)) = 0;
        supra = (A > S.T_THRESH) & mask;
        nSup  = nnz(supra);
        if nSup > 0, fracRim = nnz(supra & rim) / nSup; else, fracRim = NaN; end
        ratio = mean(A(rim)) / mean(A(inner));
        ratioG = mean(A(rimG)) / mean(A(innerG));
        nSupG  = nnz(supra & gray);
        if nSupG > 0, fracRimG = nnz(supra & rimG) / nSupG; else, fracRimG = NaN; end
        mapRows(end+1, :) = {subs{i}, c, xCon(c).name, ratio, fracRim, rimShare, nSup, ratioG, fracRimG, rimShareG}; %#ok<SAGROW>
        if numel(conNames) < c || isempty(conNames{c}), conNames{c} = xCon(c).name; end
        if S.MAKE_PNG
            if numel(MIP) < c, MIP{c} = cell(1, nS); end
            if isempty(MIP{c}), MIP{c} = cell(1, nS); end
            MIP{c}{i} = max(A .* mask, [], 3);
        end
    end
    fprintf('%s: maps read\n', subs{i});
end
Tm = cell2table(mapRows, 'VariableNames', ...
    {'subject', 'contrast_no', 'contrast', 'ratio_rim_inner', 'frac_supra_rim', 'rim_share', 'n_supra_voxels', ...
     'ratio_rim_inner_GM', 'frac_supra_rim_GM', 'rim_share_GM'});
writetable(Tm, fullfile(S.OUT, 'MotionCheck_Maps_perSubjectContrast.csv'));

% ------------------------------------------------ per-contrast summary
cons = unique(Tm.contrast_no)';
sumRows = {};
flagLines = {};
for c = cons
    if ~isempty(regexp(conNames{c}, 'Negative$', 'once')), continue; end   % same numbers as the positive contrast
    sel = Tm.contrast_no == c;
    x   = Tm.ratio_rim_inner_GM(sel);
    fr  = Tm.frac_supra_rim_GM(sel);
    sb  = Tm.subject(sel);
    med = median(x, 'omitnan');
    rsd = 1.4826 * median(abs(x - med), 'omitnan');
    z   = (x - med) / rsd;
    fl  = sb(z > S.FLAG_Z);
    % motion against edge signal, across participants
    [~, loc] = ismember(sb, subs);
    rho = localSpearman(meanFD(loc), x);
    if isempty(fl), flTxt = ''; else, flTxt = strjoin(fl', ' '); end
    sumRows(end+1, :) = {c, conNames{c}, numel(x), med, min(x), max(x), ...
                         median(fr, 'omitnan'), median(Tm.rim_share_GM(sel)), rho, flTxt}; %#ok<SAGROW>
    if ~isempty(fl), flagLines{end+1} = sprintf('  %-40s %s', conNames{c}, flTxt); end %#ok<SAGROW>
end
Ts = cell2table(sumRows, 'VariableNames', ...
    {'contrast_no', 'contrast', 'n_subjects', 'median_ratio_rim_inner', 'min_ratio', 'max_ratio', ...
     'median_frac_supra_rim', 'rim_share', 'spearman_meanFD_vs_ratio', 'flagged_subjects'});
writetable(Ts, fullfile(S.OUT, 'MotionCheck_Maps_perContrast.csv'));

% ------------------------------------------------------------ D. map montages
if S.MAKE_PNG
    nCol = ceil(sqrt(nS)); nRow = ceil(nS / nCol);
    for c = cons
        if numel(MIP) < c || isempty(MIP{c}), continue; end
        fig = figure('Visible', 'off', 'Color', 'w', 'Position', [50 50 1400 1400]);
        for i = 1:nS
            if isempty(MIP{c}{i}), continue; end
            subplot(nRow, nCol, i);
            imagesc(rot90(MIP{c}{i}), S.PNG_CLIM); axis image off;
            title(subs{i}, 'FontSize', 8, 'Interpreter', 'none');
        end
        colormap(hot);
        nm = regexprep(conNames{c}, '[^A-Za-z0-9]+', '_');
        annotation(fig, 'textbox', [0 0.96 1 0.04], 'String', ...
            sprintf('%s: largest |T| along z, per participant (color range %g to %g)', conNames{c}, S.PNG_CLIM(1), S.PNG_CLIM(2)), ...
            'EdgeColor', 'none', 'HorizontalAlignment', 'center', 'Interpreter', 'none', 'FontSize', 12);
        exportgraphics(fig, fullfile(S.OUT, sprintf('MIP_%02d_%s.png', c, nm)), 'Resolution', 150);
        close(fig);
    end
end

% ------------------------------------------------------------- summary
subjMeanFD = meanFD;
pctOver = nan(nS, 1); maxFD = nan(nS, 1);
for i = 1:nS
    s = strcmp(Tfd.subject, subs{i});
    if any(s)
        pctOver(i) = sum(Tfd.pct_volumes_over_threshold(s) .* Tfd.n_volumes(s)) / sum(Tfd.n_volumes(s));
        maxFD(i)   = max(Tfd.max_FD_mm(s));
    end
end
fid = fopen(fullfile(S.OUT, 'MotionCheck_summary.txt'), 'w');
out = @(varargin) localPrintBoth(fid, varargin{:});
out('OPP first-level motion check, %s\nModel: %s, %d subjects\n\n', datestr(now), S.MODEL, nS);
out('A. HEAD MOTION (framewise displacement, mm; radius %g mm)\n', S.FD_RADIUS_MM);
out('   mean FD per subject:   median %.3f, range %.3f to %.3f\n', median(subjMeanFD, 'omitnan'), min(subjMeanFD), max(subjMeanFD));
out('   largest FD per subject: median %.2f, range %.2f to %.2f\n', median(maxFD, 'omitnan'), min(maxFD), max(maxFD));
out('   %% volumes with FD > %.1f mm: median %.2f, range %.2f to %.2f\n', S.FD_THRESH_MM, median(pctOver, 'omitnan'), min(pctOver), max(pctOver));
out('   subjects with mean FD > 0.2 mm: %d;  with > 5%% of volumes over %.1f mm: %d\n\n', nnz(subjMeanFD > 0.2), S.FD_THRESH_MM, nnz(pctOver > 5));
out('B. FIRST-LEVEL T MAPS, GRAY MATTER ONLY (rim = outer %d voxels of the mask; |T| > %.1f; gray matter > %.1f)\n', S.RIM_VOXELS, S.T_THRESH, S.GM_THRESH);
out('%-4s %-40s %8s %8s %8s %10s %9s %8s\n', 'no', 'contrast', 'medRatio', 'min', 'max', 'fracSupRim', 'rimShare', 'rhoFD');
for r = 1:size(sumRows, 1)
    out('%-4d %-40s %8.3f %8.3f %8.3f %10.3f %9.3f %8.3f\n', sumRows{r, 1}, sumRows{r, 2}, sumRows{r, 4}, ...
        sumRows{r, 5}, sumRows{r, 6}, sumRows{r, 7}, sumRows{r, 8}, sumRows{r, 9});
end
out('\n   medRatio   : median over subjects of (mean |T| in gray matter of the rim) / (mean |T| in gray matter inside).\n');
out('   fracSupRim : median share of the supra-threshold voxels that lie in the rim. Compare with rimShare.\n');
out('   rhoFD      : Spearman correlation across subjects between mean FD and the ratio.\n\n');
if isempty(flagLines)
    out('No subject flagged (ratio more than %g robust SD above the group median) in any contrast.\n', S.FLAG_Z);
else
    out('Subjects flagged (ratio more than %g robust SD above the group median):\n', S.FLAG_Z);
    for k = 1:numel(flagLines), out('%s\n', flagLines{k}); end
end
out('\nSaved in %s\n', S.OUT);
fclose(fid);

% ======================================================= local functions
function localPrintBoth(fid, varargin)
    fprintf(varargin{:});            % to the Command Window
    fprintf(fid, varargin{:});       % to the summary file
end

function rho = localSpearman(a, b)
    ok = isfinite(a) & isfinite(b);
    a = a(ok); b = b(ok);
    if numel(a) < 4, rho = NaN; return; end
    ra = localRank(a); rb = localRank(b);
    C = corrcoef(ra, rb);
    rho = C(1, 2);
end

function r = localRank(x)
    [xs, idx] = sort(x(:));
    r = zeros(size(xs));
    i = 1; n = numel(xs);
    while i <= n
        j = i;
        while j < n && xs(j + 1) == xs(i), j = j + 1; end
        r(idx(i:j)) = (i + j) / 2;      % ties share the average rank
        i = j + 1;
    end
end
