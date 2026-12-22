# -*- coding: utf-8 -*-
"""
OPP_CueByRiskEP_20261220.py

Trial-by-trial relation between single-trial cue and pain outcome responses
as a function of Risk and expected pain (EP). No arguments.

MODEL (per mask; self and other fitted separately)
  outcome response ~ cw * risk + cw * ep + m
  random intercept per participant, REML (statsmodels mixedlm).

  cw    single-trial cue response (mean parameter estimate in the mask),
        centered within participant and target
  m     participant mean of the cue response (per target)
  risk  Risk1 of the behavioral table, mean-centered
  ep    EP1 of the behavioral table, mean-centered

  Reported terms: cw:risk and cw:ep.
  Other - self: target:cw:risk and target:cw:ep in
  outcome response ~ target * cw * risk + target * cw * ep + target * m.

  All trials are included (delivered pain intensity 0 to 3).
  p values are two-tailed; pFDR is Benjamini-Hochberg across the six masks,
  separately for each term and for self, other and other - self.

INPUT
  CueTrial_ROIMeans_Dec2026.csv      (OPP_CueTrial_ROIMeans_20261218.py)
  OutcomeTrial_ROIMeans_Dec2026.csv  (OPP_OutcomeTrial_ROIMeans_20261220.py)
  BehavioralDataOPPI_20250206.csv    rows in trial order within participant
                                     and target

OUTPUT
  CueByRiskEP_Dec2026.csv
  columns: term, who, mask, n_trials, b, se, p, pFDR

Requires numpy, pandas, statsmodels.
"""
import os
import warnings
import numpy as np
import pandas as pd
import statsmodels.formula.api as smf
from statsmodels.stats.multitest import multipletests

# ----------------------------- paths ----------------------------------------
REV      = os.path.join(os.path.expanduser('~'), 'Documents', 'OPP', 'iScienceRevision')
CUE_FILE = os.path.join(REV, 'CueTrialROI_Dec2026', 'CueTrial_ROIMeans_Dec2026.csv')
OUT_FILE = os.path.join(REV, 'CueTrialROI_Dec2026', 'OutcomeTrial_ROIMeans_Dec2026.csv')
BEH_FILE = os.path.join(REV, 'BehavioralDataOPPI_20250206.csv')
RES_FILE = os.path.join(REV, 'CueTrialROI_Dec2026', 'CueByRiskEP_Dec2026.csv')
MASKS    = ['AIns_L', 'AIns_R', 'Caud_L', 'Caud_R', 'Put_L', 'Put_R']

for f in (CUE_FILE, OUT_FILE, BEH_FILE):
    if not os.path.isfile(f):
        raise SystemExit('File not found: %s' % f)

cue = pd.read_csv(CUE_FILE)
out = pd.read_csv(OUT_FILE)
beh = pd.read_csv(BEH_FILE)

# subject 1..33 in the behavioral table = OPP103..OPP136 (no 121), by position
subs = sorted(cue['subject'].unique())
if len(subs) != beh['subject'].nunique() or sorted(out['subject'].unique()) != subs:
    raise SystemExit('The three tables do not have the same participants.')
beh = beh.copy()
beh['sub'] = beh['subject'].map({i + 1: s for i, s in enumerate(subs)})
beh['trial'] = beh.groupby(['sub', 'target']).cumcount() + 1       # row order = trial order
key = ['sub', 'target', 'trial']

TERMS = [('cue x risk', 'cw:risk', 'target:cw:risk'), ('cue x EP', 'cw:ep', 'target:cw:ep')]


def fit(formula, data):
    with warnings.catch_warnings():
        warnings.simplefilter('ignore')
        return smf.mixedlm(formula, data, groups=data['sub']).fit(reml=True)


rows = []
for mask in MASKS:
    c = cue[(cue['ROI'] == mask) & (cue['event'] == 'cue')][['subject', 'target', 'trial', 'mean_beta']]
    c = c.rename(columns={'subject': 'sub', 'mean_beta': 'cue'})
    o = out[out['ROI'] == mask][['subject', 'target', 'trial', 'mean_beta']]
    o = o.rename(columns={'subject': 'sub', 'mean_beta': 'outc'})
    d = beh[key + ['Risk1', 'EP1']].merge(c, on=key, how='inner').merge(o, on=key, how='inner')
    if len(d) != len(beh):
        raise SystemExit('%s: %d trials matched, %d expected.' % (mask, len(d), len(beh)))
    d['risk'] = d['Risk1'] - d['Risk1'].mean()
    d['ep'] = d['EP1'] - d['EP1'].mean()
    d['m'] = d.groupby(['sub', 'target'])['cue'].transform('mean')     # participant mean (per target)
    d['cw'] = d['cue'] - d['m']                                        # centered within participant
    fits = {'self':  fit('outc ~ cw * risk + cw * ep + m', d[d['target'] == 0]),
            'other': fit('outc ~ cw * risk + cw * ep + m', d[d['target'] == 1]),
            'other - self': fit('outc ~ target * cw * risk + target * cw * ep + target * m', d)}
    for term_name, t_single, t_diff in TERMS:
        for who, f in fits.items():
            t = t_diff if who == 'other - self' else t_single
            n = len(d) if who == 'other - self' else int((d['target'] == (0 if who == 'self' else 1)).sum())
            rows.append(dict(term=term_name, who=who, mask=mask, n_trials=n,
                             b=f.params[t], se=f.bse[t], p=f.pvalues[t]))

res = pd.DataFrame(rows)
res['pFDR'] = np.nan
for _, g in res.groupby(['term', 'who']):
    res.loc[g.index, 'pFDR'] = multipletests(g['p'], method='fdr_bh')[1]
res.to_csv(RES_FILE, index=False)

for term_name, _, _ in TERMS:
    print('\n%s -> outcome response' % term_name)
    print('%-7s | %-24s | %-24s | %-24s' % ('mask', 'self   b      p   pFDR', 'other  b      p   pFDR', 'other - self b  p  pFDR'))
    for mask in MASKS:
        s = res[(res['term'] == term_name) & (res['mask'] == mask)].set_index('who')
        print('%-7s | %s | %s | %s' % tuple([mask] + ['%7.3f  %.3f  %.3f' % (s.loc[w, 'b'], s.loc[w, 'p'], s.loc[w, 'pFDR'])
                                                       for w in ('self', 'other', 'other - self')]))
print('\nSaved: %s' % RES_FILE)
