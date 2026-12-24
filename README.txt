SSQ清理 v1.3
作者：声声柒

功能：
- 单应用深度清理：清理缓存、code_cache、WebView 缓存、外部缓存、日志/临时文件、缩略图；保留登录账号、聊天记录、应用数据（不执行 pm clear）。
- 卸载残留：清理已卸载应用在内部数据、设备加密数据、Android/data、Android/obb、Android/media 下的残留。
- 模块残留：只清理真正损坏（缺 module.prop）的 KernelSU 模块目录；不动 modules_update（待生效更新）与 remove（待卸载）标记模块。带高置信特征的已卸载模块数据目录仅手动确认清理。
- 文件清理：分类扫描共享存储中的 图片 / 视频 / 大文件（≥100MB） / 压缩包 / 文档 / 安装包；跳过 Android/ 与隐藏目录；Top100 文件列表手动勾选删除，或按分类全部删除；不参与全局清理。
- 底层垃圾：清理 ANR、tombstone、DropBox、系统日志、dmesg/mdlog、dumpsys、/data/cache、/data/vendor/log、/data/local/tmp 下日志/临时文件，并清空 logcat 缓冲区。
- 全局清理：一次完成以上全部项目（保留账号与聊天记录）。
- 版本更新：点击按钮直接打开官网下载页 https://qiqi66013-spec.github.io/ClickFloat/#ssqcleaner 。
- 加入频道：Telegram @SSQDL。
- 卸载自清理：uninstall.sh 删除 /data/adb/ssq_cleaner 与本模块临时文件，模块本身无开机脚本、无常驻进程。

使用：
KernelSU 管理器 -> 模块 -> SSQ清理 -> WebUI。

v1.1：后台异步任务引擎（扫描/清理不卡界面、带进度），扫描缓存秒显，应用详情零等待；残留扫描批量比对提速；版本更新直达官网下载。

v1.2：修复「版本更新 / 加入频道 / 文件清理」按钮事件未绑定的问题（函数定义位置错位导致 bindEvents 中断）；脚本异常时界面顶部显示错误横幅。

v1.3：新增「跟随系统主题」开关，界面随系统浅色/深色模式实时切换。
