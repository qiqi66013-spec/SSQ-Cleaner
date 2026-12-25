SSQ清理 v2.0（含热修 p4~p6 全部改动）
作者：声声柒

功能：
- 全局瘦身（主按钮）：一键清完所有没用的东西
  · 应用缓存 / code_cache / WebView 缓存 / 外部缓存 / 日志与临时文件 / 缩略图
  · 应用插件与离线缓存：files/offlineX、plugins、ZRes、minigame、qzonepic、emoji、bdp、
    luckycat_gecko_root_dir、StarkContainer、Pitaya、tinker、app_xweb_data，以及白名单内的
    app_* 插件/资源/WebView 缓存（app_plugins*、app_webview*、app_tbs*/app_xwalk*、app_reactnative* 等）
  · 终端 rootfs 缓存：MelonCode 的 debian/alpine 与 DSH 的 rootfs 下 tmp、var/cache、
    ~/.cache、~/.npm、~/.bun、~/.gradle/caches（保留 workspace 与 ~/.dsh 用户数据）
  · Android/data 外部缓存：*/cache 与 */files/cache
  · 卸载残留（内部数据、设备加密数据、Android/data、Android/obb、Android/media、/data/app 孤儿目录、/sdcard 包名目录）
  · 损坏模块目录（/data/adb/modules 下缺 module.prop 的目录）
  · 底层 / 内核垃圾：ANR、tombstone、DropBox、系统日志、mdlog、bt_log、bootchart、dumpsys、
    /data/cache、/data/vendor/log、/data/core、appCrashes、dumpstate、媒体缩略图、
    /data/adb/ksu/log（KernelSU/内核日志）、/data/debuglogger（ramoops）、/data/ramdump、
    /data/vendor/aee_exp、/data/aee_exp、/data/vendor/core、/data/vendor/dumpsys、
    /data/vendor/camera_dump / camera_remote_dump / cam_alog / cam_ulog、connsyslog、/data/vendor/battery 日志、
    /data/oplus/heapdump、mac-dfm-*cache、/data/misc/bluetooth/logs、cached_hci、/data/persist_log、
    /data/oplusbootstats、/data/local/tmp（整目录清空）、/data/ota_package/OTA、/data/gsi/ota、
    /storage/emulated/0/.FileManagerRecycler、MT2/.recycle
  · 共享存储垃圾文件：*.apk/apks/apkm/xapk、*.log*、*.tmp、*.dmp、*.part、*.crdownload、
    *.downloading、*.hprof、*.stackdump（跳过 Android/ 与隐藏目录），以及空目录
  · 收尾：pm trim-caches 1024G 回收全应用缓存；清空 logcat；释放内核缓存
- 单应用深度清理：点击应用查看明细并清理；保留登录账号、聊天记录与应用数据（不执行 pm clear）。
- 卸载残留：逐项或全部清理。
- 模块残留：自动清理损坏模块目录；「疑似旧模块 / 脚本数据」（/data/adb 下无对应已装模块且未被脚本引用）
  与「已停用应用（≥100MB）」仅列出、手动确认后清理，不参与全局瘦身。
- UI：折叠卡片式布局（手风琴），展开状态本地记忆；操作全部走后台 worker，界面不卡。
- 热修：设置里「检查热修」，打开页面后也会自动检查。清单 cleaner-hotfix.json → 校验 SHA-256 →
  备份到 /data/adb/ssq_cleaner/hotfix-backup/ → 热替换 webui.sh / webroot/*，刷新页面即生效。
- 设置：清理外部缓存 / 清理日志与临时文件 / 单应用清理前停止应用，恢复默认。
- 无开机脚本、无常驻进程；卸载自清理（uninstall.sh 删除 /data/adb/ssq_cleaner 与临时文件）。

使用：
KernelSU 管理器 -> 模块 -> SSQ清理 -> WebUI。

v1.1：后台异步任务引擎（扫描/清理不卡界面、带进度），扫描缓存秒显，版本更新直达官网下载。
v1.2：修复按钮事件未绑定；脚本异常时界面顶部显示错误横幅。
v1.3：新增跟随系统主题开关。
v2.0：新增「全局瘦身」；界面折叠重排；移除文件清理、版本更新、加入频道、跟随主题等低频功能；
      批量 du 统计（单应用扫描从每应用 30+ 次 fork 降到 1 次 du）；热修机制；
      修复其他模块数据被误判为「疑似残留」的冲突；修复主题切换 toast 失效。
v2.0 热修 p4~p6（已合入本发布包）：加入应用插件/离线缓存、终端 rootfs 缓存、Android/data 缓存、
      内核与系统扩展日志、/data/local/tmp、OTA 包、gsi/ota、回收站、共享存储全盘垃圾文件、
      pm trim-caches；新增旧模块/脚本数据与停用应用的手动确认清理；修复任务结果临时文件名 $$ 被吞。
