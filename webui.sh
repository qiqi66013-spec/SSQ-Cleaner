#!/system/bin/sh
# SSQ清理 v2.0 WebUI 后端：按需执行，无开机脚本、无常驻进程
export PATH="/data/adb/ksu/bin:/data/adb/magisk:/system/bin:/system/xbin:$PATH"

BB=""
for _b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox; do
  [ -x "$_b" ] && { BB="$_b"; break; }
done
if [ -z "$BB" ]; then command -v busybox >/dev/null 2>&1 && BB="busybox"; fi
bb() { if [ -n "$BB" ]; then "$BB" "$@"; else "$@"; fi; }

MODDIR=${SSQ_CLEANER_MODDIR:-$(cd "$(dirname "$0")" 2>/dev/null && pwd)}
if [ -z "$MODDIR" ] || [ ! -f "$MODDIR/module.prop" ]; then
  MODDIR=${0%/webui.sh}
fi
DATA=${SSQ_CLEANER_DATA:-/data/adb/ssq_cleaner}
case "$DATA" in /*) ;; *) DATA="$(pwd)/$DATA" ;; esac
mkdir -p "$DATA" 2>/dev/null
chmod 700 "$DATA" 2>/dev/null

MODULE_ID=ssq_cleaner

# v2.0：清掉旧版本遗留的无效数据文件（文件清理缓存 / 旧开关）
if [ ! -f "$DATA/.v2" ]; then
  rm -f "$DATA/files.out" "$DATA/file_req.txt" "$DATA/opt_showSys" "$DATA/scan.out" "$DATA/task.out" "$DATA/task.kv" 2>/dev/null
  : > "$DATA/.v2" 2>/dev/null
fi

prop_val() {
  [ -f "$MODDIR/module.prop" ] || return 0
  awk -v k="$1" 'index($0, k"=") == 1 { print substr($0, length(k) + 2); exit }' "$MODDIR/module.prop" 2>/dev/null
}
CURRENT_VER=$(prop_val version)
[ -n "$CURRENT_VER" ] || CURRENT_VER="2.0"

TEST_MODE=0
if [ -n "$SSQ_TEST_ROOT" ]; then
  TEST_MODE=1
  CE_ROOT="$SSQ_TEST_ROOT/ce"
  DE_ROOT="$SSQ_TEST_ROOT/de"
  EXT_ROOT="$SSQ_TEST_ROOT/ext"
  ADB_ROOT="$SSQ_TEST_ROOT/adb"
  APP_ROOT="$SSQ_TEST_ROOT/app"
  LL_ROOT="$SSQ_TEST_ROOT/data"
else
  CE_ROOT=""
  for _d in /data_mirror/data_ce/null/0 /data/user/0 /data/data; do
    [ -d "$_d" ] && { CE_ROOT="$_d"; break; }
  done
  DE_ROOT=""
  for _d in /data_mirror/data_de/null/0 /data/user_de/0 /data/data; do
    [ -d "$_d" ] && { DE_ROOT="$_d"; break; }
  done
  EXT_ROOT=/storage/emulated/0
  [ -d "$EXT_ROOT" ] || EXT_ROOT=/data/media/0
  ADB_ROOT=/data/adb
  APP_ROOT=/data/app
  LL_ROOT=/data
fi
EXT_DATA="$EXT_ROOT/Android/data"
EXT_OBB="$EXT_ROOT/Android/obb"
EXT_MEDIA="$EXT_ROOT/Android/media"

trap 'rm -f "$DATA"/.installed.$$ "$DATA"/.targets.$$ "$DATA"/.res.$$ "$DATA"/.respath.$$ "$DATA"/.resdu.$$ "$DATA"/.sys.$$ "$DATA"/.mods.$$ "$DATA"/.apkl.$$ "$DATA"/.emp.$$ "$DATA"/.hfman.$$ "$DATA"/.hotfix.zip "$DATA"/.hfman.$$ "$DATA"/.aw.$$ 2>/dev/null' 0

valid_pkg() {
  case "$1" in
    ''|.*|*.|*..*|*[!A-Za-z0-9._]*) return 1 ;;
    [A-Za-z]*.*) return 0 ;;
    *) return 1 ;;
  esac
}

# ===== 容量统计：尽量单次 du 批量算，避免成百上千次 fork =====
kb_of() {
  [ $# -gt 0 ] || { echo 0; return 0; }
  bb du -sk "$@" 2>/dev/null | bb awk '{ s += $1 } END { print s + 0 }'
}
dir_kb() { kb_of "$1"; }

build_installed() {
  INST_FILE="$DATA/.installed.$$"
  INSTALL_FAILED=0
  if [ -n "$SSQ_TEST_INSTALLED" ]; then
    for _p in $SSQ_TEST_INSTALLED; do echo "$_p"; done | bb sort -u > "$INST_FILE"
  else
    pm list packages 2>/dev/null | sed 's/^package://' | bb sort -u > "$INST_FILE"
    # 安全锁：pm 异常（空列表或缺少核心包 android）时禁止任何残留判定与清理
    if [ ! -s "$INST_FILE" ] || ! grep -Fxq "android" "$INST_FILE"; then
      INSTALL_FAILED=1
    fi
  fi
}
is_installed() { [ -f "$INST_FILE" ] && grep -Fxq "$1" "$INST_FILE"; }

aw_dirs() {
  _awb="$CE_ROOT/$1/app_webview/Default"
  printf '%s\n' "$_awb/Cache" "$_awb/Code Cache" "$_awb/GPUCache" \
    "$_awb/DawnCache" "$_awb/DawnGraphiteCache" "$_awb/DawnWebGPUCache" \
    "$_awb/HTTP Cache" "$_awb/Media Cache"
}
log_dirs() {
  _p=$1
  printf '%s\n' \
    "$CE_ROOT/$_p/log" "$CE_ROOT/$_p/logs" "$CE_ROOT/$_p/xlog" \
    "$CE_ROOT/$_p/files/log" "$CE_ROOT/$_p/files/logs" "$CE_ROOT/$_p/files/xlog" \
    "$EXT_DATA/$_p/log" "$EXT_DATA/$_p/logs" "$EXT_DATA/$_p/xlog" \
    "$EXT_DATA/$_p/files/log" "$EXT_DATA/$_p/files/logs" "$EXT_DATA/$_p/files/xlog"
}
thumb_dirs() {
  _p=$1
  printf '%s\n' \
    "$CE_ROOT/$_p/files/thumbnails" "$CE_ROOT/$_p/files/thumbnail" \
    "$CE_ROOT/$_p/files/.thumbnails" "$CE_ROOT/$_p/files/thumbs" \
    "$DE_ROOT/$_p/files/thumbnails"
}

# ===== 深度瘦身：应用扩展缓存 / 终端 rootfs 缓存 / Android/data 外部缓存 =====
app_extra_dirs() {
  _p=$1
  for _d in \
    "$CE_ROOT/$_p/files/offlineX" "$CE_ROOT/$_p/files/plugins" \
    "$CE_ROOT/$_p/files/luckycat_gecko_root_dir" "$CE_ROOT/$_p/files/bdp" \
    "$CE_ROOT/$_p/files/StarkContainer" "$CE_ROOT/$_p/files/Pitaya" \
    "$CE_ROOT/$_p/files/minigame" "$CE_ROOT/$_p/files/ZRes" \
    "$CE_ROOT/$_p/files/qzonepic" "$CE_ROOT/$_p/files/emoji" \
    "$CE_ROOT/$_p/tinker" "$CE_ROOT/$_p/app_xweb_data"; do
    [ -d "$_d" ] && printf '%s\n' "$_d"
  done
  for _d in "$CE_ROOT/$_p"/files/webview_bytedance* "$CE_ROOT/$_p"/files/app_webviewbytedance*; do
    [ -d "$_d" ] && printf '%s\n' "$_d"
  done
  for _d in "$CE_ROOT/$_p"/app_*; do
    [ -d "$_d" ] || continue
    case "${_d##*/}" in
      app_plugins*|app_plugin_info|app_installed_plugin|app_mod_resource|app_webview*|app_tbs*|app_xwalk*|app_reactnative*|app_reactISV|app_reactpreload|app_textures*|app_theme_*|app_ai_*|app_libs|app_local_libs|app_native_libs|app_lib|app_dynamicSoLoader|app_sodler|app_qigsaw|app_unet_ng|app_u4sdk|app_adnet|app_noah-plugin|app_ucmsdk|app_meco_64|app_meco_textures|app_meco_webview_meco|app_files_tbl_64|app_stagger_resource|app_tangram_files|app_png_resource|app_h5|app_h5container|app_xwalkplugin|app_x5webview_tool|app_luaview|app_liteav|app_tribe|app_drb|app_extracted_dongCore|app_bilitf|app_lcore_music|app_flutter|app_ttlive_effect_model|app_w)
        printf '%s\n' "$_d" ;;
    esac
  done
}
proot_cache_dirs() {
  for _r in "$ADB_ROOT"/MelonCode/linux/*/rootfs "$CE_ROOT"/*/files/runtime/rootfs; do
    [ -d "$_r" ] || continue
    for _d in "$_r/tmp" "$_r/var/cache" "$_r/root/.cache" "$_r/root/.npm" "$_r/root/.bun" "$_r/root/.gradle/caches"; do
      [ -d "$_d" ] && printf '%s\n' "$_d"
    done
  done
}
anddata_cache_dirs() {
  for _d in "$EXT_DATA"/*/cache "$EXT_DATA"/*/files/cache; do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    printf '%s\n' "$_d"
  done
}

# 单应用扫描：一次 du 分类汇总出 5 项大小
app_measure() {
  _p=$1
  A_CACHE=0; A_EXT=0; A_WEB=0; A_THUMB=0; A_LOG=0; A_EXTRA=0
  set --
  _seen="|"
  for _d in \
    "$CE_ROOT/$_p/cache" "$CE_ROOT/$_p/code_cache" "$DE_ROOT/$_p/cache" \
    "$CE_ROOT/$_p/app_webview/Default/Cache" "$CE_ROOT/$_p/app_webview/Default/Code Cache" \
    "$CE_ROOT/$_p/app_webview/Default/GPUCache" "$CE_ROOT/$_p/app_webview/Default/DawnCache" \
    "$CE_ROOT/$_p/app_webview/Default/DawnGraphiteCache" "$CE_ROOT/$_p/app_webview/Default/DawnWebGPUCache" \
    "$CE_ROOT/$_p/app_webview/Default/HTTP Cache" "$CE_ROOT/$_p/app_webview/Default/Media Cache" \
    "$EXT_DATA/$_p/cache"; do
    [ -d "$_d" ] || continue
    case "$_seen" in *"|$_d|"*) continue ;; esac
    _seen="$_seen$_d|"
    set -- "$@" "$_d"
  done
  for _d in $(log_dirs "$_p") $(thumb_dirs "$_p"); do
    [ -d "$_d" ] || continue
    case "$_seen" in *"|$_d|"*) continue ;; esac
    _seen="$_seen$_d|"
    set -- "$@" "$_d"
  done
  for _base in "$CE_ROOT/$_p" "$CE_ROOT/$_p/files" "$EXT_DATA/$_p" "$EXT_DATA/$_p/files"; do
    [ -d "$_base" ] || continue
    for _f in "$_base"/*.log "$_base"/*.log.[0-9]* "$_base"/*.tmp "$_base"/*.temp; do
      [ -f "$_f" ] && set -- "$@" "$_f"
    done
  done
  while IFS= read -r _d; do
    [ -n "$_d" ] && set -- "$@" "$_d"
  done <<EOF
$(app_extra_dirs "$_p")
EOF
  [ $# -gt 0 ] || return 0
  _out=$(bb du -sk "$@" 2>/dev/null | bb awk -v ext="$EXT_DATA/" '
    {
      n = $1 + 0
      sub(/^[0-9]+[ \t]+/, "")
      p = $0
      if (index(p, "/app_webview/") > 0) w += n
      else if (p ~ /\/thumbnails$|\/thumbnail$|\/\.thumbnails$|\/thumbs$/) t += n
      else if (p ~ /\/(log|logs|xlog)$/) l += n
      else if (p ~ /\.(log|tmp|temp)$/ || p ~ /\.log\.[0-9]+$/) l += n
      else if (index(p, ext) == 1) e += n
      else if (p ~ /\/cache$/ || p ~ /\/code_cache$/) c += n
      else x += n
    }
    END { printf "%d %d %d %d %d %d", c + 0, e + 0, w + 0, t + 0, l + 0, x + 0 }')
  set -- $_out
  A_CACHE=${1:-0}; A_EXT=${2:-0}; A_WEB=${3:-0}; A_THUMB=${4:-0}; A_LOG=${5:-0}; A_EXTRA=${6:-0}
}

collect_clean_dirs() {
  _p=$1; _ext=$2; _logs=$3; _out=$4
  : > "$_out"
  for _d in "$CE_ROOT/$_p/cache" "$CE_ROOT/$_p/code_cache" "$DE_ROOT/$_p/cache"; do
    [ -d "$_d" ] && printf '%s\n' "$_d" >> "$_out"
  done
  aw_dirs "$_p" | while IFS= read -r _d; do
    [ -d "$_d" ] && printf '%s\n' "$_d" >> "$_out"
  done
  if [ "$_ext" = 1 ]; then
    [ -d "$EXT_DATA/$_p/cache" ] && printf '%s\n' "$EXT_DATA/$_p/cache" >> "$_out"
  fi
  if [ "$_logs" = 1 ]; then
    log_dirs "$_p" | while IFS= read -r _d; do
      [ -d "$_d" ] && printf '%s\n' "$_d" >> "$_out"
    done
    thumb_dirs "$_p" | while IFS= read -r _d; do
      [ -d "$_d" ] && printf '%s\n' "$_d" >> "$_out"
    done
  fi
  app_extra_dirs "$_p" | while IFS= read -r _d; do printf '%s\n' "$_d" >> "$_out"; done
}
file_list_kb() {
  _flb="$1"
  set --
  while IFS= read -r _d; do
    [ -d "$_d" ] && set -- "$@" "$_d"
  done < "$_flb"
  kb_of "$@"
}
log_files_kb() {
  _p=$1
  set --
  for _base in "$CE_ROOT/$_p" "$CE_ROOT/$_p/files" "$EXT_DATA/$_p" "$EXT_DATA/$_p/files"; do
    [ -d "$_base" ] || continue
    for _f in "$_base"/*.log "$_base"/*.log.[0-9]* "$_base"/*.tmp "$_base"/*.temp; do
      [ -f "$_f" ] && set -- "$@" "$_f"
    done
  done
  kb_of "$@"
}
remove_log_files() {
  _p=$1
  for _base in "$CE_ROOT/$_p" "$CE_ROOT/$_p/files" "$EXT_DATA/$_p" "$EXT_DATA/$_p/files"; do
    [ -d "$_base" ] || continue
    for _pat in '*.log' '*.log.[0-9]*' '*.tmp' '*.temp'; do
      for _f in "$_base"/$_pat; do
        [ -f "$_f" ] && rm -f "$_f" 2>/dev/null
      done
    done
  done
}

clean_app_impl() {
  _p=$1; _ext=$2; _logs=$3; _stop=$4; _dry=$5
  CLEAN_FREED=0; CLEAN_ERR=""
  valid_pkg "$_p" || { CLEAN_ERR="无效包名"; return 1; }
  [ -f "$INST_FILE" ] || build_installed
  [ "$INSTALL_FAILED" = 1 ] && { CLEAN_ERR="读取应用列表失败，已中止"; return 1; }
  is_installed "$_p" || { CLEAN_ERR="应用未安装"; return 1; }
  if [ "$_stop" = 1 ] && [ "$_dry" != 1 ] && [ "$TEST_MODE" = 0 ]; then
    am force-stop --user 0 "$_p" >/dev/null 2>&1
  fi
  _list="$DATA/.targets.$$"
  collect_clean_dirs "$_p" "$_ext" "$_logs" "$_list"
  _before=$(file_list_kb "$_list")
  if [ "$_logs" = 1 ]; then
    _lfb=$(log_files_kb "$_p")
    _before=$((_before + _lfb))
  fi
  if [ "$_dry" = 1 ]; then
    rm -f "$_list" 2>/dev/null
    CLEAN_FREED=$_before
    return 0
  fi
  while IFS= read -r _d; do
    [ -d "$_d" ] || continue
    rm -rf "$_d"/* "$_d"/.[!.]* "$_d"/..?* 2>/dev/null
  done < "$_list"
  [ "$_logs" = 1 ] && remove_log_files "$_p"
  _after=$(file_list_kb "$_list")
  if [ "$_logs" = 1 ]; then
    _lfa=$(log_files_kb "$_p")
    _after=$((_after + _lfa))
  fi
  rm -f "$_list" 2>/dev/null
  _diff=$((_before - _after))
  [ "$_diff" -lt 0 ] && _diff=0
  CLEAN_FREED=$_diff
  return 0
}

cmd_clean_app() {
  _p=""; _ext=1; _logs=1; _stop=1; _dry=0
  for _a in "$@"; do
    case "$_a" in
      ext=*) _ext=${_a#ext=} ;;
      logs=*) _logs=${_a#logs=} ;;
      stop=*) _stop=${_a#stop=} ;;
      dry=*) _dry=${_a#dry=} ;;
      *) [ -z "$_p" ] && _p=$_a ;;
    esac
  done
  if ! clean_app_impl "$_p" "$_ext" "$_logs" "$_stop" "$_dry"; then
    echo ok=0; echo "err=$CLEAN_ERR"; return
  fi
  echo ok=1
  echo "freed=$CLEAN_FREED"
  echo kept=1
  [ "$_dry" = 1 ] && echo dry=1
}

orphan_pkgs() {
  [ -f "$INST_FILE" ] || build_installed
  [ "$INSTALL_FAILED" = 1 ] && return 0
  _cand="$DATA/.cand.$$"
  : > "$_cand"
  for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA" "$EXT_ROOT"; do
    [ -d "$_root" ] || continue
    for _d in "$_root"/*; do
      [ -d "$_d" ] || continue
      _n=${_d##*/}
      valid_pkg "$_n" || continue
      echo "$_n" >> "$_cand"
    done
  done
  for _d in "$APP_ROOT"/*/*; do
    [ -d "$_d" ] || continue
    _n=${_d##*/}
    _p=${_n%%-*}
    valid_pkg "$_p" || continue
    echo "$_p" >> "$_cand"
  done
  if [ -s "$_cand" ]; then
    bb sort -u "$_cand" > "$_cand.s" 2>/dev/null
    bb awk 'NR==FNR { inst[$0]=1; next } !($0 in inst) { print }' "$INST_FILE" "$_cand.s" 2>/dev/null
  fi
  rm -f "$_cand" "$_cand.s" 2>/dev/null
}

cmd_list_residual() {
  build_installed
  [ "$INSTALL_FAILED" = 1 ] && return 0
  _tmp="$DATA/.res.$$"; _paths="$DATA/.respath.$$"; _du="$DATA/.resdu.$$"
  : > "$_tmp"; : > "$_paths"
  _orphans=$(orphan_pkgs | tr '\n' ' ')
  for _p in $_orphans; do
    for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA" "$EXT_ROOT"; do
      _path="$_root/$_p"
      [ -d "$_path" ] || continue
      case "$_seenp" in *"|$_path|"*) continue ;; esac
      _seenp="$_seenp|$_path|"
      printf '%s\t%s\n' "$_p" "$_path" >> "$_tmp"
      printf '%s\000' "$_path" >> "$_paths"
    done
  done
  for _d in "$APP_ROOT"/*/*; do
    [ -d "$_d" ] || continue
    _n=${_d##*/}; _p=${_n%%-*}
    valid_pkg "$_p" || continue
    case " $_orphans " in *" $_p "*) ;; *) continue ;; esac
    printf '%s\t%s\n' "$_p" "$_d" >> "$_tmp"
    printf '%s\000' "$_d" >> "$_paths"
  done
  if [ -s "$_paths" ]; then
    if [ -n "$BB" ]; then
      bb xargs -0 -r "$BB" du -sk < "$_paths" > "$_du" 2>/dev/null
    else
      xargs -0 -r du -sk < "$_paths" > "$_du" 2>/dev/null
    fi
    bb awk -F '\t' '
      FNR == NR { pkg[$2] = $1; next }
      {
        kb = $1 + 0
        path = $0
        sub(/^[0-9]+[ \t]+/, "", path)
        p = pkg[path]
        if (p == "") next
        sum[p] += kb
        paths[p] = (paths[p] == "" ? path : paths[p] ";" path)
        if (!(p in seen)) { seen[p] = 1; order[++n] = p }
      }
      END {
        for (i = 1; i <= n; i++) {
          p = order[i]
          printf "residue|%s|%d|%s\n", p, sum[p], paths[p]
        }
      }
    ' "$_tmp" "$_du" | bb sort -t'|' -k3,3 -rn
  fi
  rm -f "$_tmp" "$_paths" "$_du" 2>/dev/null
}

clean_residual_impl() {
  _arg=$1
  RES_FREED=0; RES_COUNT=0
  build_installed
  [ "$INSTALL_FAILED" = 1 ] && return 0
  if [ "$_arg" = "all" ]; then
    _pkgs=$(orphan_pkgs)
  else
    _pkgs=$(printf '%s' "$_arg" | tr ',' ' ')
  fi
  for _p in $_pkgs; do
    valid_pkg "$_p" || continue
    is_installed "$_p" && continue
    _p_freed=0; _any=0; _seen=""
    for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA" "$EXT_ROOT"; do
      _path="$_root/$_p"
      case "|$_seen|" in *"|$_path|"*) continue ;; esac
      [ -e "$_path" ] || continue
      _k1=$(dir_kb "$_path")
      rm -rf "$_path" 2>/dev/null
      _k2=0; [ -e "$_path" ] && _k2=$(dir_kb "$_path")
      _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
      _p_freed=$((_p_freed + _diff)); _any=1; _seen="$_seen|$_path"
    done
    if [ -d "$APP_ROOT" ]; then
      for _d in "$APP_ROOT"/*/"$_p"-*; do
        [ -d "$_d" ] || continue
        _b=${_d##*/}
        [ "${_b%%-*}" = "$_p" ] || continue
        _k1=$(dir_kb "$_d")
        rm -rf "$_d" 2>/dev/null
        rmdir "${_d%/*}" 2>/dev/null
        _k2=0; [ -e "$_d" ] && _k2=$(dir_kb "$_d")
        _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
        _p_freed=$((_p_freed + _diff)); _any=1
      done
    fi
    if [ "$_any" = 1 ]; then
      RES_COUNT=$((RES_COUNT + 1))
      RES_FREED=$((RES_FREED + _p_freed))
    fi
  done
}

cmd_clean_residual() {
  _arg=${1:-}
  [ -n "$_arg" ] || { echo ok=0; echo "err=缺少清理目标"; return; }
  build_installed
  if [ "$INSTALL_FAILED" = 1 ]; then echo ok=0; echo "err=读取应用列表失败，已中止清理"; return; fi
  clean_residual_impl "$_arg"
  echo ok=1
  echo "freed=$RES_FREED"
  echo "cleaned=$RES_COUNT"
}

# ===== 模块垃圾：只清理 /data/adb/modules 下缺 module.prop 的损坏目录 =====
# 绝不扫描/删除 /data/adb 下其他目录（其他模块的数据目录一律不碰）
is_reserved_modname() {
  case "$1" in
    ''|.*|*..*|ksu|magisk|modules|modules_update|post-fs-data.d|service.d|lspd|riru|zygisksu|zygisk_lsposed|ssq_cleaner) return 0 ;;
    *[!A-Za-z0-9._-]*) return 0 ;;
  esac
  return 1
}
cmd_list_modules() {
  for _d in "$ADB_ROOT/modules"/*; do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    _id=${_d##*/}
    [ -f "$_d/remove" ] && continue
    [ -f "$_d/module.prop" ] && continue
    echo "mysys|broken|$_id|$(dir_kb "$_d")"
  done
  cmd_list_legacy
  cmd_list_disabled
}
# 已停用且仍占用 >=100MB 的应用（仅手动确认清空数据）
cmd_list_disabled() {
  if [ "$TEST_MODE" = 1 ]; then
    _dlist="$SSQ_TEST_DISABLED"
  else
    _dlist=$(pm list packages -d 2>/dev/null | sed 's/^package://')
  fi
  _min=102400
  [ "$TEST_MODE" = 1 ] && _min=64
  for _p in $_dlist; do
    valid_pkg "$_p" || continue
    _k=0
    for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA" "$EXT_ROOT"; do
      [ -d "$_root/$_p" ] && _k=$((_k + $(dir_kb "$_root/$_p")))
    done
    [ "$_k" -ge "$_min" ] || continue
    echo "disabled|$_p|$_k"
  done
}
cmd_clean_disabled() {
  _p=${1:-}
  valid_pkg "$_p" || { echo ok=0; echo "err=无效包名"; return; }
  if [ "$TEST_MODE" = 1 ]; then
    case " ${SSQ_TEST_DISABLED:-} " in *" $_p "*) ;; *) echo ok=0; echo "err=应用未停用"; return ;; esac
  else
    pm list packages -d 2>/dev/null | sed 's/^package://' | grep -Fxq "$_p" || { echo ok=0; echo "err=应用未停用"; return; }
  fi
  _k1=0
  for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA" "$EXT_ROOT"; do
    [ -d "$_root/$_p" ] && _k1=$((_k1 + $(dir_kb "$_root/$_p")))
  done
  for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA" "$EXT_ROOT"; do
    [ -d "$_root/$_p" ] && rm -rf "$_root/$_p" 2>/dev/null
  done
  _k2=0
  for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA" "$EXT_ROOT"; do
    [ -d "$_root/$_p" ] && _k2=$((_k2 + $(dir_kb "$_root/$_p")))
  done
  _d=$((_k1 - _k2)); [ "$_d" -lt 0 ] && _d=0
  echo ok=1
  echo "freed=$_d"
}
# /data/adb 下没有对应已安装模块、也未被任何模块脚本引用的旧数据目录（仅手动确认清理）
cmd_list_legacy() {
  [ -d "$ADB_ROOT" ] || return 0
  _refs="$DATA/.refs.$"
  { cat "$ADB_ROOT"/modules/*/*.sh "$ADB_ROOT"/modules/*/*/*.sh "$ADB_ROOT"/service.d/*.sh "$ADB_ROOT"/post-fs-data.d/*.sh 2>/dev/null; } \
    | grep -o "/data/adb/[A-Za-z0-9._-][A-Za-z0-9._-]*" 2>/dev/null | sed 's#^/data/adb/##' | bb sort -u > "$_refs"
  for _d in "$ADB_ROOT"/*; do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    _n=${_d##*/}
    case "$_n" in MelonCode|modules|modules_update|service.d|post-fs-data.d|ksu|magisk|lspd|mazoku|riru|zygisksu|ssq_cleaner) continue ;; esac
    is_reserved_modname "$_n" && continue
    [ -e "$ADB_ROOT/modules/$_n" ] && continue
    grep -Fxq "$_n" "$_refs" 2>/dev/null && continue
    _k=$(dir_kb "$_d")
    [ "$_k" -ge 64 ] || continue
    echo "legacy|$_n|$_k"
  done
  rm -f "$_refs" 2>/dev/null
}
clean_module_junk_impl() {
  MODJ_FREED=0; MODJ_COUNT=0
  for _d in "$ADB_ROOT/modules"/*; do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    _id=${_d##*/}
    [ "$_id" = "$MODULE_ID" ] && continue
    is_reserved_modname "$_id" && continue
    [ -f "$_d/remove" ] && continue
    [ -f "$_d/module.prop" ] && continue
    _k1=$(dir_kb "$_d")
    rm -rf "$_d" 2>/dev/null
    _k2=0; [ -e "$_d" ] && _k2=$(dir_kb "$_d")
    _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
    MODJ_FREED=$((MODJ_FREED + _diff)); MODJ_COUNT=$((MODJ_COUNT + 1))
  done
}
cmd_clean_module_junk() {
  clean_module_junk_impl
  echo ok=1
  echo "freed=$MODJ_FREED"
  echo "cleaned=$MODJ_COUNT"
}
cmd_clean_legacy() {
  _n=${1:-}
  case "$_n" in ''|.|..|*/*|.*|MelonCode|modules|modules_update|service.d|post-fs-data.d|ksu|magisk|lspd|mazoku|riru|zygisksu|ssq_cleaner) echo ok=0; echo "err=不允许清理"; return ;; esac
  is_reserved_modname "$_n" && { echo ok=0; echo "err=不允许清理"; return; }
  [ -d "$ADB_ROOT/$_n" ] || { echo ok=0; echo "err=目录不存在"; return; }
  [ -e "$ADB_ROOT/modules/$_n" ] && { echo ok=0; echo "err=模块仍在使用"; return; }
  _k1=$(dir_kb "$ADB_ROOT/$_n")
  rm -rf "$ADB_ROOT/$_n" 2>/dev/null
  _k2=0; [ -e "$ADB_ROOT/$_n" ] && _k2=$(dir_kb "$ADB_ROOT/$_n")
  _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
  echo ok=1
  echo "freed=$_diff"
}

# ===== 底层垃圾 =====
lowlevel_dirs() {
  printf '%s\n' \
    "$LL_ROOT/anr" "$LL_ROOT/tombstones" "$LL_ROOT/system/dropbox" \
    "$LL_ROOT/log" "$LL_ROOT/log_temp" "$LL_ROOT/log_wifi_temp" \
    "$LL_ROOT/mdlog" "$LL_ROOT/bt_log" "$LL_ROOT/bootchart" \
    "$LL_ROOT/dumpsys" "$LL_ROOT/cache" "$LL_ROOT/vendor/log" \
    "$LL_ROOT/core" "$LL_ROOT/system/appCrashes" "$LL_ROOT/dumpstate" \
    "$LL_ROOT/misc/bluetooth/logs" "$LL_ROOT/misc/bluetooth/cached_hci" \
    "$LL_ROOT/vendor/aee_exp" "$LL_ROOT/vendor/cam_alog" "$LL_ROOT/vendor/cam_ulog" \
    "$LL_ROOT/aee_exp" "$LL_ROOT/persist_log" "$LL_ROOT/oplusbootstats" \
    "$LL_ROOT/misc/mac-dfm-core-cache" "$LL_ROOT/misc/mac-dfm-image-cache" \
    "$LL_ROOT/debuglogger" "$LL_ROOT/ramdump" "$LL_ROOT/connsyslog" \
    "$LL_ROOT/vendor/connsyslog" "$LL_ROOT/vendor/camera_dump" \
    "$LL_ROOT/vendor/camera_remote_dump" "$LL_ROOT/vendor/dipdebug" \
    "$LL_ROOT/vendor/core" "$LL_ROOT/vendor/dumpsys" "$LL_ROOT/vendor/battery" \
    "$LL_ROOT/oplus/heapdump" "$LL_ROOT/adb/ksu/log" "$LL_ROOT/local/tmp" \
    "$LL_ROOT/ota_package/OTA" "$LL_ROOT/gsi/ota"
}
media_thumb_dirs() {
  printf '%s\n' "$EXT_ROOT/DCIM/.thumbnails" "$EXT_ROOT/.thumbnails" "$EXT_ROOT/Pictures/.thumbnails" "$EXT_ROOT/.FileManagerRecycler" "$EXT_ROOT/MT2/.recycle"
}
tmp_junk_list() {
  _base="$EXT_ROOT/Download"
  if [ -d "$_base" ]; then
    for _pat in '*.log' '*.tmp' '*.dmp'; do
      for _f in "$_base"/$_pat; do
        [ -f "$_f" ] && printf '%s\n' "$_f"
      done
    done
  fi
}
tmp_junk_kb() {
  set --
  while IFS= read -r _f; do [ -n "$_f" ] && set -- "$@" "$_f"; done <<EOF
$(tmp_junk_list)
EOF
  kb_of "$@"
}
ll_measure() {
  set --
  for _d in $(lowlevel_dirs) $(media_thumb_dirs); do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    set -- "$@" "$_d"
  done
  while IFS= read -r _f; do [ -n "$_f" ] && set -- "$@" "$_f"; done <<EOF
$(tmp_junk_list)
EOF
  if [ $# -eq 0 ]; then echo "0 0"; return; fi
  bb du -sk "$@" 2>/dev/null | bb awk '{ if ($1 > 0) c++; s += $1 } END { print s + 0, c + 0 }'
}
cmd_list_lowlevel() {
  set --
  for _d in $(lowlevel_dirs) $(media_thumb_dirs); do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    set -- "$@" "$_d"
  done
  if [ $# -gt 0 ]; then
    bb du -sk "$@" 2>/dev/null | bb awk '{
      kb = $1 + 0
      sub(/^[0-9]+[ \t]+/, "")
      if (kb > 4) printf "ll|%s|%d\n", $0, kb
    }'
  fi
  _tk=$(tmp_junk_kb)
  [ "$_tk" -gt 0 ] && echo "ll|日志/临时文件（tmp、Download）|$_tk"
}
ll_clean_impl() {
  _m=$(ll_measure); _k1=${_m%% *}; _c1=${_m##* }
  for _d in $(lowlevel_dirs) $(media_thumb_dirs); do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    rm -rf "$_d"/* "$_d"/.[!.]* "$_d"/..?* 2>/dev/null
  done
  while IFS= read -r _f; do [ -n "$_f" ] && rm -f "$_f" 2>/dev/null; done <<EOF
$(tmp_junk_list)
EOF
  _m2=$(ll_measure); _k2=${_m2%% *}
  LL_FREED=$((_k1 - _k2)); [ "$LL_FREED" -lt 0 ] && LL_FREED=0
  LL_COUNT=${_c1:-0}
  if [ "$TEST_MODE" = 0 ]; then
    logcat -b all -c >/dev/null 2>&1
    sync 2>/dev/null
    echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
  fi
}
cmd_clean_lowlevel() {
  ll_clean_impl
  echo ok=1
  echo "freed=$LL_FREED"
  echo "cleaned=$LL_COUNT"
}

# ===== 深度瘦身执行（列表式目录）=====
dirs_measure() {
  set --
  while IFS= read -r _d; do [ -n "$_d" ] && [ -d "$_d" ] && set -- "$@" "$_d"; done
  [ $# -gt 0 ] || { echo "0 0"; return; }
  bb du -sk "$@" 2>/dev/null | bb awk '{ if ($1 > 4) c++; s += $1 } END { print s + 0, c + 0 }'
}
dirs_wipe() {
  while IFS= read -r _d; do
    [ -n "$_d" ] || continue
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    rm -rf "$_d"/* "$_d"/.[!.]* "$_d"/..?* 2>/dev/null
  done
}
proot_clean_impl() {
  _m=$(proot_cache_dirs | dirs_measure); _k1=${_m%% *}; _c1=${_m##* }
  proot_cache_dirs | dirs_wipe
  _m2=$(proot_cache_dirs | dirs_measure); _k2=${_m2%% *}
  PROOT_FREED=$((_k1 - _k2)); [ "$PROOT_FREED" -lt 0 ] && PROOT_FREED=0
  PROOT_COUNT=${_c1:-0}
}
anddata_clean_impl() {
  _m=$(anddata_cache_dirs | dirs_measure); _k1=${_m%% *}
  anddata_cache_dirs | dirs_wipe
  _m2=$(anddata_cache_dirs | dirs_measure); _k2=${_m2%% *}
  ANDD_FREED=$((_k1 - _k2)); [ "$ANDD_FREED" -lt 0 ] && ANDD_FREED=0
}

# ===== 共享存储瘦身：安装包 + 空目录（跳过 Android/ 与隐藏目录）=====
ext_junk_find() {
  bb find "$EXT_ROOT" -mindepth 1 \( -name Android -o -name '.*' \) -prune -o -type f \
    \( -iname '*.apk' -o -iname '*.apks' -o -iname '*.apkm' -o -iname '*.xapk' \
       -o -iname '*.log' -o -iname '*.log.[0-9]*' -o -iname '*.tmp' -o -iname '*.dmp' \
       -o -iname '*.hprof' -o -iname '*.part' -o -iname '*.crdownload' \
       -o -iname '*.downloading' -o -iname '*.stackdump' \) -print0 2>/dev/null > "$1"
}
ext_empty_find() {
  bb find "$EXT_ROOT" -mindepth 1 -depth -type d -empty 2>/dev/null > "$1"
}
ext_apk_du() {
  if [ -n "$BB" ]; then bb xargs -0 -r "$BB" du -sk < "$1" 2>/dev/null
  else xargs -0 -r du -sk < "$1" 2>/dev/null; fi
}
ext_apk_rm() {
  if [ -n "$BB" ]; then bb xargs -0 -r "$BB" rm -f < "$1" 2>/dev/null
  else xargs -0 -r rm -f < "$1" 2>/dev/null; fi
}
ext_clean_impl() {
  EXT_FREED=0; EXT_APK=0; EXT_EMPTY=0
  _lf="$DATA/.apkl.$$"
  ext_junk_find "$_lf"
  if [ -s "$_lf" ]; then
    EXT_APK=$(bb tr -cd '\000' < "$_lf" | bb wc -c | bb awk '{ print $1 + 0 }')
    EXT_FREED=$(ext_apk_du "$_lf" | bb awk '{ s += $1 } END { print s + 0 }')
    ext_apk_rm "$_lf"
  fi
  rm -f "$_lf" 2>/dev/null
  _i=0
  while [ "$_i" -lt 3 ]; do
    _df="$DATA/.emp.$$"
    ext_empty_find "$_df"
    if [ ! -s "$_df" ]; then rm -f "$_df" 2>/dev/null; break; fi
    _n=0
    while IFS= read -r _d; do
      [ -n "$_d" ] || continue
      case "$_d" in "$EXT_ROOT/Android"|"$EXT_ROOT/Android/"*) continue ;; esac
      _rel=${_d#"$EXT_ROOT"/}
      case "/$_rel/" in */.*) continue ;; esac
      rmdir "$_d" 2>/dev/null && _n=$((_n + 1))
    done < "$_df"
    rm -f "$_df" 2>/dev/null
    EXT_EMPTY=$((EXT_EMPTY + _n))
    [ "$_n" -gt 0 ] || break
    _i=$((_i + 1))
  done
}

# ===== 全局瘦身：一次清完所有没用的东西 =====
cmd_clean_all() {
  _ext=1; _logs=1
  for _a in "$@"; do
    case "$_a" in ext=*) _ext=${_a#ext=} ;; logs=*) _logs=${_a#logs=} ;; esac
  done
  build_installed
  if [ "$INSTALL_FAILED" = 1 ]; then echo ok=0; echo "err=读取应用列表失败，已中止清理"; return; fi
  _appfreed=0; _appcount=0
  if [ "$TEST_MODE" = 1 ]; then
    _pkgs="$SSQ_TEST_PKGS"
  else
    _pkgs=$(pm list packages -3 --user 0 2>/dev/null | sed 's/^package://' | bb sort -u)
  fi
  _total=0
  for _p in $_pkgs; do _total=$((_total + 1)); done
  _den=$_total; [ "$_den" -gt 0 ] || _den=1
  _i=0
  for _p in $_pkgs; do
    _i=$((_i + 1))
    if clean_app_impl "$_p" "$_ext" "$_logs" 0 0; then
      _appfreed=$((_appfreed + CLEAN_FREED)); _appcount=$((_appcount + 1))
    fi
    if [ "$WORKER_MODE" = "1" ] && { [ $((_i % 2)) -eq 0 ] || [ "$_i" = "$_total" ]; }; then
      task_state running clean-all "$(( 3 + _i * 45 / _den ))" "瘦身：应用 $_i/$_total"
    fi
  done
  [ "$WORKER_MODE" = "1" ] && task_state running clean-all 52 "瘦身：卸载残留"
  clean_residual_impl all
  [ "$WORKER_MODE" = "1" ] && task_state running clean-all 62 "瘦身：模块垃圾"
  clean_module_junk_impl
  [ "$WORKER_MODE" = "1" ] && task_state running clean-all 72 "瘦身：底层垃圾"
  ll_clean_impl
  [ "$WORKER_MODE" = "1" ] && task_state running clean-all 84 "瘦身：安装包与空目录"
  ext_clean_impl
  [ "$WORKER_MODE" = "1" ] && task_state running clean-all 90 "瘦身：终端 rootfs 缓存"
  proot_clean_impl
  [ "$WORKER_MODE" = "1" ] && task_state running clean-all 96 "瘦身：Android/data 缓存"
  anddata_clean_impl
  if [ "$TEST_MODE" = 0 ]; then
    pm trim-caches 1024G >/dev/null 2>&1
  fi
  _freed=$((_appfreed + RES_FREED + MODJ_FREED + LL_FREED + EXT_FREED + PROOT_FREED + ANDD_FREED))
  echo ok=1
  echo "freed=$_freed"
  echo "apps=$_appcount"
  echo "residual=$RES_COUNT"
  echo "modules=$MODJ_COUNT"
  echo "lowlevel=$LL_FREED"
  echo "appFreed=$_appfreed"
  echo "resFreed=$RES_FREED"
  echo "modFreed=$MODJ_FREED"
  echo "llFreed=$LL_FREED"
  echo "apkFreed=$EXT_FREED"
  echo "apkCount=$EXT_APK"
  echo "emptyCount=$EXT_EMPTY"
  echo "prootFreed=$PROOT_FREED"
  echo "prootCount=$PROOT_COUNT"
  echo "anddataFreed=$ANDD_FREED"
}

# ===== 设置项 =====
get_opt() {
  _v=""
  [ -f "$DATA/opt_$1" ] && _v=$(cat "$DATA/opt_$1" 2>/dev/null)
  case "$_v" in 0|1) echo "$_v" ;; *) echo "$2" ;; esac
}
cmd_get_opts() {
  echo ok=1
  echo "ext=$(get_opt ext 1)"
  echo "logs=$(get_opt logs 1)"
  echo "stop=$(get_opt stop 1)"
}
cmd_set_opt() {
  _k=${1:-}; _v=${2:-}
  case "$_k" in
    ext|logs|stop) ;;
    reset) rm -f "$DATA"/opt_* 2>/dev/null; echo ok=1; return ;;
    *) echo ok=0; echo "err=未知选项"; return ;;
  esac
  case "$_v" in
    0|1) printf '%s' "$_v" > "$DATA/opt_$_k" 2>/dev/null; echo ok=1 ;;
    *) echo ok=0; echo "err=无效值" ;;
  esac
}

# ===== 热修：检查官网清单 -> 校验 SHA-256 -> 备份并热替换模块文件 =====
HOTFIX_MANIFEST_DEFAULT="https://qiqi66013-spec.github.io/ClickFloat/cleaner-hotfix.json"
hotfix_manifest_url() { echo "${SSQ_CLEANER_HOTFIX_URL:-$HOTFIX_MANIFEST_DEFAULT}"; }
hotfix_current_patch() {
  _s=$(cat "$DATA/hotfix_state" 2>/dev/null | tr -d '\r\n')
  case "$_s" in "$CURRENT_VER":*) _p=${_s#*:} ;; *) _p=0 ;; esac
  case "$_p" in ''|*[!0-9]*) _p=0 ;; esac
  echo "$_p"
}
cmd_hotfix() {
  _tmp="$DATA/.hfman.$$"
  _got=0
  if [ -n "$SSQ_TEST_HOTFIX_MANIFEST" ] && [ -f "$SSQ_TEST_HOTFIX_MANIFEST" ]; then
    cp -f "$SSQ_TEST_HOTFIX_MANIFEST" "$_tmp" 2>/dev/null && [ -s "$_tmp" ] && _got=1
  else
    bb wget -q -T 8 --no-check-certificate -O "$_tmp" "$(hotfix_manifest_url)" >/dev/null 2>&1 && [ -s "$_tmp" ] && _got=1
  fi
  if [ "$_got" != 1 ]; then
    rm -f "$_tmp" 2>/dev/null
    echo ok=1; echo updated=0; echo message=暂无热修源
    return
  fi
  _ver=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
  _patch=$(sed -n 's/.*"patch"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$_tmp" | head -n 1)
  _url=$(sed -n 's/.*"url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
  _sha=$(sed -n 's/.*"sha256"[[:space:]]*:[[:space:]]*"\([a-fA-F0-9]*\)".*/\1/p' "$_tmp" | head -n 1)
  _note=$(sed -n 's/.*"note"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
  rm -f "$_tmp" 2>/dev/null
  case "$_patch" in ''|*[!0-9]*) _patch=0 ;; esac
  _cur=$(hotfix_current_patch)
  if [ -z "$_ver" ] || [ "$_ver" != "$CURRENT_VER" ]; then
    echo ok=1; echo updated=0; echo "patch=$_cur"; echo message=无匹配热修
    return
  fi
  if [ "$_patch" -le "$_cur" ]; then
    echo ok=1; echo updated=0; echo "patch=$_cur"
    if [ -n "$_note" ]; then echo "note=$_note"; fi
    echo message=已是最新热修
    return
  fi
  case "$_url" in
    https://github.com/qiqi66013-spec/*|https://qiqi66013-spec.github.io/*) ;;
    *) echo ok=0; echo "err=热修地址不受信任"; return ;;
  esac
  _zip="$DATA/.hotfix.zip"
  _dir="$DATA/.hotfix.dir.$$"
  rm -rf "$_zip" "$_dir" 2>/dev/null
  if ! bb wget -q -T 20 --no-check-certificate -O "$_zip" "$_url" >/dev/null 2>&1 || [ ! -s "$_zip" ]; then
    rm -f "$_zip" 2>/dev/null
    echo ok=0; echo "err=热修下载失败"; return
  fi
  if [ -n "$_sha" ]; then
    _gotsha=$( (bb sha256sum "$_zip" 2>/dev/null || sha256sum "$_zip" 2>/dev/null) | bb awk '{ print $1; exit }' )
    if [ "$_gotsha" != "$_sha" ]; then
      rm -f "$_zip" 2>/dev/null
      echo ok=0; echo "err=热修校验失败"; return
    fi
  fi
  mkdir -p "$_dir" 2>/dev/null
  if ! bb unzip -q -o "$_zip" -d "$_dir" >/dev/null 2>&1; then
    rm -rf "$_zip" "$_dir" 2>/dev/null
    echo ok=0; echo "err=热修解压失败"; return
  fi
  _man="$DATA/.hfman.$$"
  ( cd "$_dir" && bb find . -type f 2>/dev/null | sed 's|^\./||' > "$_man" )
  _bk="$DATA/hotfix-backup/${CURRENT_VER}-p${_cur}"
  mkdir -p "$_bk" 2>/dev/null
  _ok=1
  while IFS= read -r _f; do
    [ -n "$_f" ] || continue
    case "$_f" in /*|..|../*|*/../*|*/..) _ok=0; break ;; esac
    case "$_f" in webui.sh|README.txt|webroot/*) ;; *) continue ;; esac
    _dest="$MODDIR/$_f"
    if [ -f "$_dest" ]; then
      case "$_f" in */*) _bd=${_f%/*} ;; *) _bd="" ;; esac
      [ -n "$_bd" ] && mkdir -p "$_bk/$_bd" 2>/dev/null
      cp -f "$_dest" "$_bk/$_f" 2>/dev/null
    fi
    case "$_f" in */*) _bd=${_f%/*} ;; *) _bd="" ;; esac
    [ -n "$_bd" ] && mkdir -p "$MODDIR/$_bd" 2>/dev/null
    if ! cp -f "$_dir/$_f" "$_dest.new.$$" 2>/dev/null || ! mv -f "$_dest.new.$$" "$_dest" 2>/dev/null; then
      _ok=0; break
    fi
  done < "$_man"
  chmod 755 "$MODDIR"/*.sh 2>/dev/null
  chmod 644 "$MODDIR"/webroot/* 2>/dev/null
  rm -rf "$_zip" "$_dir" "$_man" 2>/dev/null
  if [ "$_ok" != 1 ]; then
    echo ok=0; echo "err=热修写入失败"; return
  fi
  printf '%s:%s' "$CURRENT_VER" "$_patch" > "$DATA/hotfix_state" 2>/dev/null
  echo ok=1; echo updated=1; echo "patch=$_patch"
  [ -n "$_note" ] && echo "note=$_note"
  echo "message=已应用热修 p$_patch"
}

# ===== 异步任务引擎：长任务放后台 worker，WebUI 只轮询状态文件，界面不卡 =====
TASK_KV="$DATA/task.kv"
TASK_LOCK="$DATA/task.lock"
TASK_OUT="$DATA/task.out"
SCAN_CACHE="$DATA/scan.out"
WORKER_MODE=0
WORKER_KIND=""

task_state() {
  { printf 'state=%s\nkind=%s\nprogress=%s\ntext=%s\n' "$1" "$2" "$3" "$4"; } > "$TASK_KV.tmp.$$" 2>/dev/null
  mv -f "$TASK_KV.tmp.$$" "$TASK_KV" 2>/dev/null
}
task_state_get() {
  awk -v k="$1" 'index($0, k"=") == 1 { print substr($0, length(k) + 2); exit }' "$TASK_KV" 2>/dev/null
}

scan_worker() {
  _stmp="$TASK_OUT.tmp.$$"
  : > "$_stmp"
  build_installed
  if [ "$INSTALL_FAILED" = 1 ]; then
    echo "ok=0" > "$_stmp"
    echo "err=读取应用列表失败" >> "$_stmp"
    mv -f "$_stmp" "$TASK_OUT" 2>/dev/null
    task_state error scan 100 "读取应用列表失败"
    rm -f "$TASK_LOCK" 2>/dev/null
    return
  fi
  if [ "$TEST_MODE" = 1 ]; then
    _pkgs="${SSQ_TEST_PKGS:-}"
  else
    _pkgs=$(pm list packages -3 --user 0 2>/dev/null | sed 's/^package://' | bb sort -u)
  fi
  _total=0
  for _p in $_pkgs; do _total=$((_total + 1)); done
  _den=$_total; [ "$_den" -gt 0 ] || _den=1
  printf '@apps\n' >> "$_stmp"
  _i=0
  for _p in $_pkgs; do
    [ -n "$_p" ] || continue
    _i=$((_i + 1))
    app_measure "$_p"
    _tot=$((A_CACHE + A_EXT + A_WEB + A_THUMB + A_LOG + A_EXTRA))
    printf 'app\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_p" "$_tot" "$A_CACHE" "$A_EXT" "$A_WEB" "$A_THUMB" "$A_LOG" "$A_EXTRA" >> "$_stmp"
    if [ $((_i % 2)) -eq 0 ] || [ "$_i" = "$_total" ]; then
      task_state running scan "$(( 2 + _i * 78 / _den ))" "扫描应用 $_i/$_total"
    fi
  done
  task_state running scan 84 "扫描卸载残留"
  printf '@residual\n' >> "$_stmp"
  cmd_list_residual >> "$_stmp" 2>/dev/null
  task_state running scan 92 "扫描模块残留"
  printf '@modules\n' >> "$_stmp"
  cmd_list_modules >> "$_stmp" 2>/dev/null
  task_state running scan 97 "扫描底层垃圾"
  printf '@lowlevel\n' >> "$_stmp"
  cmd_list_lowlevel >> "$_stmp" 2>/dev/null
  mv -f "$_stmp" "$TASK_OUT" 2>/dev/null
  cp -f "$TASK_OUT" "$SCAN_CACHE" 2>/dev/null
  task_state done scan 100 "扫描完成"
  rm -f "$TASK_LOCK" 2>/dev/null
}

cmd_task_start() {
  _kind=${1:-}; shift
  case "$_kind" in
    scan|clean-app|clean-all|clean-residual|clean-module-junk|clean-lowlevel|clean-legacy|clean-disabled) ;;
    *) echo ok=0; echo "err=未知任务"; return ;;
  esac
  if [ -f "$TASK_LOCK" ]; then
    _lp=$(cat "$TASK_LOCK" 2>/dev/null)
    if [ -n "$_lp" ] && kill -0 "$_lp" 2>/dev/null; then
      echo ok=1; echo busy=1; echo "running=$_kind"; return
    fi
    rm -f "$TASK_LOCK" 2>/dev/null
  fi
  task_state running "$_kind" 0 "准备中"
  rm -f "$TASK_OUT" 2>/dev/null
  if [ -n "$BB" ]; then
    "$BB" setsid "$BB" sh "$MODDIR/webui.sh" _worker "$_kind" "$@" </dev/null >/dev/null 2>&1 &
  else
    setsid sh "$MODDIR/webui.sh" _worker "$_kind" "$@" </dev/null >/dev/null 2>&1 &
  fi
  _wpid=$!
  echo "$_wpid" > "$TASK_LOCK" 2>/dev/null
  echo ok=1
  echo busy=0
  echo "kind=$_kind"
}

cmd_task_status() {
  if [ ! -f "$TASK_KV" ]; then echo state=idle; return; fi
  cat "$TASK_KV" 2>/dev/null
  _st=$(task_state_get state)
  if [ "$_st" = "running" ]; then
    _lp=$(cat "$TASK_LOCK" 2>/dev/null)
    if [ -z "$_lp" ] || ! kill -0 "$_lp" 2>/dev/null; then
      _now=$(date +%s 2>/dev/null); _now=${_now:-0}
      _mt=$(bb stat -c '%Y' "$TASK_KV" 2>/dev/null | bb awk '{ print $1 + 0; exit }'); _mt=${_mt:-0}
      if [ $((_now - _mt)) -ge 5 ]; then
        _k=$(task_state_get kind)
        task_state error "$_k" 100 "任务异常中断"
        echo state=error
        echo "text=任务异常中断"
      fi
    fi
  fi
}

cmd_task_result() {
  if [ -f "$TASK_OUT" ]; then
    cat "$TASK_OUT"
  else
    echo ok=0; echo "err=暂无结果"
  fi
}

_worker_main() {
  WORKER_KIND=${1:-}
  shift 2>/dev/null
  echo "$$" > "$TASK_LOCK" 2>/dev/null
  trap 'rm -f "$TASK_LOCK" "$TASK_OUT.tmp.$$" "$DATA"/.installed.$$ "$DATA"/.res.$$ "$DATA"/.respath.$$ "$DATA"/.resdu.$$ "$DATA"/.sys.$$ "$DATA"/.targets.$$ "$DATA"/.apkl.$$ "$DATA"/.emp.$$ 2>/dev/null' 0
  WORKER_MODE=1
  case "$WORKER_KIND" in
    scan)
      scan_worker
      ;;
    clean-app)
      task_state running clean-app 20 "清理应用"
      cmd_clean_app "$@" > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    clean-all)
      cmd_clean_all "$@" > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    clean-residual)
      task_state running clean-residual 30 "清理卸载残留"
      cmd_clean_residual "$@" > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    clean-module-junk)
      task_state running clean-module-junk 30 "清理模块垃圾"
      cmd_clean_module_junk > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    clean-lowlevel)
      task_state running clean-lowlevel 30 "清理底层垃圾"
      cmd_clean_lowlevel > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    clean-legacy)
      task_state running clean-legacy 30 "清理旧模块数据"
      cmd_clean_legacy "${1:-}" > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    clean-disabled)
      task_state running clean-disabled 30 "清空停用应用数据"
      cmd_clean_disabled "${1:-}" > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    *)
      task_state error "$WORKER_KIND" 100 "未知任务"
      ;;
  esac
}

_finish_worker() {
  if [ -f "$TASK_OUT.tmp.$$" ]; then mv -f "$TASK_OUT.tmp.$$" "$TASK_OUT" 2>/dev/null; fi
  task_state done "$WORKER_KIND" 100 "完成"
  rm -f "$TASK_LOCK" 2>/dev/null
}

_main() {
  case "${1:-}" in
    list-modules) cmd_list_modules ;;
    clean-module-junk) cmd_clean_module_junk ;;
    list-lowlevel) cmd_list_lowlevel ;;
    clean-lowlevel) cmd_clean_lowlevel ;;
    clean-all) shift; cmd_clean_all "$@" ;;
    get-opts) cmd_get_opts ;;
    set-opt) shift; cmd_set_opt "${1:-}" "${2:-}" ;;
    hotfix) cmd_hotfix ;;
    task-start) shift; cmd_task_start "$@" ;;
    task-status) cmd_task_status ;;
    task-result) cmd_task_result ;;
    _worker) shift; _worker_main "$@" ;;
    *) echo ok=0; echo "err=未知命令" ;;
  esac
}
_main "$@"
exit 0
