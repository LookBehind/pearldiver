#!/bin/bash
# Blackwell hand-loop test (pearl-t120-test group only): goldens for each candidate cubin, then paired mining A/B of the first all-MATCH one vs x4n.
echo "T120 start"; nvidia-smi --query-gpu=name,driver_version,clocks.max.sm --format=csv,noheader | sed 's/^/T120 gpu: /'
R=https://raw.githubusercontent.com/LookBehind/pearldiver/refs/heads/main
mkdir -p /opt/t && curl -fsSL $R/t120.tar.gz | tar xz -C /opt/t && curl -fsSL $R/pearldiver-salad-bw.tar.gz | tar xz -C /opt
cd /opt/t; WAL=$(curl -fsSL $R/salad-control-research.txt | sed -n "s/^WALLET=//p"); GOOD=""
for c in h0 ex0; do for f in gputest_128x384x2048_c0.txt gputest_n5.txt gputest_512x1152x4096_c64.txt; do
  echo "T120 base $c $f: $(PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$c.cubin timeout 120 ./gt120g golden/$f 2>&1 | grep -oE "illegal [a-z]+|found -?[0-9]+|MISMATCH|MATCH" | head -3 | tr '\n' ' ')"; done; done
for f in gputest_n5.txt gputest_512x1152x4096_c64.txt; do
  echo "T120 base w128x $f: $(PG_MODE=w128x timeout 120 ./gt120g golden/$f 2>&1 | grep -oE "illegal [a-z]+|found -?[0-9]+|MISMATCH|MATCH" | head -3 | tr '\n' ' ')"
  echo "T120 base h0-noreorder $f: $(PG_NOREORDER=1 PG_MODE=w128h PG_CUBIN_FILE=/opt/t/h0.cubin timeout 120 ./gt120g golden/$f 2>&1 | grep -oE "illegal [a-z]+|found -?[0-9]+|MISMATCH|MATCH" | head -3 | tr '\n' ' ')"; done
NG=$(ls golden/gputest_*.txt | wc -l)
for C in ${T120_CUBINS:-hb2.cubin}; do for rep in 1 2; do
  ok=0; errs=""
  for f in golden/gputest_*.txt; do o=$(PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C timeout 120 ./gt120 $f 2>&1)
    echo "$o" | grep -q -- "-> MATCH" && ok=$((ok+1)); errs="$errs $(echo "$o" | grep -oE "illegal [a-z]+|found -?[0-9]+" | head -1 | tr ' ' '_')"; done
  echo "T120 gold $C rep$rep: $ok/$NG MATCH |$errs"
  [ $ok = $NG ] && [ $rep = 2 ] && [ -z "$GOOD" ] && GOOD=$C
done; done
M=/opt/pearldiver-salad/v/x4n/pearldiver; [ -x $M ] || M=/opt/pearldiver-salad/pearldiver
arm() {  # $1 label, rest env; 300 s, median of the last [stat] rates
  env "${@:2}" timeout 300 $M --pool pool.swipe2win.co:3333 --wallet "$WAL" --worker t120 --gpus 0 --api-port 21399 > /tmp/arm.log 2>&1
  r=$(grep -oE "\[stat\] [0-9.]+ T MAC" /tmp/arm.log | awk '{print $2}' | tail -8 | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')
  echo "T120 arm $1: ${r:-none} TH/s | acc $(grep -ciE "accepted" /tmp/arm.log) | rej $(grep -ciE "rejected" /tmp/arm.log) | $(grep -oE "verify[a-z -]*fail[a-z]*|illegal [a-z]+|launch failed" /tmp/arm.log | sort -u | tr '\n' ' ')"
}
if [ -n "$GOOD" ]; then echo "T120 good cubin: $GOOD"; for i in 1 2 3; do arm x4n PG_MODE=w128s; arm "hand-$GOOD" PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$GOOD; done
else echo "T120 no cubin passed all goldens -> no mining arms"; fi
echo "T120 done"; export PEARL_CONTROL_URL=$R/salad-control-research.txt; exec /opt/pearldiver-salad/run.sh
