%OPP project model recovery: In this model, we test for BOLD response at cue onset, choice
%onset, bid onset, bid outcome onset, pain onset and rating onset. These
%onsets are modulated by: EP1 and Risk1; EP2, Risk; (Concatenated here for
%both timepoints, bid outcome onset and cue onset)
%Pain, PainPE, Surp as Surp; Rating, using 6s duration for cue and bid outcome onsets and 
%a delta function (0 duration) for pain outcome for SELF and 6s duration for cue and bid outcome onsets and 
%(6s duration) for pain outcome for OTHER. Added phys regressors

clear; 
clc;
dataPath = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData/';
dataPathAnalysis = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData/Imaging_Analysis';
cd(dataPathAnalysis)
conmat = readtable('ModelEPRiskCAT_ConMatrix.csv');
conmatARR = table2array(conmat(:,2:end));
dataPathB ='/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData/Behavioral';
cd(dataPathB)
load MasterOrder.mat
subjFoldersB = dir('OPP*');
subjPathsB = [];

for i = 1:length(subjFoldersB)
    subjPathsB{i} = fullfile(dataPathB,subjFoldersB(i).name);
end

subjPathsB = subjPathsB';

dataPathI = '/Volumes/ISEEOPP/UniGe_ToPLaB/Recovered/ImagingData/Dicom';
cd(dataPathI)

subjFoldersI = dir('OPP*');
subjPathsI = [];

for i = 1:length(subjFoldersI)
    subjPathsI{i} = fullfile(dataPathI,subjFoldersI(i).name);
end

subjPathsI = subjPathsI';

% skip = {'OPPM114', 'OPPM125'};
% NotThese = find(contains(order.Subject,skip));
% order(NotThese,:) = [];
% skip = {'OPP114', 'OPP125'};
% subjPathsI(NotThese,:) = [];
% subjPathsB(NotThese,:) = [];
% subjFoldersI(NotThese,:) = [];
% subjFoldersB(NotThese,:) = [];

for i = 1:length(subjPathsI)
%for i = 23:23
if order.FullData{i} == 1
    
    cd(subjPathsB{i})
    thisPathB = subjPathsB{i};
    regs1 = dir('*selfRegressors2024*');
    regs1n = fullfile(thisPathB,regs1.name);
    load (regs1n)
    Regs1n = allRegs;
    clear allRegs
    regs2 = dir('*otherRegressors2024*');
    regs2n = fullfile(thisPathB,regs2.name);
    load (regs2n)
    Regs2n = allRegs;
    clear allRegs
     
    thisPathI = subjPathsI{i};
    subID = thisPathI(end -6:end);
    thisPathI = fullfile(thisPathI, [char(subID),'Images']);
    cd(thisPathI)
    
    subjectDataFolder = thisPathI;
    if ~exist('resDoneModelEPRiskRipe0sAllCAT.txt', 'file')
    mkdir('ResultsModelEPRiskRipe0sAllCAT')
    resDir =fullfile(thisPathI,'/', 'ResultsModelEPRiskRipe0sAllCAT');
    
    if order.FirstRun{i} == 1
    
        EPI1 = dir('Run1*');
        EPI1Full = fullfile(thisPathI, EPI1.name);
        cd(EPI1Full)
        EP1Files = dir('s8*.nii');
        rpFile1 = dir('rp*.txt');
        rpFile1n = fullfile(EPI1Full,rpFile1.name);
        for j = 1:length(EP1Files)
            EP1FilesF{j} = fullfile(EPI1Full, EP1Files(j).name);
        end
        cd ..
        EPI2 = dir('Run2*');
        EPI2Full = fullfile(thisPathI, EPI2.name);
        cd(EPI2Full)
        EP2Files = dir('s8*.nii');
        rpFile2 = dir('rp*.txt');
        rpFile2n = fullfile(EPI2Full,rpFile2.name);
        for j = 1:length(EP2Files)
            EP2FilesF{j}  = fullfile(EPI2Full, EP2Files(j).name);
        end
        
    elseif order.FirstRun{i} == 2
        EPI1 = dir('Run2*');
        EPI1Full = fullfile(thisPathI, EPI1.name);
        cd(EPI1Full)
        EP1Files = dir('s8*.nii');
        rpFile1 = dir('rp*.txt');
        rpFile1n = fullfile(EPI1Full,rpFile1.name);
        for j = 1:length(EP1Files)
            EP1FilesF{j} = fullfile(EPI1Full, EP1Files(j).name);
        end   
        cd ..
        EPI2 = dir('Run1*');
        EPI2Full = fullfile(thisPathI, EPI2.name);
        cd(EPI2Full)
        EP2Files = dir('s8*.nii');
        rpFile2 = dir('rp*.txt');
        rpFile2n = fullfile(EPI2Full,rpFile2.name);
        for j = 1:length(EP2Files)
            EP2FilesF{j}  = fullfile(EPI2Full, EP2Files(j).name);
        end
    end
    cd (resDir)
%% Subject-specific
fprintf('First-Level analysis of subject %s\n', subID);

%% Start SPM analysis
spm('Defaults','fMRI');
spm_jobman('initcfg');

EP1FilesF = cellstr(spm_select('FPList', fullfile(EPI1Full), '^s8.*\.nii$'));
EP2FilesF = cellstr(spm_select('FPList', fullfile(EPI2Full), '^s8.*\.nii$'));

matlabbatch{1}.spm.stats.fmri_spec.dir = cellstr(resDir);
matlabbatch{1}.spm.stats.fmri_spec.timing.units = 'secs';
matlabbatch{1}.spm.stats.fmri_spec.timing.RT = 1.1;
matlabbatch{1}.spm.stats.fmri_spec.timing.fmri_t = 72;
matlabbatch{1}.spm.stats.fmri_spec.timing.fmri_t0 = 36;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).scans = EP1FilesF;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).name = 'cueOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).onset = [Regs1n.cueOnsets; Regs1n.bidOOnsets];
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).tmod = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).pmod(1).name = 'EP ';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).pmod(1).param = [Regs1n.EP1;Regs1n.EP2];
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).pmod(2).name = 'Risk1';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).pmod(2).param = [Regs1n.Risk1;Regs1n.Risk2];
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).pmod(2).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(1).orth = 1;

matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(2).name = 'gambleOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(2).onset = Regs1n.gambleOnsets;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(2).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(2).tmod = 0;

matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(2).pmod(1).name = 'GambleRT';
%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(2).pmod(1).param = Regs1n.gambleRT;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(2).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(2).orth = 1;

matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(3).name = 'bidOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(3).onset = Regs1n.bidOnsets;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(3).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(3).tmod = 0;

matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(3).pmod(1).name = 'bidRT';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(3).pmod(1).param =Regs1n.bidRT;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(3).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(3).orth = 1;


matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).name = 'trialOOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).onset = Regs1n.trialOOnsets;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).tmod = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(1).name = 'PainOutcome';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(1).param = Regs1n.PainOutcome;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(2).name = 'PainPE';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(2).param = Regs1n.PainPE;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(2).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(3).name = 'Surp';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(3).param = Regs1n.PainRiPE;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).pmod(3).poly = 1;

matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(4).orth = 1;

matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).name = 'rateOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).onset = Regs1n.rateOnsets;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).tmod = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).pmod(1).name = 'rateRT';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).pmod(1).param = Regs1n.rateRT;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).pmod(2).name = 'Rate';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).pmod(2).param =Regs1n.Rate;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).pmod(2).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(1).cond(5).orth = 1;

matlabbatch{1}.spm.stats.fmri_spec.sess(1).multi = {''};
matlabbatch{1}.spm.stats.fmri_spec.sess(1).regress = struct('name', {}, 'val', {});
matlabbatch{1}.spm.stats.fmri_spec.sess(1).multi_reg = {rpFile1n};
matlabbatch{1}.spm.stats.fmri_spec.sess(1).hpf = 128;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).scans = EP2FilesF;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).name = 'cueOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).onset = [Regs2n.cueOnsets;Regs2n.bidOOnsets];
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).tmod = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).pmod(1).name = 'EP1 ';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).pmod(1).param = [Regs2n.EP1;Regs2n.EP2];
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).pmod(2).name = 'Risk1';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).pmod(2).param = [Regs2n.Risk1;Regs2n.Risk2];
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).pmod(2).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(1).orth = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(2).name = 'gambleOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(2).onset = Regs2n.gambleOnsets;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(2).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(2).tmod = 0;

matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(2).pmod(1).name = 'GambleRT';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(2).pmod(1).param = Regs2n.gambleRT;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(2).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(2).orth = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(3).name = 'bidOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(3).onset = Regs2n.bidOnsets;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(3).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(3).tmod = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(3).pmod(1).name = 'bidRT';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(3).pmod(1).param = Regs2n.bidRT;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(3).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(3).orth = 1;

matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).name = 'trialOOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).onset = Regs2n.trialOOnsets;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).tmod = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(1).name = 'PainOutcome';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(1).param = Regs2n.PainOutcome;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(2).name = 'PainPE';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(2).param = Regs2n.PainPE;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(2).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(3).name = 'Surp';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(3).param = Regs2n.PainRiPE;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).pmod(3).poly = 1;

matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(4).orth = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).name = 'rateOnsets';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).onset = Regs2n.rateOnsets;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).duration = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).tmod = 0;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).pmod(1).name = 'rateRT';
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).pmod(1).param = Regs2n.rateRT;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).pmod(1).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).pmod(2).name = 'Rate';
%%
if sum(Regs2n.Rate) == 0
    Regs2n.Rate = rand(1,height(Regs2n))';
end
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).pmod(2).param = Regs2n.Rate;
%%
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).pmod(2).poly = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).cond(5).orth = 1;
matlabbatch{1}.spm.stats.fmri_spec.sess(2).multi = {''};
matlabbatch{1}.spm.stats.fmri_spec.sess(2).regress = struct('name', {}, 'val', {});
matlabbatch{1}.spm.stats.fmri_spec.sess(2).multi_reg = {rpFile2n};
matlabbatch{1}.spm.stats.fmri_spec.sess(2).hpf = 128;
matlabbatch{1}.spm.stats.fmri_spec.fact = struct('name', {}, 'levels', {});
matlabbatch{1}.spm.stats.fmri_spec.bases.hrf.derivs = [0 0];
matlabbatch{1}.spm.stats.fmri_spec.volt = 1;
matlabbatch{1}.spm.stats.fmri_spec.global = 'None';
matlabbatch{1}.spm.stats.fmri_spec.mthresh = 0.3;
matlabbatch{1}.spm.stats.fmri_spec.mask = {'/Users/sysadmin/Documents/MATLAB/spm12/tpm/mask_ICV.nii'};
matlabbatch{1}.spm.stats.fmri_spec.cvi = 'FAST';

matlabbatch{2}.spm.stats.fmri_est.spmmat(1) = cfg_dep('fMRI model specification: SPM.mat File', substruct('.','val', '{}',{1}, '.','val', '{}',{1}, '.','val', '{}',{1}), substruct('.','spmmat'));
matlabbatch{2}.spm.stats.fmri_est.write_residuals = 0;
matlabbatch{2}.spm.stats.fmri_est.method.Classical = 1;

matlabbatch{3}.spm.stats.con.spmmat(1) = cfg_dep('Model estimation: SPM.mat File', substruct('.','val', '{}',{2}, '.','val', '{}',{1}, '.','val', '{}',{1}), substruct('.','spmmat'));
matlabbatch{3}.spm.stats.con.consess{1}.tcon.name = conmat.con{1};
matlabbatch{3}.spm.stats.con.consess{1}.tcon.weights = conmatARR(1,:);
matlabbatch{3}.spm.stats.con.consess{1}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{2}.tcon.name = conmat.con{2};
matlabbatch{3}.spm.stats.con.consess{2}.tcon.weights = conmatARR(2,:);
matlabbatch{3}.spm.stats.con.consess{2}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{3}.tcon.name = 'Bids';
% matlabbatch{3}.spm.stats.con.consess{3}.tcon.weights = [0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0];
% matlabbatch{3}.spm.stats.con.consess{3}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{3}.tcon.name = conmat.con{3};
matlabbatch{3}.spm.stats.con.consess{3}.tcon.weights = conmatARR(3,:);
matlabbatch{3}.spm.stats.con.consess{3}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{5}.tcon.name = 'RPE';
% matlabbatch{3}.spm.stats.con.consess{5}.tcon.weights = [0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0];
% matlabbatch{3}.spm.stats.con.consess{5}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{4}.tcon.name = conmat.con{4};
matlabbatch{3}.spm.stats.con.consess{4}.tcon.weights = conmatARR(4,:);
matlabbatch{3}.spm.stats.con.consess{4}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{5}.tcon.name = conmat.con{5};
matlabbatch{3}.spm.stats.con.consess{5}.tcon.weights = conmatARR(5,:);
matlabbatch{3}.spm.stats.con.consess{5}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{6}.tcon.name = conmat.con{6};
matlabbatch{3}.spm.stats.con.consess{6}.tcon.weights = conmatARR(6,:);
matlabbatch{3}.spm.stats.con.consess{6}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{7}.tcon.name = conmat.con{7};
matlabbatch{3}.spm.stats.con.consess{7}.tcon.weights = conmatARR(7,:);
matlabbatch{3}.spm.stats.con.consess{7}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{8}.tcon.name = conmat.con{8};
matlabbatch{3}.spm.stats.con.consess{8}.tcon.weights = conmatARR(8,:);
matlabbatch{3}.spm.stats.con.consess{8}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{9}.tcon.name = conmat.con{9};
matlabbatch{3}.spm.stats.con.consess{9}.tcon.weights = conmatARR(9,:);
matlabbatch{3}.spm.stats.con.consess{9}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{10}.tcon.name = conmat.con{10};
matlabbatch{3}.spm.stats.con.consess{10}.tcon.weights = conmatARR(10,:);
matlabbatch{3}.spm.stats.con.consess{10}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{11}.tcon.name = conmat.con{11};
matlabbatch{3}.spm.stats.con.consess{11}.tcon.weights =  conmatARR(11,:);
matlabbatch{3}.spm.stats.con.consess{11}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{12}.tcon.name = conmat.con{12};
matlabbatch{3}.spm.stats.con.consess{12}.tcon.weights = conmatARR(12,:);
matlabbatch{3}.spm.stats.con.consess{12}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{13}.tcon.name = conmat.con{13};
matlabbatch{3}.spm.stats.con.consess{13}.tcon.weights = conmatARR(13,:);
matlabbatch{3}.spm.stats.con.consess{13}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{14}.tcon.name = conmat.con{14};
matlabbatch{3}.spm.stats.con.consess{14}.tcon.weights = conmatARR(14,:);
matlabbatch{3}.spm.stats.con.consess{14}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{15}.tcon.name = conmat.con{15};
matlabbatch{3}.spm.stats.con.consess{15}.tcon.weights = conmatARR(15,:);
matlabbatch{3}.spm.stats.con.consess{15}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{16}.tcon.name = conmat.con{16};
matlabbatch{3}.spm.stats.con.consess{16}.tcon.weights = conmatARR(16,:);
matlabbatch{3}.spm.stats.con.consess{16}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{17}.tcon.name = conmat.con{17};
matlabbatch{3}.spm.stats.con.consess{17}.tcon.weights = conmatARR(17,:);
matlabbatch{3}.spm.stats.con.consess{17}.tcon.sessrep = 'none';

matlabbatch{3}.spm.stats.con.consess{18}.tcon.name = conmat.con{18};
matlabbatch{3}.spm.stats.con.consess{18}.tcon.weights = conmatARR(18,:);
matlabbatch{3}.spm.stats.con.consess{18}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{19}.tcon.name = conmat.con{19};
matlabbatch{3}.spm.stats.con.consess{19}.tcon.weights = conmatARR(19,:);
matlabbatch{3}.spm.stats.con.consess{19}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{20}.tcon.name = conmat.con{20};
matlabbatch{3}.spm.stats.con.consess{20}.tcon.weights = conmatARR(20,:);
matlabbatch{3}.spm.stats.con.consess{20}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{25}.tcon.name = 'Bids S < O';
% matlabbatch{3}.spm.stats.con.consess{25}.tcon.weights = [0 0 0 0 0 0 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0];
% matlabbatch{3}.spm.stats.con.consess{25}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{21}.tcon.name = conmat.con{21};
matlabbatch{3}.spm.stats.con.consess{21}.tcon.weights = conmatARR(21,:);
matlabbatch{3}.spm.stats.con.consess{21}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{27}.tcon.name = 'RPE S < O';
% matlabbatch{3}.spm.stats.con.consess{27}.tcon.weights = [0 0 0 0 0 0 0 0 0 0 0 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0];
% matlabbatch{3}.spm.stats.con.consess{27}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{22}.tcon.name = conmat.con{22};
matlabbatch{3}.spm.stats.con.consess{22}.tcon.weights = conmatARR(22,:);
matlabbatch{3}.spm.stats.con.consess{22}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{23}.tcon.name = conmat.con{23};
matlabbatch{3}.spm.stats.con.consess{23}.tcon.weights = conmatARR(23,:);
matlabbatch{3}.spm.stats.con.consess{23}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{24}.tcon.name = conmat.con{24};
matlabbatch{3}.spm.stats.con.consess{24}.tcon.weights = conmatARR(24,:);
matlabbatch{3}.spm.stats.con.consess{24}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{25}.tcon.name = conmat.con{25};
matlabbatch{3}.spm.stats.con.consess{25}.tcon.weights = conmatARR(25,:);
matlabbatch{3}.spm.stats.con.consess{25}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{26}.tcon.name = conmat.con{26};
matlabbatch{3}.spm.stats.con.consess{26}.tcon.weights = conmatARR(26,:);
matlabbatch{3}.spm.stats.con.consess{26}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{27}.tcon.name = conmat.con{27};
matlabbatch{3}.spm.stats.con.consess{27}.tcon.weights = conmatARR(27,:);
matlabbatch{3}.spm.stats.con.consess{27}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{28}.tcon.name = conmat.con{28};
matlabbatch{3}.spm.stats.con.consess{28}.tcon.weights = conmatARR(28,:);
matlabbatch{3}.spm.stats.con.consess{28}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{29}.tcon.name = conmat.con{29};
matlabbatch{3}.spm.stats.con.consess{29}.tcon.weights = conmatARR(29,:);
matlabbatch{3}.spm.stats.con.consess{29}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{30}.tcon.name = conmat.con{30};
matlabbatch{3}.spm.stats.con.consess{30}.tcon.weights = conmatARR(30,:);
matlabbatch{3}.spm.stats.con.consess{30}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{25}.tcon.name = 'Bids S < O';
% matlabbatch{3}.spm.stats.con.consess{25}.tcon.weights = [0 0 0 0 0 0 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0];
% matlabbatch{3}.spm.stats.con.consess{25}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{31}.tcon.name = conmat.con{31};
matlabbatch{3}.spm.stats.con.consess{31}.tcon.weights = conmatARR(31,:);
matlabbatch{3}.spm.stats.con.consess{31}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{27}.tcon.name = 'RPE S < O';
% matlabbatch{3}.spm.stats.con.consess{27}.tcon.weights = [0 0 0 0 0 0 0 0 0 0 0 -1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0];
% matlabbatch{3}.spm.stats.con.consess{27}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{32}.tcon.name = conmat.con{32};
matlabbatch{3}.spm.stats.con.consess{32}.tcon.weights = conmatARR(32,:);
matlabbatch{3}.spm.stats.con.consess{32}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{33}.tcon.name = conmat.con{33};
matlabbatch{3}.spm.stats.con.consess{33}.tcon.weights = conmatARR(33,:);
matlabbatch{3}.spm.stats.con.consess{33}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{34}.tcon.name = conmat.con{34};
matlabbatch{3}.spm.stats.con.consess{34}.tcon.weights = conmatARR(34,:);
matlabbatch{3}.spm.stats.con.consess{34}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{35}.tcon.name = conmat.con{35};
matlabbatch{3}.spm.stats.con.consess{35}.tcon.weights = conmatARR(35,:);
matlabbatch{3}.spm.stats.con.consess{35}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{36}.tcon.name = conmat.con{36};
matlabbatch{3}.spm.stats.con.consess{36}.tcon.weights = conmatARR(36,:);
matlabbatch{3}.spm.stats.con.consess{36}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{37}.tcon.name = conmat.con{37};
matlabbatch{3}.spm.stats.con.consess{37}.tcon.weights = conmatARR(37,:);
matlabbatch{3}.spm.stats.con.consess{37}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{38}.tcon.name = conmat.con{38};
matlabbatch{3}.spm.stats.con.consess{38}.tcon.weights = conmatARR(38,:);
matlabbatch{3}.spm.stats.con.consess{38}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{39}.tcon.name = conmat.con{39};
matlabbatch{3}.spm.stats.con.consess{39}.tcon.weights = conmatARR(39,:);
matlabbatch{3}.spm.stats.con.consess{39}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{40}.tcon.name = conmat.con{40};
matlabbatch{3}.spm.stats.con.consess{40}.tcon.weights = conmatARR(40,:);
matlabbatch{3}.spm.stats.con.consess{40}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{41}.tcon.name = conmat.con{41};
matlabbatch{3}.spm.stats.con.consess{41}.tcon.weights =  conmatARR(41,:);
matlabbatch{3}.spm.stats.con.consess{41}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{42}.tcon.name = conmat.con{42};
matlabbatch{3}.spm.stats.con.consess{42}.tcon.weights = conmatARR(42,:);
matlabbatch{3}.spm.stats.con.consess{42}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{43}.tcon.name = conmat.con{43};
matlabbatch{3}.spm.stats.con.consess{43}.tcon.weights = conmatARR(43,:);
matlabbatch{3}.spm.stats.con.consess{43}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{44}.tcon.name = conmat.con{44};
matlabbatch{3}.spm.stats.con.consess{44}.tcon.weights = conmatARR(44,:);
matlabbatch{3}.spm.stats.con.consess{44}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{45}.tcon.name = conmat.con{45};
matlabbatch{3}.spm.stats.con.consess{45}.tcon.weights = conmatARR(45,:);
matlabbatch{3}.spm.stats.con.consess{45}.tcon.sessrep = 'none';
matlabbatch{3}.spm.stats.con.consess{46}.tcon.name = conmat.con{46};
matlabbatch{3}.spm.stats.con.consess{46}.tcon.weights = conmatARR(46,:);
matlabbatch{3}.spm.stats.con.consess{46}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{47}.tcon.name = conmat.con{47};
% matlabbatch{3}.spm.stats.con.consess{47}.tcon.weights = conmatARR(47,:);
% matlabbatch{3}.spm.stats.con.consess{47}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{48}.tcon.name = conmat.con{48};
% matlabbatch{3}.spm.stats.con.consess{48}.tcon.weights = conmatARR(48,:);
% matlabbatch{3}.spm.stats.con.consess{48}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{49}.tcon.name = conmat.con{49};
% matlabbatch{3}.spm.stats.con.consess{49}.tcon.weights = conmatARR(49,:);
% matlabbatch{3}.spm.stats.con.consess{49}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{50}.tcon.name = conmat.con{50};
% matlabbatch{3}.spm.stats.con.consess{50}.tcon.weights = conmatARR(50,:);
% matlabbatch{3}.spm.stats.con.consess{50}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{51}.tcon.name = conmat.con{51};
% matlabbatch{3}.spm.stats.con.consess{51}.tcon.weights =  conmatARR(51,:);
% matlabbatch{3}.spm.stats.con.consess{51}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{52}.tcon.name = conmat.con{52};
% matlabbatch{3}.spm.stats.con.consess{52}.tcon.weights = conmatARR(52,:);
% matlabbatch{3}.spm.stats.con.consess{52}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{53}.tcon.name = conmat.con{53};
% matlabbatch{3}.spm.stats.con.consess{53}.tcon.weights = conmatARR(53,:);
% matlabbatch{3}.spm.stats.con.consess{53}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{54}.tcon.name = conmat.con{54};
% matlabbatch{3}.spm.stats.con.consess{54}.tcon.weights = conmatARR(54,:);
% matlabbatch{3}.spm.stats.con.consess{54}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{55}.tcon.name = conmat.con{55};
% matlabbatch{3}.spm.stats.con.consess{55}.tcon.weights = conmatARR(55,:);
% matlabbatch{3}.spm.stats.con.consess{55}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{56}.tcon.name = conmat.con{56};
% matlabbatch{3}.spm.stats.con.consess{56}.tcon.weights = conmatARR(56,:);
% matlabbatch{3}.spm.stats.con.consess{56}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{57}.tcon.name = conmat.con{57};
% matlabbatch{3}.spm.stats.con.consess{57}.tcon.weights = conmatARR(57,:);
% matlabbatch{3}.spm.stats.con.consess{57}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{58}.tcon.name = conmat.con{58};
% matlabbatch{3}.spm.stats.con.consess{58}.tcon.weights = conmatARR(58,:);
% matlabbatch{3}.spm.stats.con.consess{58}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{59}.tcon.name = conmat.con{59};
% matlabbatch{3}.spm.stats.con.consess{59}.tcon.weights = conmatARR(59,:);
% matlabbatch{3}.spm.stats.con.consess{59}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{60}.tcon.name = conmat.con{60};
% matlabbatch{3}.spm.stats.con.consess{60}.tcon.weights = conmatARR(60,:);
% matlabbatch{3}.spm.stats.con.consess{60}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{61}.tcon.name = conmat.con{61};
% matlabbatch{3}.spm.stats.con.consess{61}.tcon.weights =  conmatARR(61,:);
% matlabbatch{3}.spm.stats.con.consess{61}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{62}.tcon.name = conmat.con{62};
% matlabbatch{3}.spm.stats.con.consess{62}.tcon.weights = conmatARR(62,:);
% matlabbatch{3}.spm.stats.con.consess{62}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{63}.tcon.name = conmat.con{63};
% matlabbatch{3}.spm.stats.con.consess{63}.tcon.weights = conmatARR(63,:);
% matlabbatch{3}.spm.stats.con.consess{63}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{64}.tcon.name = conmat.con{64};
% matlabbatch{3}.spm.stats.con.consess{64}.tcon.weights = conmatARR(64,:);
% matlabbatch{3}.spm.stats.con.consess{64}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{65}.tcon.name = conmat.con{65};
% matlabbatch{3}.spm.stats.con.consess{65}.tcon.weights = conmatARR(65,:);
% matlabbatch{3}.spm.stats.con.consess{65}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{66}.tcon.name = conmat.con{66};
% matlabbatch{3}.spm.stats.con.consess{66}.tcon.weights = conmatARR(66,:);
% matlabbatch{3}.spm.stats.con.consess{66}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{67}.tcon.name = conmat.con{67};
% matlabbatch{3}.spm.stats.con.consess{67}.tcon.weights = conmatARR(67,:);
% matlabbatch{3}.spm.stats.con.consess{67}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{68}.tcon.name = conmat.con{68};
% matlabbatch{3}.spm.stats.con.consess{68}.tcon.weights = conmatARR(68,:);
% matlabbatch{3}.spm.stats.con.consess{68}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{69}.tcon.name = conmat.con{69};
% matlabbatch{3}.spm.stats.con.consess{69}.tcon.weights = conmatARR(69,:);
% matlabbatch{3}.spm.stats.con.consess{69}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{70}.tcon.name = conmat.con{70};
% matlabbatch{3}.spm.stats.con.consess{70}.tcon.weights = conmatARR(70,:);
% matlabbatch{3}.spm.stats.con.consess{70}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{71}.tcon.name = conmat.con{71};
% matlabbatch{3}.spm.stats.con.consess{71}.tcon.weights =  conmatARR(71,:);
% matlabbatch{3}.spm.stats.con.consess{71}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{72}.tcon.name = conmat.con{72};
% matlabbatch{3}.spm.stats.con.consess{72}.tcon.weights = conmatARR(72,:);
% matlabbatch{3}.spm.stats.con.consess{72}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{73}.tcon.name = conmat.con{73};
% matlabbatch{3}.spm.stats.con.consess{73}.tcon.weights = conmatARR(73,:);
% matlabbatch{3}.spm.stats.con.consess{73}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{74}.tcon.name = conmat.con{74};
% matlabbatch{3}.spm.stats.con.consess{74}.tcon.weights = conmatARR(74,:);
% matlabbatch{3}.spm.stats.con.consess{74}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{75}.tcon.name = conmat.con{75};
% matlabbatch{3}.spm.stats.con.consess{75}.tcon.weights = conmatARR(75,:);
% matlabbatch{3}.spm.stats.con.consess{75}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{76}.tcon.name = conmat.con{76};
% matlabbatch{3}.spm.stats.con.consess{76}.tcon.weights = conmatARR(76,:);
% matlabbatch{3}.spm.stats.con.consess{76}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{77}.tcon.name = conmat.con{77};
% matlabbatch{3}.spm.stats.con.consess{77}.tcon.weights = conmatARR(77,:);
% matlabbatch{3}.spm.stats.con.consess{77}.tcon.sessrep = 'none';
% matlabbatch{3}.spm.stats.con.consess{78}.tcon.name = conmat.con{78};
% matlabbatch{3}.spm.stats.con.consess{78}.tcon.weights = conmatARR(78,:);
% matlabbatch{3}.spm.stats.con.consess{78}.tcon.sessrep = 'none';


matlabbatch{3}.spm.stats.con.delete = 0;
%% Save batch and run
save('matlabbatch');
spm_jobman('run',matlabbatch);
cd ..
file = 'resDoneModelEPRiskRipe0sAllCAT.txt';
save(file)
    else 
        continue
    end
else
    continue
end

end