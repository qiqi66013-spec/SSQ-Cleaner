#!/system/bin/sh
# SSQ清理 卸载自清理：不留任何数据、热修备份与临时文件
export PATH="/data/adb/ksu/bin:/data/adb/magisk:/system/bin:/system/xbin:$PATH"

MODDIR=${SSQ_CLEANER_MODDIR:-${0%/uninstall.sh}}
DATA=/data/adb/ssq_cleaner

# 本模块数据目录（设置、扫描缓存、任务状态、热修状态与热修备份）
rm -rf "$DATA" 2>/dev/null

# 本模块在 /data/local/tmp 可能留下的临时文件
rm -rf /data/local/tmp/.ssq_cleaner* /data/local/tmp/ssq_cleaner* 2>/dev/null

# 本模块目录内可能的临时文件
rm -f "$MODDIR"/.update* "$MODDIR"/*.new.* 2>/dev/null

# 不创建任何外部存储、常驻服务或开机脚本，卸载即彻底干净
exit 0
