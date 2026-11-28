#!/bin/bash
# Blackwell hand-loop test (pearl-t120-test group only): goldens for each candidate cubin, then paired mining A/B of the first all-MATCH one vs x4n.
echo "T120 start"; nvidia-smi --query-gpu=name,driver_version,clocks.max.sm --format=csv,noheader | sed 's/^/T120 gpu: /'
R=https://raw.githubusercontent.com/LookBehind/pearldiver/refs/heads/main
mkdir -p /opt/t && curl -fsSL $R/t120.tar.gz | tar xz -C /opt/t && curl -fsSL $R/pearldiver-salad-bw.tar.gz | tar xz -C /opt
cd /opt/t; WAL=$(curl -fsSL $R/salad-control-research.txt | sed -n "s/^WALLET=//p"); GOOD=""
# COREDUMP: PC + instruction of the first exception (cuda-gdb offline on the GPU core dump)
export DEBIAN_FRONTEND=noninteractive
curl -fsSL -o /tmp/k.deb https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2204/x86_64/cuda-keyring_1.1-1_all.deb && dpkg -i /tmp/k.deb >/dev/null && apt-get update -qq && apt-get install -y -qq --no-install-recommends cuda-gdb-12-8 >/dev/null 2>&1
GDB=$(ls /usr/local/cuda*/bin/cuda-gdb 2>/dev/null | head -1); echo "T120 cuda-gdb: ${GDB:-none}"
CUDA_ENABLE_COREDUMP_ON_EXCEPTION=1 CUDA_COREDUMP_FILE=/tmp/core.nvcudmp PG_MODE=w128h PG_CUBIN_FILE=/opt/t/hb2.cubin timeout 300 ./gt120 golden/gputest_n5.txt 2>&1 | grep -E "error|MATCH" | head -3 | sed "s/^/T120 cd: /"
ls -la /tmp/core.nvcudmp 2>&1 | sed "s/^/T120 cd: /"
if [ -n "$GDB" ] && [ -f /tmp/core.nvcudmp ]; then
  timeout 300 $GDB -batch -ex "target cudacore /tmp/core.nvcudmp" -ex "info cuda kernels" -ex "info cuda warps" -ex "p \$pc" -ex "p \$errorpc" -ex "x/6i \$pc-0x30" -ex "info cuda lanes" ./gt120 2>&1 | grep -vE "^\s*$" | head -60 | cut -c1-200 | sed "s/^/T120 gdb: /"
fi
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
