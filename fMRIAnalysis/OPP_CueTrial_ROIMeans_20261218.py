# -*- coding: utf-8 -*-
"""
OPP_CueTrial_ROIMeans_20261218.py

Single-trial cue responses in the left and right anatomical anterior insula
masks (AAL3). No arguments.

ANALYSIS
  Extract mean parameter estimates within each mask from the single-trial
  cue model (ResultsModel1EPRiskCATLSS_CueOnset, estimated by
  OPP_FirstLevel_SingleTrial_CueOnset_20261216.m). The output contains one
  row per participant x event x mask.

  Masks are binarized after replacing NaN with 0, then resampled to the
  image grid using nearest-neighbor interpolation.

CUE REGRESSOR ORDER
  In the single-trial cue model each target has 2 x (number of trials)
  regressors named CueOnsets_Self<k> / CueOnsets_Other<k>: the first half are
  the cue presentations, the second half are the bid outcomes
  (cueOnsets = [cue onsets; bid-outcome onsets]).
  Both halves are saved, with a column 'event' ('cue' or 'bid_outcome').

OUTPUT
  CueTrial_ROIMeans_Dec2026.csv
  columns: subject, target (0 = self, 1 = other), event, trial, k_in_name,
           beta_file, ROI, n_vox, mean_beta

Requires numpy, pandas, nibabel, scipy, nilearn.
"""

import os
import re
import numpy as np
import pandas as pd
import nibabel as nib
from scipy.io import loadmat
from nilearn.image import resample_to_img

# ----------------------------- paths ----------------------------------------
lssRoot    = os.path.join(os.path.expanduser('~'), 'Documents', 'OPP', 'LSS2026')
LSS_CUE    = 'ResultsModel1EPRiskCATLSS_CueOnset'
roiLatPath = '/path/to/ROIs'
outDir     = os.path.join(os.path.expanduser('~'), 'Documents', 'OPP',
                          'iScienceRevision', 'CueTrialROI_Dec2026')

SUBJ_IDS = list(range(103, 121)) + list(range(122, 137))      # 33 participants, no 121
ROIS     = ['AIns_L', 'AIns_R']      # left and right anatomical anterior insula masks

# ----------------------------- checks ---------------------------------------
if not os.path.isdir(roiLatPath):
    raise SystemExit('Masks not found: %s' % roiLatPath)
if not os.path.isdir(lssRoot):
    raise SystemExit('Not found: %s' % lssRoot)
missing = [r for r in ROIS if not os.path.exists(os.path.join(roiLatPath, r + '.nii'))]
if missing:
    print('Mask files in the folder:')
    for f in sorted(os.listdir(roiLatPath)):
        if f.endswith('.nii') and not f.startswith('._'):
            print('   ', f)
    raise SystemExit('These masks were not found under the names expected: %s' % missing)
os.makedirs(outDir, exist_ok=True)

# reference image grid: first beta that exists
ref_img = None
for sid in SUBJ_IDS:
    b = os.path.join(lssRoot, 'OPP%d' % sid, LSS_CUE, 'beta_0001.nii')
    if os.path.exists(b):
        ref_img = nib.load(b)
        break
if ref_img is None:
    raise SystemExit('No beta_0001.nii found in any %s folder.' % LSS_CUE)


def clean_mask(roiPath, ref):
    """NaN -> 0, binarize, resample to the image grid (nearest neighbor)."""
    img = nib.load(roiPath)
    data = np.nan_to_num(img.get_fdata(), nan=0.0)
    binimg = nib.Nifti1Image((data > 0).astype(np.uint8), img.affine, img.header)
    res = resample_to_img(binimg, ref, interpolation='nearest')
    return np.nan_to_num(res.get_fdata()) > 0


masks = {}
print('=== Masks on the image grid ===')
for r in ROIS:
    masks[r] = clean_mask(os.path.join(roiLatPath, r + '.nii'), ref_img)
    print('  %-7s %6d voxels' % (r, int(masks[r].sum())))
    if masks[r].sum() == 0:
        raise SystemExit('Mask %s is empty on the image grid.' % r)

# ----------------------------- main loop ------------------------------------
rows = []
skipped = []
for sid in SUBJ_IDS:
    sub = 'OPP%d' % sid
    lss_dir = os.path.join(lssRoot, sub, LSS_CUE)
    spm_file = os.path.join(lss_dir, 'SPM.mat')
    if not os.path.exists(spm_file):
        print('%s: no SPM.mat, skipped' % sub)
        skipped.append(sub)
        continue
    mat = loadmat(spm_file, squeeze_me=True, struct_as_record=False, variable_names=['SPM'])
    names = [str(n) for n in mat['SPM'].xX.name]

    found = {0: [], 1: []}                      # 0 = self, 1 = other
    for i, name in enumerate(names):
        bf = 'beta_%04d.nii' % (i + 1)
        m = re.search(r'CueOnsets_Self(\d+)', name)
        if m:
            found[0].append((int(m.group(1)), bf))
            continue
        m = re.search(r'CueOnsets_Other(\d+)', name)
        if m:
            found[1].append((int(m.group(1)), bf))

    msg = []
    for tg in (0, 1):
        lst = sorted(found[tg], key=lambda x: x[0])
        n_half = len(lst) // 2                  # first half cue, second half bid outcome
        msg.append('%s %d regressors (%d trials)' % ('self' if tg == 0 else 'other', len(lst), n_half))
        for pos, (k, bf) in enumerate(lst):
            event = 'cue' if pos < n_half else 'bid_outcome'
            trial = pos + 1 if pos < n_half else pos + 1 - n_half
            fpath = os.path.join(lss_dir, bf)
            if not os.path.exists(fpath):
                print('   %s missing' % fpath)
                continue
            vol = nib.load(fpath).get_fdata()
            for r in ROIS:
                vals = vol[masks[r]]
                vals = vals[np.isfinite(vals)]
                rows.append(dict(subject=sub, target=tg, event=event, trial=trial,
                                 k_in_name=k, beta_file=bf, ROI=r,
                                 n_vox=int(vals.size),
                                 mean_beta=float(vals.mean()) if vals.size else np.nan))
    print('%s: %s' % (sub, '; '.join(msg)))

df = pd.DataFrame(rows)
outFile = os.path.join(outDir, 'CueTrial_ROIMeans_Dec2026.csv')
df.to_csv(outFile, index=False)

print('\nDone. %d rows, %d participants.' % (len(df), df['subject'].nunique()))
print('Saved: %s' % outFile)
if skipped:
    print('Skipped: %s' % ', '.join(skipped))
