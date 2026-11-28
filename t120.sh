#!/bin/bash
# Blackwell hand-loop test (pearl-t120-test group only): goldens of the sm_120 hand loop vs x4n, then paired mining A/B.
echo "T120 start"; nvidia-smi --query-gpu=name,driver_version,clocks.max.sm --format=csv,noheader | sed 's/^/T120 gpu: /'
R=https://raw.githubusercontent.com/LookBehind/pearldiver/refs/heads/main
mkdir -p /opt/t && curl -fsSL $R/t120.tar.gz | tar xz -C /opt/t && curl -fsSL $R/pearldiver-salad-bw.tar.gz | tar xz -C /opt
cd /opt/t; C=${T120_CUBIN:-hb1.cubin}
for mode in ref hand; do for f in golden/gputest_*.txt; do
  if [ $mode = ref ]; then o=$(PG_MODE=w128s ./gt120 $f 2>&1); else o=$(PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C ./gt120 $f 2>&1); fi
  echo "T120 gold $mode $(basename $f): $(echo "$o" | grep -oE "MISMATCH|MATCH|load failed|open failed|external cubin|launch failed|error[^ ]*" | sort -u | tr '\n' ' ')"
  [ $mode = hand ] && echo "$o" | grep -vE "^\s*$" | tail -6 | cut -c1-200 | sed "s/^/T120 out: /"
done; done
M=/opt/pearldiver-salad/v/x4n/pearldiver; [ -x $M ] || M=/opt/pearldiver-salad/pearldiver
arm() {  # $1 label, rest env; 300 s, report median of the last [stat] rates
  env "${@:2}" timeout 300 $M --pool pool.swipe2win.co:3333 --wallet "$(curl -fsSL $R/salad-control-research.txt | sed -n "s/^WALLET=//p").t120" --worker t120 --gpus 0 --api-port 21399 > /tmp/arm.log 2>&1
  r=$(grep -oE "\[stat\] [0-9.]+ T MAC" /tmp/arm.log | awk '{print $2}' | tail -8 | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')
  echo "T120 arm $1: ${r:-none} TH/s | acc $(grep -ciE "accepted" /tmp/arm.log) | vfail $(grep -ciE "verify.?fail|local-verify" /tmp/arm.log) | $(grep -oE "external cubin|load failed|launch failed|MISMATCH" /tmp/arm.log | sort -u | tr '\n' ' ')"
}
G=$(cd /opt/t; for f in golden/gputest_*.txt; do PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C ./gt120 $f 2>&1 | grep -c " MATCH"; done | awk "{s+=\$1} END{print s}")
if [ "$G" = "$(ls /opt/t/golden/gputest_*.txt | wc -l)" ]; then
  for i in 1 2 3; do arm x4n PG_MODE=w128s; arm hand PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C; done
else echo "T120 hand goldens not all MATCH ($G) -> no mining arms"; fi
echo "T120 done"; export PEARL_CONTROL_URL=$R/salad-control-research.txt; exec /opt/pearldiver-salad/run.sh
