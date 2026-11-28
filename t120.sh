#!/bin/bash
# Blackwell hand-loop test (pearl-t120-test group only): goldens for each candidate cubin, then paired mining A/B of the first all-MATCH one vs x4n.
echo "T120 start"; nvidia-smi --query-gpu=name,driver_version,clocks.max.sm --format=csv,noheader | sed 's/^/T120 gpu: /'
R=https://raw.githubusercontent.com/LookBehind/pearldiver/refs/heads/main
mkdir -p /opt/t && curl -fsSL $R/t120.tar.gz | tar xz -C /opt/t && curl -fsSL $R/pearldiver-salad-bw.tar.gz | tar xz -C /opt
cd /opt/t; WAL=$(curl -fsSL $R/salad-control-research.txt | sed -n "s/^WALLET=//p"); GOOD=""
( PG_MODE=w128h PG_CUBIN_FILE=/opt/t/hp1.cubin timeout 60 ./gt120 golden/gputest_n5.txt > /tmp/hp1.txt 2>&1; echo "rc=$?" >> /tmp/hp1.txt ) 2>>/tmp/hp1.txt; head -8 /tmp/hp1.txt | cut -c1-200 | sed "s/^/T120 hp1out: /"
( PG_MODE=w128x PG_CUBIN_FILE=/opt/t/hp1.cubin timeout 60 ./gt120 golden/gputest_n5.txt > /tmp/hp1x.txt 2>&1; echo "rc=$?" >> /tmp/hp1x.txt ) 2>>/tmp/hp1x.txt; head -4 /tmp/hp1x.txt | cut -c1-200 | sed "s/^/T120 hp1x: /"
for c in hp240 hp240_rt hp1 h0; do ( PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$c.cubin timeout 60 ./gt120 golden/gputest_n5.txt > /tmp/o.txt 2>&1; echo "rc=$?" >> /tmp/o.txt ) 2>>/tmp/o.txt
  echo "T120 load $c: $(grep -oE "rc=[0-9]+|Segmentation fault|expected [0-9]+ hits, GPU found -?[0-9]+|illegal [a-z]+|load failed|no w128s|smem attr failed" /tmp/o.txt | sort -u | tr '\n' ' ')"; done
FILES_DONE=1
NG=$(ls golden/gputest_*.txt | wc -l)
for C in ${T120_CUBINS:-hb3.cubin}; do for rep in 1 2 3; do
  ok=0; errs=""
  for f in golden/gputest_*.txt; do o=$(PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C timeout 120 ./gt120g $f 2>&1)
    echo "$o" | grep -q -- "-> MATCH" && ok=$((ok+1)); errs="$errs $(echo "$o" | grep -oE "illegal [a-z]+|expected [0-9]+ hits, GPU found -?[0-9]+" | head -1 | sed 's/expected //; s/ hits, GPU found /->/')"; done
  echo "T120 gold $C rep$rep: $ok/$NG MATCH |$errs"
  [ $ok = $NG ] && [ $rep = 3 ] && [ -z "$GOOD" ] && GOOD=$C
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
