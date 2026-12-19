%% OPP_WholeBrain_LocalMaxima_20261216.m
% Whole-brain table for every second-level folder of the four models: each
% cluster with its peak and up to two further local maxima, in both
% directions of the contrast (the contrast as named, e.g. other > self, and
% its reverse).
%
% Inputs: SPM.mat and spmT_0001.nii (read only). The reverse direction is obtained
% by taking minus the T map (for a one-sample t test, T of the reversed
% contrast = -T).
%
% OUTPUT (one CSV per model)
%   WholeBrain_ClustersAndLocalMaxima_<model>_Dec2026.csv
%
% SETTINGS
%   P_UNC    = 0.001  cluster-forming threshold.
%   K_MIN    = 20     smallest cluster written. It does not affect the
%                     cluster p values.
%   N_MAXIMA = 3      peak + two further local maxima.
%   DIST_MM  = 8      local maxima must be more than 8 mm apart (the SPM
%                     default for its results table).
%   Cluster p(FWE) and peak p(FWE) are computed with spm_P, with the cluster
%   size in resels.
%
% Requires SPM12.

clear; clc;
assert(~isempty(which('spm')), 'SPM12 is not on the MATLAB path.');
spm('defaults', 'fmri');

basePath = '/path/to/ImagingData';
savePath = fullfile(getenv('HOME'), 'Documents', 'OPP', 'iScienceRevision', 'SecondLevel_Dec2026');
if ~exist(savePath, 'dir'), mkdir(savePath); end
DATE_TAG = 'Dec2026';

models = {'GLM2026_Orth_Physio', 'GLM2026_NoOrth_Physio', 'GLM2026_Orth_NoPhysio', 'GLM2026_Subjective_Orth_Physio'};

P_UNC    = 0.001;
K_MIN    = 20;
N_MAXIMA = 3;
DIST_MM  = 8;

for mi = 1:numel(models)
    modelName = models{mi};
    secondLvlDir = fullfile(basePath, 'SecondLevel_Analyses', modelName);
    if ~exist(secondLvlDir, 'dir')
        fprintf('%s: second-level folder not found, skipped\n', modelName); continue
    end
    d = dir(secondLvlDir); d = d([d.isdir] & ~startsWith({d.name}, '.'));
    rows = {};
    fprintf('\n===== %s (%d folders) =====\n', modelName, numel(d));
    for fi = 1:numel(d)
        spm_dir = fullfile(secondLvlDir, d(fi).name);
        if ~exist(fullfile(spm_dir, 'SPM.mat'), 'file') || ~exist(fullfile(spm_dir, 'spmT_0001.nii'), 'file')
            fprintf('  %-40s no SPM.mat / spmT_0001.nii, skipped\n', d(fi).name); continue
        end
        L = load(fullfile(spm_dir, 'SPM.mat')); SPM = L.SPM;
        df   = [1 SPM.xX.erdf];
        XYZ  = SPM.xVol.XYZ;                 % voxel coordinates inside the analysis mask
        M    = SPM.xVol.M;                   % voxel -> mm
        R    = SPM.xVol.R;                   % resel counts of the whole-brain search volume
        Svol = SPM.xVol.S;                   % number of voxels in the search volume
        fw   = SPM.xVol.FWHM; fw = fw(fw > 0);
        v2r  = 1 / prod(fw);                 % voxels -> resels
        Tall = spm_get_data(spm_vol(fullfile(spm_dir, 'spmT_0001.nii')), XYZ);
        u    = spm_u(P_UNC, df, 'T');        % T value that corresponds to p < 0.001 uncorrected

        dirNames = {'as named', 'reversed'};
        for di = 1:2
            if di == 1, T = Tall; else, T = -Tall; end
            keep = find(T > u);
            nSig = 0;
            if ~isempty(keep)
                % local maxima of the thresholded map; A = cluster number of each maximum
                [N, Z, Mx, A] = spm_max(T(keep), XYZ(:, keep));
                clus = unique(A(:))';
                % order clusters by peak T, highest first
                pk = arrayfun(@(c) max(Z(A == c)), clus); [~, o] = sort(pk, 'descend'); clus = clus(o);
                cn = 0;
                for c = clus
                    idx = find(A == c); k = N(idx(1));
                    if k < K_MIN, continue; end
                    [zs, zo] = sort(Z(idx), 'descend'); idx = idx(zo);
                    mm = M(1:3, :) * [Mx(:, idx); ones(1, numel(idx))];
                    % Retain the peak and additional maxima separated by > DIST_MM
                    sel = 1;
                    for j = 2:numel(idx)
                        if numel(sel) >= N_MAXIMA, break; end
                        dd = sqrt(sum((mm(:, sel) - mm(:, j)).^2, 1));
                        if all(dd > DIST_MM), sel(end+1) = j; end %#ok
                    end
                    p_clust = spm_P(1, k * v2r, u, df, 'T', R, 1, Svol);
                    cn = cn + 1; if p_clust < 0.05, nSig = nSig + 1; end
                    for s = 1:numel(sel)
                        j = sel(s); tval = zs(j); xyz = mm(:, j)';
                        zval = -spm_invNcdf(spm_Tcdf(-tval, df(2)));
                        p_peak = spm_P(1, 0, tval, df, 'T', R, 1, Svol);
                        if s == 1, rowType = 'cluster peak'; kOut = k; pcOut = p_clust;
                        else,      rowType = 'local maximum'; kOut = NaN; pcOut = NaN; end
                        rows(end+1, :) = {modelName, d(fi).name, dirNames{di}, cn, rowType, get_region(xyz), ...
                            kOut, pcOut, p_clust < 0.05, tval, zval, p_peak, xyz(1), xyz(2), xyz(3), df(2)}; %#ok
                    end
                end
            end
            fprintf('  %-40s %-9s clusters with cluster p(FWE) < .05: %d\n', d(fi).name, dirNames{di}, nSig);
        end
    end
    if isempty(rows), fprintf('  nothing to write\n'); continue; end
    Tab = cell2table(rows, 'VariableNames', {'Model', 'Folder', 'Direction', 'Cluster', 'RowType', 'Region', ...
        'k_voxels', 'cluster_pFWE', 'cluster_sig', 'T', 'Z', 'peak_pFWE', 'x', 'y', 'z', 'df'});
    outFile = fullfile(savePath, sprintf('WholeBrain_ClustersAndLocalMaxima_%s_%s.csv', modelName, DATE_TAG));
    writetable(Tab, outFile);
    fprintf('  -> %s (%d rows)\n', outFile, height(Tab));
end
fprintf('\nDone.\n');

%% ------------------------------------------------------------------------
function region = get_region(xyz)
% Same labelling as in OPP_SVC_Betas_WholeBrain_CV (atlas order unchanged).
region = '';
for atlas = {'AAL3', 'AAL', 'Neuromorphometrics'}
    try
        label = spm_atlas('query', atlas{1}, xyz(:));
        if ~isempty(label) && ~strcmp(label, 'null'), region = label; return; end
    catch
    end
end
x = xyz(1); y = xyz(2); z = xyz(3); side = 'L'; if x > 0, side = 'R'; end
region = sprintf('%s [%d %d %d]', side, round(x), round(y), round(z));
end
