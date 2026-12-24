#!/usr/bin/env bash
# Mirror-tier balance sweep: Bastion vs Mire at equal gold, both side orders.
# Prints Bastion's average win rate per tier (50% = balanced).
cd "$(dirname "$0")/.."
N=${N:-100}
budget=(0 2400 2400 3000 5000 4400)
b=(x levy crossbowman halberdier outrider sunblade)
m=(x bog_imp spitter mudhulk marsh_wyrm rot_hydra)
val() { python3 -c "import json;u=json.load(open('data/units.json'))['$1'];print(u['cost'].get('gold',0)+200*sum(c for r,c in u['cost'].items() if r!='gold'))"; }
for t in 1 2 3 4 5; do
  vb=$(val ${b[$t]}); vm=$(val ${m[$t]})
  nb=$(( budget[t] / vb )); nm=$(( budget[t] / vm ))
  w1=$(./sim.sh ${b[$t]}:$nb vs ${m[$t]}:$nm n=$N | grep -oP 'A wins \K[0-9.]+')
  w2=$(./sim.sh ${m[$t]}:$nm vs ${b[$t]}:$nb n=$N | grep -oP 'B wins \K[0-9.]+')
  printf "t%d %-11s x%-3d vs %-10s x%-3d  bastion win: %5s%% / %5s%%\n" $t ${b[$t]} $nb ${m[$t]} $nm $w1 $w2
done
