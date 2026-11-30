#!/bin/sh
echo "===== DATE/UPTIME ====="
date
uptime
echo "===== RELEASE FILES ====="
for f in /etc/webos-release /etc/os-release /etc/version /etc/modelinfo /etc/lg_version.txt /etc/starfish-release /etc/webos-version; do
  [ -f "$f" ] && { echo "--- $f"; cat "$f"; }
done
echo "--- device-tree model"
cat /proc/device-tree/model 2>/dev/null; echo
echo "===== NYX ====="
ls -la /var/run/nyx 2>/dev/null
echo "===== SYSTEMPROPERTY ====="
luna-send -n 1 -f luna://com.webos.service.tv.systemproperty/getSystemInfo '{"keys":["modelName","sdkVersion","firmwareVersion","boardType","country","serialNumber","deviceId","receiverType","platform"]}' 2>&1
echo "===== UPDATE INFO ====="
luna-send -n 1 -f luna://com.webos.service.update/getCurrentSWInformation '{}' 2>&1
echo "===== MEMINFO ====="
cat /proc/meminfo
free
echo "===== CPUINFO ====="
cat /proc/cpuinfo
echo "===== CPUFREQ ====="
for c in /sys/devices/system/cpu/cpu[0-9]; do
  echo "--- $c"
  cat "$c/cpufreq/scaling_governor" 2>/dev/null
  cat "$c/cpufreq/scaling_cur_freq" 2>/dev/null
  cat "$c/cpufreq/scaling_available_governors" 2>/dev/null
  cat "$c/cpufreq/scaling_available_frequencies" 2>/dev/null
done
echo "===== TOP ====="
top -b -n 1 2>&1
echo "===== PS ====="
ps w 2>&1
echo "===== RSS TOP ====="
for p in /proc/[0-9]*; do
  pid=${p#/proc/}
  [ -r "$p/status" ] || continue
  rss=$(awk '/VmRSS/{print $2}' "$p/status" 2>/dev/null)
  [ -n "$rss" ] && echo "$rss $pid $(cat "$p/comm" 2>/dev/null)"
done | sort -rn | head -50
echo "===== DF ====="
df -h
echo "===== APP DIRS ====="
echo "--- /usr/palm/applications"
ls -la /usr/palm/applications 2>/dev/null
echo "--- /media/cryptofs/apps/usr/palm/applications"
ls -la /media/cryptofs/apps/usr/palm/applications 2>/dev/null
echo "--- /media/developer/apps/usr/palm/applications"
ls -la /media/developer/apps/usr/palm/applications 2>/dev/null
echo "===== SERVICE DIRS ====="
echo "--- /usr/palm/services"
ls -la /usr/palm/services 2>/dev/null
echo "--- /media/cryptofs/apps/usr/palm/services"
ls -la /media/cryptofs/apps/usr/palm/services 2>/dev/null
echo "--- /media/developer/apps/usr/palm/services"
ls -la /media/developer/apps/usr/palm/services 2>/dev/null
echo "===== APP SIZES (KB) ====="
echo "--- system apps"
du -sk /usr/palm/applications/* 2>/dev/null | sort -rn | head -80
echo "--- downloaded apps"
du -sk /media/cryptofs/apps/usr/palm/applications/* 2>/dev/null | sort -rn | head -80
echo "--- developer apps"
du -sk /media/developer/apps/usr/palm/applications/* 2>/dev/null | sort -rn | head -80
echo "===== STORAGE BREAKDOWN (KB) ====="
echo "--- /var"
du -sk /var/* 2>/dev/null | sort -rn | head -40
echo "--- /var/log"
du -sk /var/log/* 2>/dev/null | sort -rn | head -30
echo "--- /mnt/lg/cache"
du -sk /mnt/lg/cache/* 2>/dev/null | sort -rn
echo "--- /mnt/lg/cmn_data"
du -sk /mnt/lg/cmn_data/* 2>/dev/null | sort -rn | head -40
echo "--- /home"
du -sk /home/* 2>/dev/null | sort -rn | head -30
echo "--- /media"
du -sk /media/* 2>/dev/null | sort -rn | head -30
echo "--- /mnt/lg/appstore"
du -sk /mnt/lg/appstore/* 2>/dev/null | sort -rn | head -30
echo "===== LOGS ====="
ls -la /var/log 2>/dev/null
find /var/log -type f 2>/dev/null | head -50
echo "===== CORE/DUMPS ====="
find / -xdev -name 'core' -o -name 'core.*' -o -name '*.dmp' 2>/dev/null | head -30
echo "===== SYSTEMD RUNNING ====="
systemctl list-units --type=service --state=running 2>&1 | head -120
echo "===== SYSTEMD ENABLED ====="
systemctl list-unit-files --state=enabled 2>&1 | head -120
echo "===== INITD ====="
ls -la /etc/init.d 2>/dev/null
echo "===== MODULES ====="
lsmod 2>/dev/null
echo "===== ZRAM ====="
ls -la /dev/zram* 2>/dev/null
cat /sys/block/zram0/disksize 2>/dev/null
cat /sys/block/zram0/num_reads 2>/dev/null
cat /sys/block/zram0/num_writes 2>/dev/null
cat /sys/block/zram0/mem_used_total 2>/dev/null
echo "===== CRON ====="
crontab -l 2>&1
ls -la /etc/cron* 2>/dev/null
echo "===== LUNA APPS ====="
luna-send -n 1 -f luna://com.webos.applicationManager/listApps '{}' 2>&1
echo "===== LUNA RECENT ====="
luna-send -n 1 -f luna://com.webos.applicationManager/getRecentApps '{}' 2>&1
echo "===== LUNA LOAD STATUS ====="
luna-send -n 1 -f luna://com.webos.applicationManager/getAppLoadStatus '{}' 2>&1
echo "===== LUNA FOREGROUND ====="
luna-send -n 1 -f luna://com.webos.applicationManager/getForegroundAppInfo '{}' 2>&1
echo "===== LUNA BUS SERVICES ====="
luna-send -n 1 -f luna://com.webos.service.bus/listServices '{}' 2>&1
echo "===== LUNA INTROSPECT APPINSTALL ====="
luna-send -n 1 -f luna://com.webos.appInstallService/listApps '{}' 2>&1
echo "===== MOUNT ====="
cat /proc/mounts
echo "===== DONE ====="
