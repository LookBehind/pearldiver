#!/bin/bash
# Blackwell hand-loop test (pearl-t120-test group only): goldens of the sm_120 hand loop vs x4n, then paired mining A/B.
echo "T120 start"; nvidia-smi --query-gpu=name,driver_version,clocks.max.sm --format=csv,noheader | sed 's/^/T120 gpu: /'
R=https://raw.githubusercontent.com/LookBehind/pearldiver/refs/heads/main
mkdir -p /opt/t && curl -fsSL $R/t120.tar.gz | tar xz -C /opt/t && curl -fsSL $R/pearldiver-salad-bw.tar.gz | tar xz -C /opt
cd /opt/t; C=${T120_CUBIN:-hb2.cubin}
for b in /opt/t/bs*.cubin; do for f in golden/gputest_128x384x2048_c0.txt golden/gputest_n5.txt; do
  echo "T120 bisect $(basename $b) $(basename $f): $(PG_MODE=w128h PG_CUBIN_FILE=$b ./gt120 $f 2>&1 | grep -oE "illegal [a-z ]+|MISMATCH|MATCH" | sort -u | tr '\n' ' ')"; done; done
# SANITIZER: PC of the faulting instruction
export DEBIAN_FRONTEND=noninteractive
curl -fsSL -o /tmp/k.deb https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2204/x86_64/cuda-keyring_1.1-1_all.deb && dpkg -i /tmp/k.deb >/dev/null && apt-get update -qq && apt-get install -y -qq --no-install-recommends cuda-sanitizer-12-8 >/dev/null 2>&1
CS=$(ls /usr/local/cuda*/compute-sanitizer/compute-sanitizer /usr/local/cuda*/bin/compute-sanitizer 2>/dev/null | head -1); echo "T120 sanitizer: ${CS:-none}"
if [ -n "$CS" ]; then for tool in memcheck; do
  PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C timeout 300 $CS --tool $tool --show-backtrace device --print-limit 8 ./gt120 golden/gputest_n5.txt 2>&1 | grep -vE "^\s*$" | grep -E "=====|MATCH" | head -30 | cut -c1-200 | sed "s/^/T120 san: /"
done; fi
# DIAG: transcript words of the hand loop vs the CUDA reference of the same algorithm (w128x), per (cta, warp, lane, word)
for f in golden/gputest_n5.txt; do
  PG_MODE=w128x PG_DBGMSG=/tmp/r.bin ./gt120 $f > /tmp/r.txt 2>&1; PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C PG_DBGMSG=/tmp/h.bin ./gt120 $f > /tmp/h.txt 2>&1
  grep -v "^  missing" /tmp/h.txt | head -12 | cut -c1-220 | sed "s/^/T120 hout: /"
  echo "T120 diag ref: $(grep -oE "MISMATCH|MATCH" /tmp/r.txt | head -1) size $(stat -c %s /tmp/r.bin 2>/dev/null) | hand size $(stat -c %s /tmp/h.bin 2>/dev/null)"
  cmp -l /tmp/r.bin /tmp/h.bin 2>/dev/null | awk '{w=int(($1-1)/4); if (w!=lw) {lw=w; th=int(w/400); i=w%400; if (i>=16) next; b=int(th/256); t=th%256; n++; cb[b]++; cw[int(t/32)]++; cl[t%32]++; ci[i]++}} END{
    printf "T120 diag words differing: %d\n", n; s=""; for (k in cb) s=s" cta"k":"cb[k]; print "T120 diag by cta:" s
    s=""; for (k=0;k<8;k++) s=s" "k":"(cw[k]+0); print "T120 diag by warp:" s
    s=""; for (k=0;k<32;k++) s=s" "k":"(cl[k]+0); print "T120 diag by lane:" s
    s=""; for (k=0;k<16;k++) s=s" "k":"(ci[k]+0); print "T120 diag by word:" s}'
done
for mode in ref hand; do for f in golden/gputest_*.txt; do
  if [ $mode = ref ]; then o=$(PG_MODE=w128s ./gt120 $f 2>&1); else o=$(PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C ./gt120 $f 2>&1); fi
  echo "T120 gold $mode $(basename $f): $(echo "$o" | grep -oE "MISMATCH|MATCH|load failed|open failed|external cubin|launch failed|error[^ ]*" | sort -u | tr '\n' ' ')"
  [ $mode = hand ] && echo "$o" | grep -vE "^\s*$" | tail -6 | cut -c1-200 | sed "s/^/T120 out: /"
done; done
M=/opt/pearldiver-salad/v/x4n/pearldiver; [ -x $M ] || M=/opt/pearldiver-salad/pearldiver
arm() {  # $1 label, rest env; 300 s, report median of the last [stat] rates
  env "${@:2}" timeout 300 $M --pool pool.swipe2win.co:3333 --wallet "$(curl -fsSL $R/salad-control-research.txt | sed -n "s/^WALLET=//p")" --worker t120 --gpus 0 --api-port 21399 > /tmp/arm.log 2>&1
  r=$(grep -oE "\[stat\] [0-9.]+ T MAC" /tmp/arm.log | awk '{print $2}' | tail -8 | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')
  echo "T120 arm $1: ${r:-none} TH/s | acc $(grep -ciE "accepted" /tmp/arm.log) | vfail $(grep -ciE "verify.?fail|local-verify" /tmp/arm.log) | $(grep -oE "external cubin|load failed|launch failed|MISMATCH" /tmp/arm.log | sort -u | tr '\n' ' ')"
}
G=$(cd /opt/t; for f in golden/gputest_*.txt; do PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C ./gt120 $f 2>&1 | grep -c " MATCH"; done | awk "{s+=\$1} END{print s}")
if [ "$G" = "$(ls /opt/t/golden/gputest_*.txt | wc -l)" ]; then
  for i in 1 2 3; do arm x4n PG_MODE=w128s; arm hand PG_MODE=w128h PG_CUBIN_FILE=/opt/t/$C; done
else echo "T120 hand goldens not all MATCH ($G) -> no mining arms"; fi
echo "T120 done"; export PEARL_CONTROL_URL=$R/salad-control-research.txt; exec /opt/pearldiver-salad/run.sh
