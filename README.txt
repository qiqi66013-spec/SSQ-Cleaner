SSQ清理 v2.0
作者：声声柒

功能：
- 全局瘦身（主按钮）：一键清完所有没用的东西
  · 应用缓存 / code_cache / WebView 缓存 / 外部缓存 / 日志与临时文件 / 缩略图
  · 卸载残留（内部数据、设备加密数据、Android/data、Android/obb、Android/media、/data/app 孤儿目录）
  · 损坏模块目录（/data/adb/modules 下缺 module.prop 的目录）
  · 底层垃圾（ANR、tombstone、DropBox、系统日志、mdlog、bt_log、bootchart、dumpsys、
    /data/cache、/data/vendor/log、/data/core、appCrashes、dumpstate、媒体缩略图、
    /data/local/tmp 与 Download 下的日志/临时文件；清空 logcat 并释放内核缓存）
  · 共享存储安装包（apk/apks/apkm/xapk）与空目录（跳过 Android/ 与隐藏目录）
- 单应用深度清理：点击应用查看明细并清理；保留登录账号、聊天记录与应用数据（不执行 pm clear）。
- 卸载残留：逐项或全部清理。
- 模块残留：只清理损坏模块目录；已安装模块、modules_update 待生效更新、remove 待卸载标记、
  以及其他模块的数据目录（如 /data/adb/<模块名>）一律不碰。
- 底层垃圾：逐项展示并可单独清理。
- UI：折叠卡片式布局（手风琴），展开状态本地记忆；操作全部走后台 worker，界面不卡。
- 热修：设置里「检查热修」，也可在打开页面后自动检查。清单 cleaner-hotfix.json →
  校验 SHA-256 → 备份到 /data/adb/ssq_cleaner/hotfix-backup/ → 热替换 webui.sh / webroot/*，
  不用重装、不用重启，刷新页面即生效。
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
