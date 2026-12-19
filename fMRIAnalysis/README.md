# fMRI analysis: pain expectations for self and other (OPP)

Analysis scripts for the fMRI study of pain expectations for self and other.
Configure the input, output and temporary directories at the top of each script
before execution. The scripts use local paths and do not take command-line
arguments. The archive contains the analysis scripts and contrast-weight table;
MRI data, behavioral data, nuisance regressors and ROI masks are separate inputs.

## Expected folders

```
ImagingData/
  Dicom/<subject>/<subject>Images/      raw NIfTI images: Run1*/, Run2*/ (f*.nii, rp*.txt with
                                        the PhysIO regressors), gre*/ (fieldmap), t1*/
  Behavioral/<subject>/                 *selfRegressors2024*, *otherRegressors2024*,
                                        *selfRegressors2026*, *otherRegressors2026*
  Behavioral/MasterOrder.mat            run order (FirstRun) and inclusion (FullData)
  Imaging_Analysis/ModelEPRiskCAT_ConMatrix.csv
  Preproc2026/<subject>/                written by the preprocessing and first-level scripts
  SecondLevel_Analyses/<model>/<contrast>/
ROIs/                                   AIns_L, AIns_R, Caud_L, Caud_R, Put_L, Put_R,
                                        L_AIns_Surp_CC_NII, R_AIns_Surp_CC_NII (.nii)
```

## Analysis workflow

| Step | Script | Analysis |
|---|---|---|
| 1 | `OPP_Preprocess_STC_Dec2026.m` | Slice timing (slice acquisition times of the multiband sequence), fieldmap, realign and unwarp, bias correction, coregistration, segmentation, normalization, smoothing |
| 2 | `OPP_FirstLevel_3GLMs_Dec2026.m` | First-level model in three versions: orthogonalized with physiological regressors (reported in the main text), not orthogonalized, without physiological regressors |
| 3 | `OPP_FirstLevel_Subjective_Dec2026.m` | First-level model with subjective (Prelec) expected pain, risk, prediction error and surprise |
| 4 | `OPP_DesignDiagnostics_Dec2026.m` | Volumes per run; correlations between task and nuisance regressors; residual degrees of freedom |
| 5 | `OPP_MotionCheck_FirstLevel_20261218.m` | Framewise displacement; edge-to-inside ratio of the first-level T maps |
| 6 | `OPP_SecondLevel_4Models_20261216.m` | One-sample t-tests for the 46 contrasts of each model |
| 7 | `OPP_SVC_Betas_WholeBrain_CV_20261216.m` | Small-volume correction in the masks; mask means; whole-brain results; leave-one-subject-out effect sizes |
| 8 | `OPP_WholeBrain_LocalMaxima_20261216.m` | Whole-brain clusters with local maxima, both directions of each contrast |
| 9 | `OPP_FirstLevel_SingleTrial_CueOnset_20261216.m` | Single-trial model: one regressor per cue event |
| 10 | `OPP_CueTrial_ROIMeans_20261218.py` | Mean single-trial cue response in the left and right anatomical anterior insula masks |
| 11 | `OPP_CueResponse_vs_Bids_20261218.py` | Linear mixed-effects models of bids on the single-trial anterior insula cue response |

`ModelEPRiskCAT_ConMatrix.csv` holds the first-level contrast weights by
design-matrix column.

## Additional inputs and configuration

- The contrast table supplied in this archive must be placed at
  `ImagingData/Imaging_Analysis/ModelEPRiskCAT_ConMatrix.csv`,
  or its path must be configured in the first- and second-level scripts.
- The first-level models require the whole-brain mask `mask_ICV.nii` in
  the SPM `tpm` directory. Group-level ROI analysis requires the NIfTI masks
  listed above.
- Step 9 writes its results to the configured `OUT_ROOT` directory. Set
  `lssRoot` in step 10 to the same directory; set the input and output paths
  for step 11 to the corresponding files.
- The behavioral table used by step 11 is
  `BehavioralDataOPPI_20250206.csv`. Its rows must be in trial order
  within participant and target.
- Several scripts use temporary working directories that are cleared after
  processing. Use dedicated directories distinct from the raw data and
  other files.

## Software

- MATLAB and SPM12.
- SPM bias-correction toolbox (default preprocessing configuration);
  MATLAB Parallel Computing Toolbox for parallel processing; Statistics
  and Machine Learning Toolbox for ROI statistics.
- TAPAS PhysIO for generation of the physiological nuisance regressors
  used as inputs to the first-level models (`PhysioTemp_job.m` is not included
  in this archive).
- Python 3 with NumPy, pandas, SciPy, NiBabel, Nilearn and statsmodels.
