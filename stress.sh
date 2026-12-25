#!/bin/sh
# Tries to break Macropad. Hidden: no windows on screen, no real pointer, speakers, screens, keys or saved settings.
# ./stress.sh            a few minutes     ./stress.sh quick   under a minute     ./stress.sh memory|threads   Apple's memory and thread checkers
# ./stress.sh cost       not a test: what a slide, a drawing, an open window and one look at the keyboard cost, in processor time
cd "$(dirname "$0")"; T="${TMPDIR:-/tmp}/macropad-stress-build"; [ "$(df -k "$HOME" | tail -1 | awk '{print $4}')" -gt 2000000 ] || { echo "Less than 2 GB free on this disk. Building the test could fill it, so nothing was started."; exit 1; }
mkdir -p "$T"; B="$T/Macropad"; HOW="-O -wmo"; Q=$1
# The memory checker hoards freed memory, which looks like a leak in the test that opens and closes everything. So it may keep only a little.
export ASAN_OPTIONS=quarantine_size_mb=4:thread_local_quarantine_size_kb=64
case "$Q" in memory) HOW="-Onone -g -sanitize=address";; threads) HOW="-Onone -g -sanitize=thread";; esac
swiftc $HOW -module-cache-path "$T/cache" -D STRESS -swift-version 5 -target arm64-apple-macos15.0 Shared/Kit.swift Sources/*.swift Stress/*.swift -o "$B" 2>&1 | grep -E 'error' && exit 1
bad=0; SEED=${SEED:-$(date +%s)}
t() { nice -n 10 "$B" --stress "$@"; r=$?; [ $r -gt 1 ] && echo "BAD  $*: stopped with code $r"; [ $r -ne 0 ] && bad=$((bad+1)); }
F=300000; N=200000; U=1500; K=2000; O=40; C=1200; case "$Q" in quick) F=60000; N=30000; U=300; K=300; O=5; C=150;; memory|threads) F=60000; N=30000; U=250; K=100; O=5; C=300;; esac
[ "$Q" = cost ] && { for c in none slide draw slideopen practice pad apps check frame look volume memory; do "$B" --stress cost $c; done; rm -rf "$T"; exit; }
echo "seed $SEED"
for c in nan inf huge count; do t touch $c; done
for c in same cut noise oneBadShape oneBadApp newerVersion extreme oddShapes locked readOnly twice; do t settings $c; done
t scenes; t more; t full; for c in key teach steps record choose lines watch unplug; do t pages $c; done; t life 200 $SEED; for i in 0 1 2 3 4; do t clicks $C $((SEED/5*5+i)); done; for i in 1 2 3 4; do t fuzz $F $((SEED+i)); done
t frames $N $SEED --one; t frames $N $SEED
t drag; t ui $U $SEED; t ui $U $((SEED+1)); t soak $O $SEED; t displays 40
[ "$Q" = memory ] || [ "$Q" = threads ] || { t scale; t shapes $K $SEED; }
rm -rf "$T"; [ $bad = 0 ] && echo "Everything held." || echo "$bad tests found something."
