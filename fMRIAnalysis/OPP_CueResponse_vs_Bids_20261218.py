#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
OPP_CueResponse_vs_Bids_20261218.py

Trial-by-trial relation between anterior insula cue responses and bids.
Configured via paths below; no command-line arguments.

ANALYSIS
  1. Reads the single-trial cue responses written by
     OPP_CueTrial_ROIMeans_20261218.py (mean parameter estimate per cue event
     and mask). Only the cue presentations are used (event == 'cue'), in the
     two anatomical masks AIns_L and AIns_R.
  2. Reads the behavioral table (bids; target 0 = self, 1 = other). Rows are
     taken in order within participant and target.
  3. For each mask and each target, fits
         bids ~ response_centered + participant_mean   (random intercept per participant)
     - response_centered = single-trial response minus that participant's
       mean response for that target. Its coefficient is the trial-to-trial
       relation within a participant.
     - participant_mean = the participant-by-target mean response, which
       accounts for between-participant variation.
     - REML (restricted maximum likelihood).
     No standardization. No random slopes.
  4. Other minus self: one model on both targets,
         bids ~ target * response_centered + target * participant_mean
     The reported coefficient is target x response_centered.
  5. FDR (Benjamini-Hochberg) over the two masks, per test.

OUTPUT
  CueResponse_vs_Bids_AnatomicalAIns_Dec2026.csv

Requires numpy, pandas, statsmodels.
"""
import os
import numpy as np
import pandas as pd
import statsmodels
import statsmodels.formula.api as smf
from statsmodels.stats.multitest import multipletests

# ----------------------------------------------------------------------------
# PATHS
# ----------------------------------------------------------------------------
REV      = os.path.join(os.path.expanduser('~'), 'Documents', 'OPP', 'iScienceRevision')
ROI_FILE = os.path.join(REV, 'CueTrialROI_Dec2026', 'CueTrial_ROIMeans_Dec2026.csv')
BEH_FILE = os.path.join(REV, 'BehavioralDataOPPI_20250206.csv')
OUT_FILE = os.path.join(REV, 'CueTrialROI_Dec2026', 'CueResponse_vs_Bids_AnatomicalAIns_Dec2026.csv')
MASKS    = ['AIns_L', 'AIns_R']          # the two anatomical anterior insula masks

for f in (ROI_FILE, BEH_FILE):
    if not os.path.isfile(f):
        raise SystemExit('File not found: %s\nChange the path at the top of this script.' % f)

print('statsmodels version: %s   pandas %s   numpy %s' % (statsmodels.__version__, pd.__version__, np.__version__))

roi = pd.read_csv(ROI_FILE)
beh = pd.read_csv(BEH_FILE)

# subject 1..33 in the behavioral table = OPP103..OPP136 (no 121), by position
subs = sorted(roi['subject'].unique())
if len(subs) != beh['subject'].nunique():
    raise SystemExit('Participants: %d in the ROI table, %d in the behavioral table.' % (len(subs), beh['subject'].nunique()))
beh = beh.copy()
beh['sub'] = beh['subject'].map({i + 1: s for i, s in enumerate(subs)})
beh['trial'] = beh.groupby(['sub', 'target']).cumcount() + 1      # row order = trial order

rows = []
for mask in MASKS:
    r = roi[(roi['ROI'] == mask) & (roi['event'] == 'cue')][['subject', 'target', 'trial', 'mean_beta']]
    r = r.rename(columns={'subject': 'sub'})
    d = beh[['sub', 'target', 'trial', 'bids']].merge(r, on=['sub', 'target', 'trial'], how='inner')
    if len(d) != len(beh):
        raise SystemExit('%s: %d trials matched, %d expected.' % (mask, len(d), len(beh)))
    d['m'] = d.groupby(['sub', 'target'])['mean_beta'].transform('mean')     # participant mean (per target)
    d['cw'] = d['mean_beta'] - d['m']                                        # centered within participant
    for tg, name in ((0, 'self'), (1, 'other')):
        x = d[d['target'] == tg]
        fit = smf.mixedlm('bids ~ cw + m', x, groups=x['sub']).fit(reml=True)
        ci = fit.conf_int().loc['cw']
        rows.append(dict(ROI=mask, test=name, n_trials=len(x), n_participants=x['sub'].nunique(),
                         b=fit.params['cw'], se=fit.bse['cw'], z=fit.tvalues['cw'], p=fit.pvalues['cw'],
                         ci_low=ci[0], ci_high=ci[1]))
    fit = smf.mixedlm('bids ~ target * cw + target * m', d, groups=d['sub']).fit(reml=True)
    k = 'target:cw'
    ci = fit.conf_int().loc[k]
    rows.append(dict(ROI=mask, test='other minus self', n_trials=len(d), n_participants=d['sub'].nunique(),
                     b=fit.params[k], se=fit.bse[k], z=fit.tvalues[k], p=fit.pvalues[k], ci_low=ci[0], ci_high=ci[1]))

out = pd.DataFrame(rows)
out['p_fdr_2masks'] = np.nan
for tname in out['test'].unique():
    sel = out['test'] == tname
    out.loc[sel, 'p_fdr_2masks'] = multipletests(out.loc[sel, 'p'], method='fdr_bh')[1]
out.to_csv(OUT_FILE, index=False)
pd.set_option('display.width', 200)
print(out.round(4).to_string(index=False))
print('\nSaved: %s' % OUT_FILE)
