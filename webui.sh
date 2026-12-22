#!/system/bin/sh
# SSQ清理 WebUI 后端（按需执行，无开机脚本、无常驻进程）
export PATH="/data/adb/ksu/bin:/data/adb/magisk:/system/bin:/system/xbin:$PATH"

BB=""
for _b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox; do
  [ -x "$_b" ] && { BB="$_b"; break; }
done
if [ -z "$BB" ]; then
  command -v busybox >/dev/null 2>&1 && BB="busybox"
fi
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

prop_val() {
  [ -f "$MODDIR/module.prop" ] || return 0
  awk -v k="$1" 'index($0, k"=") == 1 { print substr($0, length(k) + 2); exit }' "$MODDIR/module.prop" 2>/dev/null
}
CURRENT_VER=$(prop_val version)
[ -n "$CURRENT_VER" ] || CURRENT_VER="1.0"
CURRENT_CODE=$(prop_val versionCode)
[ -n "$CURRENT_CODE" ] || CURRENT_CODE=100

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

trap 'rm -f "$DATA"/.installed.$$ "$DATA"/.targets.$$ "$DATA"/.res.$$ "$DATA"/.res.$$.s "$DATA"/.mods.$$ 2>/dev/null' 0

valid_pkg() {
  case "$1" in
    ''|.*|*.|*..*|*[!A-Za-z0-9._]*) return 1 ;;
    [A-Za-z]*.*) return 0 ;;
    *) return 1 ;;
  esac
}

dir_kb() {
  [ -e "$1" ] || { echo 0; return 0; }
  bb du -sk "$1" 2>/dev/null | awk '{print $1 + 0; exit}'
}
file_bytes() {
  [ -f "$1" ] || { echo 0; return 0; }
  bb stat -c '%s' "$1" 2>/dev/null | awk '{print $1 + 0; exit}'
}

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

du_list_kb() {
  _tot=0
  while IFS= read -r _d; do
    [ -d "$_d" ] || continue
    _k=$(dir_kb "$_d")
    _tot=$((_tot + _k))
  done
  echo "$_tot"
}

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

log_files_kb() {
  _p=$1
  _tot=0
  for _base in "$CE_ROOT/$_p" "$CE_ROOT/$_p/files" "$EXT_DATA/$_p" "$EXT_DATA/$_p/files"; do
    [ -d "$_base" ] || continue
    for _pat in '*.log' '*.log.[0-9]*' '*.tmp' '*.temp'; do
      for _f in "$_base"/$_pat; do
        [ -f "$_f" ] || continue
        _s=$(file_bytes "$_f")
        _tot=$((_tot + (_s + 1023) / 1024))
      done
    done
  done
  echo "$_tot"
}

cache_int_kb() {
  _p=$1
  printf '%s\n' "$CE_ROOT/$_p/cache" "$CE_ROOT/$_p/code_cache" "$DE_ROOT/$_p/cache" | du_list_kb
}
cache_ext_kb() {
  _p=$1
  dir_kb "$EXT_DATA/$_p/cache"
}
web_kb() { aw_dirs "$1" | du_list_kb; }
thumbs_kb() { thumb_dirs "$1" | du_list_kb; }
logs_kb() {
  _p=$1
  _t1=$(log_dirs "$_p" | du_list_kb)
  _t2=$(log_files_kb "$_p")
  echo $((_t1 + _t2))
}
app_total_kb() {
  _p=$1
  _c=$(cache_int_kb "$_p")
  _e=$(cache_ext_kb "$_p")
  _w=$(web_kb "$_p")
  _th=$(thumbs_kb "$_p")
  _lg=$(logs_kb "$_p")
  echo $((_c + _e + _w + _th + _lg))
}

cmd_list_apps() {
  _mode=${1:-user}
  if [ "$TEST_MODE" = 1 ]; then
    for _p in ${SSQ_TEST_PKGS:-}; do
      echo "app	$_p	0	$(app_total_kb "$_p")"
    done
    return
  fi
  _sysf="$DATA/.sys.$$"
  pm list packages -s 2>/dev/null | sed 's/^package://' | bb sort -u > "$_sysf"
  if [ "$_mode" = "all" ]; then
    pm list packages --user 0 2>/dev/null | sed 's/^package://' | bb sort -u | while IFS= read -r _p; do
      [ -n "$_p" ] || continue
      _s=0
      grep -Fxq "$_p" "$_sysf" && _s=1
      echo "app	$_p	$_s	$(app_total_kb "$_p")"
    done
  else
    pm list packages -3 --user 0 2>/dev/null | sed 's/^package://' | bb sort -u | while IFS= read -r _p; do
      [ -n "$_p" ] || continue
      echo "app	$_p	0	$(app_total_kb "$_p")"
    done
  fi
  rm -f "$_sysf" 2>/dev/null
}

cmd_app_info() {
  _p=${1:-}
  if ! valid_pkg "$_p"; then
    echo ok=0; echo "err=无效包名"; return
  fi
  build_installed
  if [ "$INSTALL_FAILED" = 1 ]; then
    echo ok=0; echo "err=读取应用列表失败，已中止"; return
  fi
  if ! is_installed "$_p"; then
    echo ok=0; echo "err=应用未安装，可在卸载残留中清理"; return
  fi
  _c=$(cache_int_kb "$_p")
  _w=$(web_kb "$_p")
  _l=$(logs_kb "$_p")
  _t=$(thumbs_kb "$_p")
  _e=$(cache_ext_kb "$_p")
  echo ok=1
  echo "pkg=$_p"
  echo "cacheKb=$_c"
  echo "webKb=$_w"
  echo "logKb=$_l"
  echo "thumbKb=$_t"
  echo "extKb=$_e"
  echo "totalKb=$((_c + _w + _l + _t + _e))"
}

add_dir_to() {
  [ -d "$2" ] || return 0
  printf '%s\n' "$2" >> "$1"
}
collect_clean_dirs() {
  _p=$1; _ext=$2; _logs=$3; _out=$4
  : > "$_out"
  add_dir_to "$_out" "$CE_ROOT/$_p/cache"
  add_dir_to "$_out" "$CE_ROOT/$_p/code_cache"
  add_dir_to "$_out" "$DE_ROOT/$_p/cache"
  aw_dirs "$_p" | while IFS= read -r _d; do add_dir_to "$_out" "$_d"; done
  [ "$_ext" = 1 ] && add_dir_to "$_out" "$EXT_DATA/$_p/cache"
  if [ "$_logs" = 1 ]; then
    log_dirs "$_p" | while IFS= read -r _d; do add_dir_to "$_out" "$_d"; done
    thumb_dirs "$_p" | while IFS= read -r _d; do add_dir_to "$_out" "$_d"; done
  fi
}
file_list_kb() {
  _tot=0
  while IFS= read -r _d; do
    [ -d "$_d" ] || continue
    _k=$(dir_kb "$_d")
    _tot=$((_tot + _k))
  done < "$1"
  echo "$_tot"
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
  for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA"; do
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

app_orphan_paths_for_pkg() {
  _p=$1
  [ -d "$APP_ROOT" ] || return 0
  for _d in "$APP_ROOT"/*/"$_p"-*; do
    [ -d "$_d" ] || continue
    _n=${_d##*/}
    [ "${_n%%-*}" = "$_p" ] || continue
    echo "$_d"
  done
}

cmd_list_residual() {
  build_installed
  [ "$INSTALL_FAILED" = 1 ] && return 0
  _tmp="$DATA/.res.$$"
  : > "$_tmp"
  _orphan_space=$(orphan_pkgs | tr '\n' ' ')
  for _p in $_orphan_space; do
    for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA"; do
      [ -d "$_root/$_p" ] || continue
      _k=$(dir_kb "$_root/$_p")
      printf '%s\t%s\t%s\n' "$_p" "$_root/$_p" "$_k" >> "$_tmp"
    done
  done
  for _d in "$APP_ROOT"/*/*; do
    [ -d "$_d" ] || continue
    _n=${_d##*/}
    _p=${_n%%-*}
    valid_pkg "$_p" || continue
    case " $_orphan_space " in *" $_p "*) ;; *) continue ;; esac
    printf '%s\t%s\t%s\n' "$_p" "$_d" "$(dir_kb "$_d")" >> "$_tmp"
  done
  bb sort -u "$_tmp" > "$_tmp.s" 2>/dev/null
  mv -f "$_tmp.s" "$_tmp" 2>/dev/null
  bb awk -F '\t' '
    { k = $1 SUBSEP $2; if (k in seen) next; seen[k] = 1;
      kb[$1] += $3;
      paths[$1] = (paths[$1] == "" ? $2 : paths[$1] ";" $2);
    }
    END { for (p in kb) printf "residue|%s|%d|%s\n", p, kb[p], paths[p]; }
  ' "$_tmp" | bb sort -t'|' -k3,3 -rn
  rm -f "$_tmp" "$_tmp.s" 2>/dev/null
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
    for _root in "$CE_ROOT" "$DE_ROOT" "$EXT_DATA" "$EXT_OBB" "$EXT_MEDIA"; do
      _path="$_root/$_p"
      case "|$_seen|" in *"|$_path|"*) continue ;; esac
      [ -e "$_path" ] || continue
      _k1=$(dir_kb "$_path")
      rm -rf "$_path" 2>/dev/null
      _k2=0; [ -e "$_path" ] && _k2=$(dir_kb "$_path")
      _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
      _p_freed=$((_p_freed + _diff)); _any=1; _seen="$_seen|$_path"
    done
    # /data/app 孤儿 APK 目录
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

is_reserved_modname() {
  case "$1" in
    ''|.*|ksu|magisk|modules|modules_update|post-fs-data.d|service.d|lspd|riru|zygisksu|ssq_cleaner) return 0 ;;
    *[!A-Za-z0-9._-]*) return 0 ;;
  esac
  return 1
}
module_cand_sig() {
  _n=$1
  _d="$ADB_ROOT/$_n"
  [ -d "$_d" ] || return 0
  is_reserved_modname "$_n" && return 0
  [ -e "$ADB_ROOT/modules/$_n" ] && return 0
  for _f in module.prop webui.sh service.sh post-fs-data.sh action.sh; do
    [ -f "$_d/$_f" ] && { echo "strong"; return 0; }
  done
  _ls=$(ls -A "$_d" 2>/dev/null)
  if printf '%s\n' "$_ls" | grep -Eq '\.pid$' && printf '%s\n' "$_ls" | grep -Eq '^(config\.(yaml|yml|json|conf|sh)|cache\.db|core\.log|settings\.conf|module\.prop)$'; then
    echo "weak"; return 0
  fi
}

cmd_list_modules() {
  # 只识别真正损坏的模块目录（缺 module.prop）
  # modules_update 是 KernelSU/热安装的待生效更新队列，remove 是待卸载标记 —— 都属于正常待生效状态，绝不当垃圾清理
  for _d in "$ADB_ROOT/modules"/*; do
    [ -d "$_d" ] || continue
    _id=${_d##*/}
    [ -f "$_d/remove" ] && continue
    [ -f "$_d/module.prop" ] && continue
    echo "mysys|broken|$_id|$(dir_kb "$_d")"
  done
  for _d in "$ADB_ROOT"/*; do
    [ -d "$_d" ] || continue
    _n=${_d##*/}
    is_reserved_modname "$_n" && continue
    _sig=$(module_cand_sig "$_n")
    [ -n "$_sig" ] || continue
    echo "cand|$_sig|$_n|$(dir_kb "$_d")"
  done
}

clean_module_junk_impl() {
  MODJ_FREED=0; MODJ_COUNT=0
  for _d in "$ADB_ROOT/modules"/*; do
    [ -d "$_d" ] || continue
    _id=${_d##*/}
    [ "$_id" = "$MODULE_ID" ] && continue
    [ -f "$_d/remove" ] && continue
    if [ ! -f "$_d/module.prop" ]; then
      _k1=$(dir_kb "$_d")
      rm -rf "$_d" 2>/dev/null
      _k2=0; [ -e "$_d" ] && _k2=$(dir_kb "$_d")
      _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
      MODJ_FREED=$((MODJ_FREED + _diff)); MODJ_COUNT=$((MODJ_COUNT + 1))
    fi
  done
}
cmd_clean_module_junk() {
  clean_module_junk_impl
  echo ok=1
  echo "freed=$MODJ_FREED"
  echo "cleaned=$MODJ_COUNT"
}

clean_candidate_impl() {
  _arg=$1
  MODC_FREED=0; MODC_COUNT=0
  if [ "$_arg" = "all" ]; then
    _rest=""
    for _d in "$ADB_ROOT"/*; do
      [ -d "$_d" ] || continue
      _n=${_d##*/}
      _sig=$(module_cand_sig "$_n")
      [ -n "$_sig" ] || continue
      _rest="${_rest:+$_rest,}$_n"
    done
  else
    _rest=$_arg
  fi
  while [ -n "$_rest" ]; do
    _n=${_rest%%,*}
    case "$_rest" in *,*) _rest=${_rest#*,} ;; *) _rest="" ;; esac
    is_reserved_modname "$_n" && continue
    _sig=$(module_cand_sig "$_n")
    [ -n "$_sig" ] || continue
    _d="$ADB_ROOT/$_n"
    _k1=$(dir_kb "$_d")
    rm -rf "$_d" 2>/dev/null
    _k2=0; [ -e "$_d" ] && _k2=$(dir_kb "$_d")
    _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
    MODC_FREED=$((MODC_FREED + _diff)); MODC_COUNT=$((MODC_COUNT + 1))
  done
}
cmd_clean_module_cand() {
  _arg=${1:-}
  [ -n "$_arg" ] || { echo ok=0; echo "err=缺少清理目标"; return; }
  clean_candidate_impl "$_arg"
  echo ok=1
  echo "freed=$MODC_FREED"
  echo "cleaned=$MODC_COUNT"
}

lowlevel_dirs() {
  printf '%s\n' \
    "$LL_ROOT/anr" "$LL_ROOT/tombstones" "$LL_ROOT/system/dropbox" \
    "$LL_ROOT/log" "$LL_ROOT/log_temp" "$LL_ROOT/log_wifi_temp" \
    "$LL_ROOT/mdlog" "$LL_ROOT/bt_log" "$LL_ROOT/bootchart" \
    "$LL_ROOT/dumpsys" "$LL_ROOT/cache" "$LL_ROOT/vendor/log" \
    "$LL_ROOT/core" "$LL_ROOT/system/appCrashes" "$LL_ROOT/dumpstate"
}
media_thumb_dirs() {
  printf '%s\n' "$EXT_ROOT/DCIM/.thumbnails" "$EXT_ROOT/.thumbnails" "$EXT_ROOT/Pictures/.thumbnails"
}
tmp_junk_kb() {
  _t=0
  _base="$LL_ROOT/local/tmp"
  if [ -d "$_base" ]; then
    for _pat in '*.log' '*.tmp' '*.dmp' 'core.[0-9]*' '*.hprof'; do
      for _f in "$_base"/$_pat; do
        [ -f "$_f" ] || continue
        _s=$(file_bytes "$_f")
        _t=$((_t + (_s + 1023) / 1024))
      done
    done
  fi
  _base="$EXT_ROOT/Download"
  if [ -d "$_base" ]; then
    for _pat in '*.log' '*.tmp' '*.dmp'; do
      for _f in "$_base"/$_pat; do
        [ -f "$_f" ] || continue
        _s=$(file_bytes "$_f")
        _t=$((_t + (_s + 1023) / 1024))
      done
    done
  fi
  echo "$_t"
}
lowlevel_kb() {
  _tot=0
  for _d in $(lowlevel_dirs); do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    _k=$(dir_kb "$_d"); _tot=$((_tot + _k))
  done
  for _d in $(media_thumb_dirs); do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    _k=$(dir_kb "$_d"); _tot=$((_tot + _k))
  done
  _tk=$(tmp_junk_kb)
  echo $((_tot + _tk))
}

cmd_list_lowlevel() {
  for _d in $(lowlevel_dirs) $(media_thumb_dirs); do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    _k=$(dir_kb "$_d")
    [ "$_k" -gt 4 ] || continue
    echo "ll|$_d|$_k"
  done
  _tk=$(tmp_junk_kb)
  [ "$_tk" -gt 0 ] && echo "ll|日志/临时文件（tmp、Download）|$_tk"
}

ll_clean_impl() {
  LL_FREED=0; LL_COUNT=0
  for _d in $(lowlevel_dirs) $(media_thumb_dirs); do
    [ -d "$_d" ] || continue
    [ -L "$_d" ] && continue
    _k1=$(dir_kb "$_d")
    rm -rf "$_d"/* "$_d"/.[!.]* "$_d"/..?* 2>/dev/null
    _k2=$(dir_kb "$_d")
    _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
    LL_FREED=$((LL_FREED + _diff))
    [ "$_diff" -gt 0 ] && LL_COUNT=$((LL_COUNT + 1))
  done
  _k1=$(tmp_junk_kb)
  _base="$LL_ROOT/local/tmp"
  if [ -d "$_base" ]; then
    for _pat in '*.log' '*.tmp' '*.dmp' 'core.[0-9]*' '*.hprof'; do
      for _f in "$_base"/$_pat; do
        [ -f "$_f" ] && rm -f "$_f" 2>/dev/null
      done
    done
  fi
  _base="$EXT_ROOT/Download"
  if [ -d "$_base" ]; then
    for _pat in '*.log' '*.tmp' '*.dmp'; do
      for _f in "$_base"/$_pat; do
        [ -f "$_f" ] && rm -f "$_f" 2>/dev/null
      done
    done
  fi
  _k2=$(tmp_junk_kb)
  _diff=$((_k1 - _k2)); [ "$_diff" -lt 0 ] && _diff=0
  LL_FREED=$((LL_FREED + _diff))
  [ "$_diff" -gt 0 ] && LL_COUNT=$((LL_COUNT + 1))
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
      _pr=$(( 3 + _i * 55 / _den ))
      task_state running clean-all "$_pr" "清理应用 $_i/$_total"
    fi
  done
  if [ "$WORKER_MODE" = "1" ]; then task_state running clean-all 65 "清理卸载残留"; fi
  clean_residual_impl all
  if [ "$WORKER_MODE" = "1" ]; then task_state running clean-all 75 "清理模块垃圾"; fi
  clean_module_junk_impl
  if [ "$WORKER_MODE" = "1" ]; then task_state running clean-all 85 "清理底层垃圾"; fi
  ll_clean_impl
  _freed=$((_appfreed + RES_FREED + MODJ_FREED + LL_FREED))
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
}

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
  echo "showSys=$(get_opt showSys 0)"
}
cmd_set_opt() {
  _k=${1:-}; _v=${2:-}
  case "$_k" in
    ext|logs|stop|showSys) ;;
    reset) rm -f "$DATA"/opt_* 2>/dev/null; echo ok=1; return ;;
    *) echo ok=0; echo "err=未知选项"; return ;;
  esac
  case "$_v" in
    0|1) printf '%s' "$_v" > "$DATA/opt_$_k" 2>/dev/null; echo ok=1 ;;
    *) echo ok=0; echo "err=无效值" ;;
  esac
}

ver_gt() {
  awk -v a="$1" -v b="$2" 'BEGIN{
    na = split(a, x, "."); nb = split(b, y, ".");
    n = (na > nb) ? na : nb;
    for (i = 1; i <= n; i++) {
      xi = x[i] + 0; yi = y[i] + 0;
      if (xi > yi) exit 0;
      if (xi < yi) exit 1;
    }
    exit 1;
  }'
}

cmd_update_check() {
  _feed="https://qiqi66013-spec.github.io/ClickFloat/latest.json"
  _api="https://api.github.com/repos/qiqi66013-spec/SSQ-Cleaner/releases/latest"
  _tmp="$DATA/.updchk.$$"
  _latest=""; _url=""; _src=""; _got=0
  if [ -n "$SSQ_TEST_LOCAL_FEED" ] && [ -f "$SSQ_TEST_LOCAL_FEED" ]; then
    cp -f "$SSQ_TEST_LOCAL_FEED" "$_tmp" 2>/dev/null && [ -s "$_tmp" ] && _got=1
  else
    bb wget -q -T 10 --no-check-certificate -O "$_tmp" "$_feed" >/dev/null 2>&1 && [ -s "$_tmp" ] && _got=1
  fi
  if [ "$_got" = 1 ]; then
    _latest=$(sed -n 's/.*"cleaner"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
    _url=$(sed -n 's/.*"cleaner_url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
    [ -n "$_latest" ] && _src="feed"
  fi
  if [ -z "$_latest" ]; then
    rm -f "$_tmp" 2>/dev/null
    if bb wget -q -T 12 --no-check-certificate -O "$_tmp" "$_api" >/dev/null 2>&1 && [ -s "$_tmp" ]; then
      _tag=$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_tmp" | head -n 1)
      _latest=${_tag#cleaner-v}
      _latest=${_latest#v}
      _url=$(sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*SSQ-Cleaner[^"]*\.zip\)".*/\1/p' "$_tmp" | head -n 1)
      [ -n "$_latest" ] && _src="github"
    fi
  fi
  rm -f "$_tmp" 2>/dev/null
  if [ -z "$_latest" ]; then
    echo ok=1
    echo "current=$CURRENT_VER"
    echo latest=
    echo hasUpdate=0
    echo url=
    echo source=none
    if [ "$_got" = 1 ]; then
      echo "message=暂无更新源：发布 SSQ-Cleaner 仓库或在 latest.json 加入 cleaner 字段"
    else
      echo "message=检查更新失败（网络不可用）"
    fi
    return
  fi
  _has=0
  ver_gt "$_latest" "$CURRENT_VER" && _has=1
  echo ok=1
  echo "current=$CURRENT_VER"
  echo "latest=$_latest"
  echo "hasUpdate=$_has"
  echo "url=$_url"
  echo "source=$_src"
  if [ "$_has" = 1 ]; then
    if [ -n "$_url" ]; then echo "message=发现新版本 v$_latest"; else echo "message=发现新版本 v$_latest（缺少下载地址）"; fi
  else
    echo "message=当前已是最新版本"
  fi
}

cmd_update_install() {
  _url=${1:-}
  [ -n "$_url" ] || { echo ok=0; echo "err=缺少下载地址"; return; }
  case "$_url" in
    https://github.com/qiqi66013-spec/*|https://qiqi66013-spec.github.io/*) ;;
    *) if [ -z "$SSQ_TEST_ALLOW_URL" ]; then echo ok=0; echo "err=下载地址不受信任"; return; fi ;;
  esac
  _zip="$DATA/.update.zip"
  _dir="$DATA/.update.dir"
  rm -rf "$_zip" "$_dir" 2>/dev/null
  mkdir -p "$_dir" 2>/dev/null
  if ! bb wget -q -T 40 --no-check-certificate -O "$_zip" "$_url" >/dev/null 2>&1 || [ ! -s "$_zip" ]; then
    rm -rf "$_zip" "$_dir" 2>/dev/null
    echo ok=0; echo "err=下载失败（网络不可用）"; return
  fi
  if ! bb unzip -q -o "$_zip" -d "$_dir" >/dev/null 2>&1; then
    rm -rf "$_zip" "$_dir" 2>/dev/null
    echo ok=0; echo "err=解压失败"; return
  fi
  _src=""
  if [ -f "$_dir/module.prop" ]; then
    _src="$_dir"
  else
    for _d in "$_dir"/*; do
      [ -f "$_d/module.prop" ] && { _src="$_d"; break; }
    done
  fi
  if [ -z "$_src" ]; then
    rm -rf "$_zip" "$_dir" 2>/dev/null
    echo ok=0; echo "err=更新包缺少 module.prop"; return
  fi
  _nid=$(awk -v k=id 'index($0, k"=") == 1 { print substr($0, length(k) + 2); exit }' "$_src/module.prop" 2>/dev/null)
  if [ "$_nid" != "$MODULE_ID" ]; then
    rm -rf "$_zip" "$_dir" 2>/dev/null
    echo ok=0; echo "err=更新包模块 ID 不匹配"; return
  fi
  _nver=$(awk -v k=version 'index($0, k"=") == 1 { print substr($0, length(k) + 2); exit }' "$_src/module.prop" 2>/dev/null)
  _ncode=$(awk -v k=versionCode 'index($0, k"=") == 1 { print substr($0, length(k) + 2); exit }' "$_src/module.prop" 2>/dev/null)
  case "$_ncode" in
    ''|*[!0-9]*) rm -rf "$_zip" "$_dir" 2>/dev/null; echo ok=0; echo "err=更新包版本号无效"; return ;;
  esac
  if [ "$_ncode" -le "$CURRENT_CODE" ] 2>/dev/null; then
    rm -rf "$_zip" "$_dir" 2>/dev/null
    echo ok=0; echo "err=已是最新版本或版本号未提升"; return
  fi
  if [ ! -f "$_src/webui.sh" ] || [ ! -f "$_src/webroot/index.html" ]; then
    rm -rf "$_zip" "$_dir" 2>/dev/null
    echo ok=0; echo "err=更新包不完整"; return
  fi
  _man="$DATA/.manifest.$$"
  ( cd "$_src" && bb find . -type f 2>/dev/null | sed 's|^\./||' | bb sort > "$_man" )
  _ok=1
  ( cd "$_src" || exit 1
    while IFS= read -r _f; do
      [ -n "$_f" ] || continue
      case "$_f" in /*|../*|*/../*|*/..|..) exit 1 ;; esac
      _dest="$MODDIR/$_f"
      mkdir -p "${_dest%/*}" 2>/dev/null || exit 1
      cp -f "$_f" "$_dest.new.$$" 2>/dev/null || exit 1
      mv -f "$_dest.new.$$" "$_dest" 2>/dev/null || exit 1
    done < "$_man"
  ) || _ok=0
  if [ "$_ok" = 1 ]; then
    bb find "$MODDIR" -type f 2>/dev/null | while IFS= read -r _old; do
      _rel=${_old#"$MODDIR"/}
      case "$_rel" in disable|remove|update|skip_mount|sepolicy.rule) continue ;; esac
      grep -Fxq "$_rel" "$_man" 2>/dev/null || rm -f "$_old" 2>/dev/null
    done
    chmod 755 "$MODDIR"/*.sh 2>/dev/null
  fi
  rm -rf "$_zip" "$_dir" "$_man" 2>/dev/null
  if [ "$_ok" = 1 ]; then
    echo ok=1
    echo "updated=$_nver"
    echo "code=$_ncode"
  else
    echo ok=0
    echo "err=写入模块目录失败"
  fi
}


# ===== 异步任务引擎：长任务放后台 worker，WebUI 只轮询状态，界面不卡 =====
TASK_KV="$DATA/task.kv"
TASK_LOCK="$DATA/task.lock"
TASK_OUT="$DATA/task.out"
SCAN_CACHE="$DATA/scan.out"
FILES_CACHE="$DATA/files.out"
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
  _mode=${1:-user}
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
  _pkgs=""
  _sysf="$DATA/.sys.$$"
  if [ "$TEST_MODE" = 1 ]; then
    _pkgs="${SSQ_TEST_PKGS:-}"
  elif [ "$_mode" = "all" ]; then
    _pkgs=$(pm list packages --user 0 2>/dev/null | sed 's/^package://' | bb sort -u)
    pm list packages -s 2>/dev/null | sed 's/^package://' | bb sort -u > "$_sysf"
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
    _sys=0
    if [ "$_mode" = "all" ] && [ -f "$_sysf" ] && grep -Fxq "$_p" "$_sysf" 2>/dev/null; then _sys=1; fi
    _ci=$(cache_int_kb "$_p")
    _ex=$(cache_ext_kb "$_p")
    _wb=$(web_kb "$_p")
    _th=$(thumbs_kb "$_p")
    _lg=$(logs_kb "$_p")
    _tot=$((_ci + _ex + _wb + _th + _lg))
    printf 'app\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_p" "$_sys" "$_tot" "$_ci" "$_ex" "$_wb" "$_th" "$_lg" >> "$_stmp"
    if [ $((_i % 2)) -eq 0 ] || [ "$_i" = "$_total" ]; then
      _pr=$(( 2 + _i * 84 / _den ))
      task_state running scan "$_pr" "扫描应用 $_i/$_total"
    fi
  done
  rm -f "$_sysf" 2>/dev/null
  task_state running scan 88 "扫描卸载残留"
  printf '@residual\n' >> "$_stmp"
  cmd_list_residual >> "$_stmp" 2>/dev/null
  task_state running scan 93 "扫描模块残留"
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
    scan|clean-app|clean-all|clean-residual|clean-module-junk|clean-module-cand|clean-lowlevel|check-update|do-update|scan-files|clean-files) ;;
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
      _mt=$(bb stat -c '%Y' "$TASK_KV" 2>/dev/null | awk '{print $1 + 0; exit}'); _mt=${_mt:-0}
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

# ===== 文件清理：图片 / 视频 / 大文件 / 压缩包 / 文档 / 安装包 =====
file_scan_collect() {
  _fs_out=$1
  _fs_ff="$DATA/.ff.$$"
  _fs_st="$DATA/.fstat.$$"
  bb find "$EXT_ROOT" -mindepth 1 \( -name Android -o -name '.*' \) -prune -o -type f -print0 2>/dev/null > "$_fs_ff"
  if [ -n "$BB" ]; then
    bb xargs -0 -r "$BB" stat -c '%s	%n' < "$_fs_ff" > "$_fs_st" 2>/dev/null
  else
    xargs -0 -r stat -c '%s	%n' < "$_fs_ff" > "$_fs_st" 2>/dev/null
  fi
  rm -f "$_fs_ff" 2>/dev/null
  bb awk -F '\t' '
    BEGIN {
      split("jpg jpeg png gif bmp webp heic heif tif tiff svg dng", a, " "); for (i in a) img[a[i]] = 1;
      split("mp4 mkv mov avi wmv flv m4v 3gp ts webm mpg mpeg rmvb rm", a, " "); for (i in a) vid[a[i]] = 1;
      split("zip rar 7z tar gz tgz bz2 xz lz4 zst iso", a, " "); for (i in a) arc[a[i]] = 1;
      split("pdf doc docx xls xlsx ppt pptx txt md csv rtf epub odt ods", a, " "); for (i in a) doc[a[i]] = 1;
      split("apk xapk apks apkm aab", a, " "); for (i in a) apk[a[i]] = 1;
      bigbytes = 104857600;
    }
    {
      size = $1 + 0;
      path = substr($0, index($0, "\t") + 1);
      if (path == "") next;
      low = tolower(path);
      base = low; sub(/^.*\//, "", base);
      ext = "";
      if (base ~ /\./) { n = split(base, parts, "."); ext = parts[n]; }
      cat = "";
      if (ext in img) cat = "images";
      else if (ext in vid) cat = "videos";
      else if (ext in arc) cat = "archives";
      else if (ext in doc) cat = "docs";
      else if (ext in apk) cat = "apks";
      kb = int((size + 1023) / 1024);
      if (kb < 1) kb = 1;
      if (cat != "") printf "%s\t%d\t%s\n", cat, kb, path;
      if (size >= bigbytes) printf "big\t%d\t%s\n", kb, path;
    }
  ' "$_fs_st" > "$_fs_out"
  rm -f "$_fs_st" 2>/dev/null
}

scan_files_worker() {
  _sf_out="$TASK_OUT.tmp.$$"
  task_state running scan-files 8 "扫描共享存储文件"
  _sf_rows="$DATA/.frows.$$"
  file_scan_collect "$_sf_rows"
  task_state running scan-files 55 "分类统计与排序"
  _sf_cat="$DATA/.fcats.$$"
  : > "$_sf_cat"
  printf '@cats\n' >> "$_sf_cat"
  bb awk -F '\t' '{ c[$1]++; kb[$1] += $2 } END { split("images videos big archives docs apks", o, " "); for (i = 1; i <= 6; i++) { k = o[i]; printf "cat|%s|%d|%d\n", k, c[k] + 0, kb[k] + 0 } }' "$_sf_rows" >> "$_sf_cat"
  printf '@files\n' >> "$_sf_cat"
  for _sf_c in images videos big archives docs apks; do
    grep "^$_sf_c	" "$_sf_rows" 2>/dev/null | bb sort -t'	' -k2,2 -rn | bb head -n 100 > "$DATA/.fsort.$$"
    while IFS='	' read -r _sf_cc _sf_kk _sf_pp; do
      [ -n "$_sf_cc" ] || continue
      printf 'file|%s|%s|%s\n' "$_sf_cc" "$_sf_kk" "$_sf_pp" >> "$_sf_cat"
    done < "$DATA/.fsort.$$"
  done
  printf '@meta\n' >> "$_sf_cat"
  bb awk -F '\t' '!seen[$3]++ { c++; kb += $2 } END { printf "meta|total|%d|%d\n", c + 0, kb + 0 }' "$_sf_rows" >> "$_sf_cat"
  mv -f "$_sf_cat" "$TASK_OUT" 2>/dev/null
  cp -f "$TASK_OUT" "$FILES_CACHE" 2>/dev/null
  rm -f "$_sf_rows" "$DATA/.fsort.$$" 2>/dev/null
  task_state done scan-files 100 "文件扫描完成"
  rm -f "$TASK_LOCK" 2>/dev/null
}

file_clean_one() {
  FILE_FREED_ONE=0
  _fp=$1
  case "$_fp" in "$EXT_ROOT"/*) ;; *) return 1 ;; esac
  case "$_fp" in *"/../"*|*"/.."|"$EXT_ROOT/Android/"*|"$EXT_ROOT/Android") return 1 ;; esac
  [ -f "$_fp" ] && [ ! -L "$_fp" ] || return 1
  _frp=$(bb readlink -f "$_fp" 2>/dev/null)
  case "$_frp" in "$EXT_ROOT"/*) ;; *) return 1 ;; esac
  case "$_frp" in "$EXT_ROOT/Android/"*|"$EXT_ROOT/Android") return 1 ;; esac
  _fsz=$(bb stat -c '%s' "$_fp" 2>/dev/null | awk '{ print $1 + 0; exit }')
  rm -f "$_fp" 2>/dev/null
  [ -e "$_fp" ] && return 1
  FILE_FREED_ONE=$(( (${_fsz:-0} + 1023) / 1024 ))
  return 0
}

clean_files_impl() {
  FILE_FREED=0; FILE_COUNT=0
  _cf_mode=req; _cf_cat=images
  for _cf_a in "$@"; do
    case "$_cf_a" in
      req=*) _cf_mode=req ;;
      cat=*) _cf_mode=cat; _cf_cat=${_cf_a#cat=} ;;
    esac
  done
  if [ "$_cf_mode" = "req" ]; then
    task_state running clean-files 25 "清理所选文件"
    _cf_req="$DATA/file_req.txt"
    if [ ! -f "$_cf_req" ]; then echo ok=0; echo "err=没有待清理列表"; return; fi
    _cf_tot=$(wc -l < "$_cf_req" 2>/dev/null | awk '{ print $1 + 0 }')
    _cf_den=$_cf_tot; [ "$_cf_den" -gt 0 ] || _cf_den=1
    _cf_i=0
    while IFS= read -r _cf_p || [ -n "$_cf_p" ]; do
      [ -n "$_cf_p" ] || continue
      _cf_i=$((_cf_i + 1))
      if [ $((_cf_i % 5)) -eq 0 ]; then
        task_state running clean-files "$(( 20 + _cf_i * 70 / _cf_den ))" "清理文件 $_cf_i/$_cf_tot"
      fi
      if file_clean_one "$_cf_p"; then
        FILE_FREED=$((FILE_FREED + FILE_FREED_ONE)); FILE_COUNT=$((FILE_COUNT + 1))
      fi
    done < "$_cf_req"
    rm -f "$_cf_req" 2>/dev/null
  else
    case "$_cf_cat" in images|videos|big|archives|docs|apks) ;; *) echo ok=0; echo "err=未知分类"; return ;; esac
    task_state running clean-files 15 "重新核对分类文件"
    _cf_rows="$DATA/.frows.$$"
    file_scan_collect "$_cf_rows"
    _cf_list="$DATA/.flist.$$"
    if [ "$_cf_cat" = "big" ]; then
      grep '^big	' "$_cf_rows" 2>/dev/null | cut -f3- > "$_cf_list"
    else
      grep "^$_cf_cat	" "$_cf_rows" 2>/dev/null | cut -f3- > "$_cf_list"
    fi
    _cf_tot=$(wc -l < "$_cf_list" 2>/dev/null | awk '{ print $1 + 0 }')
    _cf_den=$_cf_tot; [ "$_cf_den" -gt 0 ] || _cf_den=1
    _cf_i=0
    while IFS= read -r _cf_p || [ -n "$_cf_p" ]; do
      [ -n "$_cf_p" ] || continue
      _cf_i=$((_cf_i + 1))
      if [ $((_cf_i % 20)) -eq 0 ]; then
        task_state running clean-files "$(( 20 + _cf_i * 70 / _cf_den ))" "清理分类文件 $_cf_i/$_cf_tot"
      fi
      if file_clean_one "$_cf_p"; then
        FILE_FREED=$((FILE_FREED + FILE_FREED_ONE)); FILE_COUNT=$((FILE_COUNT + 1))
      fi
    done < "$_cf_list"
    rm -f "$_cf_rows" "$_cf_list" 2>/dev/null
  fi
  echo ok=1
  echo "freed=$FILE_FREED"
  echo "count=$FILE_COUNT"
}

cmd_file_req_reset() {
  : > "$DATA/file_req.txt" 2>/dev/null
  echo ok=1
}
cmd_file_req_add() {
  _b64=${1:-}
  if [ -z "$_b64" ]; then echo ok=0; echo "err=空数据"; return; fi
  if printf '%s' "$_b64" | bb base64 -d >> "$DATA/file_req.txt" 2>/dev/null; then
    echo ok=1
  else
    echo ok=0; echo "err=解码失败"
  fi
}

_worker_main() {
  WORKER_KIND=${1:-}
  shift 2>/dev/null
  echo "$$" > "$TASK_LOCK" 2>/dev/null
  trap 'rm -f "$TASK_LOCK" "$TASK_OUT.tmp.$$" "$DATA"/.installed.$$ "$DATA"/.res.$$ "$DATA"/.res.$$.s "$DATA"/.sys.$$ "$DATA"/.targets.$$ "$DATA"/.frows.$$ "$DATA"/.fstat.$$ "$DATA"/.ff.$$ "$DATA"/.flist.$$ "$DATA"/.fsort.$$ "$DATA"/.fcats.$$ 2>/dev/null' 0
  WORKER_MODE=1
  case "$WORKER_KIND" in
    scan-files)
      scan_files_worker
      ;;
    clean-files)
      task_state running clean-files 10 "准备清理文件"
      clean_files_impl "$@" > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    scan)
      _mode="user"
      for _a in "$@"; do
        case "$_a" in mode=*) _mode=${_a#mode=} ;; esac
      done
      scan_worker "$_mode"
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
    clean-module-cand)
      task_state running clean-module-cand 30 "清理模块残留"
      cmd_clean_module_cand "$@" > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    clean-lowlevel)
      task_state running clean-lowlevel 30 "清理底层垃圾"
      cmd_clean_lowlevel > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    check-update)
      task_state running check-update 40 "检查更新中"
      cmd_update_check > "$TASK_OUT.tmp.$$" 2>/dev/null
      _finish_worker
      ;;
    do-update)
      task_state running do-update 30 "下载并更新中"
      cmd_update_install "${1:-}" > "$TASK_OUT.tmp.$$" 2>/dev/null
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
    list-apps) shift; cmd_list_apps "${1:-user}" ;;
    app-info) shift; cmd_app_info "${1:-}" ;;
    clean-app) shift; cmd_clean_app "$@" ;;
    list-residual) cmd_list_residual ;;
    clean-residual) shift; cmd_clean_residual "${1:-}" ;;
    list-modules) cmd_list_modules ;;
    clean-module-junk) cmd_clean_module_junk ;;
    clean-module-cand) shift; cmd_clean_module_cand "${1:-}" ;;
    list-lowlevel) cmd_list_lowlevel ;;
    clean-lowlevel) cmd_clean_lowlevel ;;
    clean-all) shift; cmd_clean_all "$@" ;;
    get-opts) cmd_get_opts ;;
    set-opt) shift; cmd_set_opt "${1:-}" "${2:-}" ;;
    check-update) cmd_update_check ;;
    do-update) shift; cmd_update_install "${1:-}" ;;
    task-start) shift; cmd_task_start "$@" ;;
    task-status) cmd_task_status ;;
    task-result) cmd_task_result ;;
    scan-cache) [ -s "$SCAN_CACHE" ] && cat "$SCAN_CACHE" ;;
    file-req-reset) cmd_file_req_reset ;;
    file-req-add) shift; cmd_file_req_add "${1:-}" ;;
    _worker) shift; _worker_main "$@" ;;
    *) echo ok=0; echo "err=未知命令" ;;
  esac
}
_main "$@"
exit 0
