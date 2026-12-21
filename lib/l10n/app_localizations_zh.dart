// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get local => '本地';

  @override
  String get cloud => '云端';

  @override
  String get sync => '同步';

  @override
  String get cloudSync => '云端同步';

  @override
  String get localFolder => '本地相册';

  @override
  String get cloudStorage => '云端设置';

  @override
  String get backgroundSync => '后台同步';

  @override
  String get notSync => '张照片尚未同步';

  @override
  String get unsynchronizedPhotos => '未同步照片';

  @override
  String get date => '日期';

  @override
  String get delete => '删除';

  @override
  String get photos => '照片';

  @override
  String get deleteThisPhoto => '删除这张照片?';

  @override
  String get deleteThisPhotos => '删除选中的照片?';

  @override
  String get cantBeUndone => '该操作无法撤销';

  @override
  String get download => '下载';

  @override
  String get upload => '上传';

  @override
  String get success => '成功';

  @override
  String get pics => '照片';

  @override
  String get choose => '选择';

  @override
  String get stop => '停止';

  @override
  String get uploading => '上传中';

  @override
  String get downloading => '下载中';

  @override
  String get uploadFailed => '上传失败';

  @override
  String get uploaded => '已上传';

  @override
  String get notUploaded => '未上传';

  @override
  String get chooseAlbum => '选择相册';

  @override
  String get storageSetting => '网络储存设置';

  @override
  String get remoteStorageType => '网络储存类型';

  @override
  String get samvbaServerAddress => 'Samba服务器地址';

  @override
  String get username => '用户名';

  @override
  String get password => '密码';

  @override
  String get share => '分享';

  @override
  String get rootPath => '储存根目录(照片会储存在该目录下)';

  @override
  String get optional => '可选';

  @override
  String get testStorage => '测试连接';

  @override
  String get save => '保存';

  @override
  String get enableBackgroundSync => '启用后台同步';

  @override
  String get syncOnlyOnWifi => '仅在连接WIFI时同步';

  @override
  String get syncInterval => '同步间隔';

  @override
  String get minite => '分钟';

  @override
  String get hour => '小时';

  @override
  String get day => '天';

  @override
  String get week => '周';

  @override
  String get month => '月';

  @override
  String get year => '年';

  @override
  String get chineseday => '日';

  @override
  String get yes => '确认';

  @override
  String get cancel => '取消';

  @override
  String get permissionDenied => '权限不足';

  @override
  String get setLocalFirst => '请先设置本地相册';

  @override
  String get downloadFailed => '下载失败';

  @override
  String get storageNotSetted => '网络储存未配置,请先配置网络储存';

  @override
  String get successfullyUpload => '成功上传';

  @override
  String get testSuccess => '连接成功,请点击保存';

  @override
  String get connectFailed => '连接失败';

  @override
  String get selectRoot => '选择根目录';

  @override
  String get currentPath => '当前目录';

  @override
  String get refreshingPleaseWait =>
      '正在交叉对比你本地和云端的照片,首次运行或数量较多可能耗时较久,请耐心等待......';

  @override
  String get setRemoteStroage => '请先点击云端设置设置网络储存';

  @override
  String get needPermision => '需要访问相册的权限';

  @override
  String get gotoSystemSetting => '浏览系统相册需要授予相册访问权限,如有需要请转至系统设置授予相册的权限';

  @override
  String get openSetting => '打开设置';

  @override
  String get advancedSetting => '高级设置';

  @override
  String get goToSet => '去设置';

  @override
  String get streamFallbackDownload => '流式播放失败,正在下载后播放';

  @override
  String get dataDirWarning => '修改目录结构只会改变以后上传的文件，不会对已上传的文件进行修改';

  @override
  String get dirType01 => '按日期多层级';

  @override
  String get dirType02 => '按日期单层级';

  @override
  String get tapToSet => '点击设置';

  @override
  String get longPressToCancel => '长按取消设置';

  @override
  String get jumpTo => '快速定位到';

  @override
  String get jumpToByDate => '按日期定位';

  @override
  String get onlyCamera => '仅相机拍摄';

  @override
  String get unlockAllAdvancedFeatures => '解锁所有高级功能';

  @override
  String get browseInRecents => '请在Recents中浏览';

  @override
  String get failedTooMany => '失败次数过多, 已暂停同步';

  @override
  String get refreshing => '获取照片中,请耐心等待...';

  @override
  String get settings => '设置';

  @override
  String get desktopStorageSettingDesc => '设置网络储存来浏览你用wdFotos备份的照片';

  @override
  String get zoomIn => '放大视图';

  @override
  String get zoomOut => '缩小视图';

  @override
  String get about => '应用信息';

  @override
  String get appVersion => '应用版本';

  @override
  String get releaseStorage => '释放储存空间';

  @override
  String get deleteSynced => '删除已同步的照片';

  @override
  String get youHaveSynced => '您已经同步了';

  @override
  String get photosInCloud => '张照片或视频';

  @override
  String get canDeleteNow => '现在可以删除它们以节省空间';

  @override
  String get canBrowserAnyTime => '您可以随时在云端储存中以原画质浏览它们';

  @override
  String get pleaseConfirmBeforeDelete => '请您务必确认你已经在云端储存中备份了这些照片,否则删除后将无法恢复';

  @override
  String get installHEVCExtention =>
      '如果HEIC或HEVC格式无法正常显示，请在Microsoft Store安装\"HEVC 视频扩展\"';

  @override
  String get openMSStore => '安装';

  @override
  String get clearCache => '清除缓存';

  @override
  String get clearCacheDescription => '此操作只会清除图片缓存,不会删除你的任何配置,确认清除缓存?';

  @override
  String get clearCacheSuccess => '清除缓存成功';

  @override
  String get clearCacheFailed => '清除缓存失败';

  @override
  String get offline => '离线';

  @override
  String get noLocalPhotos => '未找到照片';

  @override
  String get noCloudPhotos => '无云端照片';

  @override
  String get refreshUnsynchronizedPhotos => '刷新未同步照片';

  @override
  String get onboardingWelcome => '欢迎使用 wdFotos';

  @override
  String get onboardingWelcomeDesc => '你的无服务端照片同步工具';

  @override
  String get onboardingSyncTitle => '同步到你的存储';

  @override
  String get onboardingSyncDesc => '支持 SMB、WebDAV 和 NFS，照片按日期自动组织';

  @override
  String get onboardingPrivacyTitle => '你的数据你做主';

  @override
  String get onboardingPrivacyDesc => '无服务器、无数据库，文件直接存储在你的网络存储中';

  @override
  String get onboardingSkip => '跳过';

  @override
  String get onboardingNext => '下一步';

  @override
  String get onboardingGetStarted => '开始使用';

  @override
  String get onboardingPermissionTitle => '需要相册访问权限';

  @override
  String get onboardingPermissionDesc => 'wdFotos 需要访问你的相册以浏览和同步照片';

  @override
  String get onboardingGrantPermission => '授予权限';

  @override
  String get onboardingLater => '稍后设置';

  @override
  String get onboardingStorageTitle => '设置云端存储（可选）';

  @override
  String get onboardingStorageDesc => '你现在可以设置或稍后在设置中配置';

  @override
  String get onboardingSetupStorage => '设置存储';

  @override
  String get onboardingComplete => '完成';

  @override
  String get settingsBasic => '基础';

  @override
  String get settingsUtilities => '实用工具';

  @override
  String get monthlyPlan => '月订阅';

  @override
  String get yearlyPlan => '年订阅';

  @override
  String get lifetimePlan => '终身买断';

  @override
  String perMonth(Object price) {
    return '$price/月';
  }

  @override
  String perYear(Object price) {
    return '$price/年';
  }

  @override
  String get oneTime => '一次付费';

  @override
  String savePercent(Object percent) {
    return '省 $percent%';
  }

  @override
  String get recommended => '推荐';

  @override
  String get bestValue => '最划算';

  @override
  String get mostFlexible => '最灵活';

  @override
  String get subscribe => '订阅';

  @override
  String get termsOfUse => '使用条款';

  @override
  String get iosBackgroundSyncDescription => 'iOS 后台同步由系统在充电时自动调度，无需手动设置间隔';

  @override
  String get notificationDenied => '通知权限未开启，同步正常但无提醒';

  @override
  String get backgroundRefreshDisabledTitle => '后台 App 刷新已关闭';

  @override
  String get backgroundRefreshDisabledDesc =>
      '后台同步将无法触发。请到 设置 -> wdFotos 开启后台 App 刷新，再到 设置 -> 通用 -> 后台 App 刷新 确认全局开启';

  @override
  String get backgroundRefreshDisabledAction => '打开 wdFotos 设置';

  @override
  String get bgSyncSuccessNotificationTitle => 'wdFotos 后台同步';

  @override
  String bgSyncSuccessNotificationBody(int count) {
    return '成功同步 $count 张照片';
  }

  @override
  String bgSyncSuccessNotificationBodyWithFailures(int succeeded, int failed) {
    return '成功同步 $succeeded 张照片（$failed 张失败）';
  }

  @override
  String get log => '日志';

  @override
  String get copiedToClipboard => '已复制到剪贴板';

  @override
  String get skipTlsVerification => '跳过 TLS 证书验证';

  @override
  String get skipTlsWarning => '⚠️ 跳过验证有安全风险';

  @override
  String get notImplemented => '未实现';
  @override
  String get viewMode => "观看模式";
  @override
  String get viewModeMobile => "手机";
  @override
  String get viewModeTv => "Android TV";
  @override
  String get notifications => "通知";
  @override
  String get notificationsDesc => "在通知中显示同步进度";
  @override
  String get gridColumnsLocal => "每行图片数（本地）";
  @override
  String get gridColumnsCloud => "每行图片数（云端）";
  @override
  String get exportConfig => "导出当前配置";
  @override
  String get importConfig => "导入配置";
  @override
  String get exportConfigDesc => "将设置、云存储和路径保存到 JSON 文件。不包含密码和 Telegram 令牌：它们保存在设备的安全存储中";
  @override
  String get exportConfigDone => "配置已导出";
  @override
  String get importConfigDone => "配置已导入";
  @override
  String get storages => "存储";
  @override
  String get addStorage => "添加存储";
  @override
  String get defaultStorage => "默认";
  @override
  String get setAsDefault => "设为默认";
  @override
  String get storageName => "名称";
  @override
  String get viewStorage => "正在显示的云";
  @override
  String get syncSettings => "同步设置";
  @override
  String get syncingNotification => "正在同步照片";
  @override
  String get syncCompleteNotification => "同步完成";
  @override
  String get deleteStorage => "删除存储";
  @override
  String get editStorage => "编辑存储";
  @override
  String get urlWithRootPath => "URL（可包含根路径，例如 https://server:5005/photos）";
  @override
  String get encryption => "加密";
  @override
  String get encryptionDesc => "上传前在手机上用 AES-256-GCM 加密照片和视频。密码永不离开设备；丢失后无法恢复加密文件";
  @override
  String get encryptionPassword => "加密密码";
  @override
  String get parallelUploads => "并行上传";
  @override
  String get syncFilters => "同步过滤器";
  @override
  String get filterAll => "全部";
  @override
  String get filterPhotos => "仅照片";
  @override
  String get filterVideos => "仅视频";
  @override
  String get syncFromDate => "起始日期";
  @override
  String get syncToDate => "结束日期";
  @override
  String get clearDates => "清除日期";
  @override
  String get viewStyle => '视图样式';

  @override
  String get gridView => '网格';

  @override
  String get mosaicView => '瀑布流';

  @override
  String get home => '首页';

  @override
  String get memories => '回忆';

  @override
  String get pinned => '已置顶';

  @override
  String get albums => '相册';

  @override
  String get today => '今天';

  @override
  String get thisWeek => '本周';

  @override
  String get recent => '最近';

  @override
  String get calendarView => '日历';

  @override
  String get pin => '置顶';

  @override
  String get unpin => '取消置顶';

  @override
  String get encryptPhoto => '加密';

  @override
  String get select => '选择';

  @override
  String get newAlbum => '新建相册';

  @override
  String get albumName => '相册名称';

  @override
  String get create => '创建';

  @override
  String get addToAlbum => '添加到相册';

  @override
  String get deleteAlbum => '删除相册';

  @override
  String get noPinned => '没有置顶照片。长按照片并选择置顶。';

  @override
  String get photosCount => '张照片';


  @override
  String get themeMode => "主题";

  @override
  String get themeLight => "浅色";

  @override
  String get themeDark => "深色";

  @override
  String get themeAmoled => "AMOLED";

  @override
  String get accentColor => "强调色";

  @override
  String get showEncryptedAlways => "始终显示加密文件";

  @override
  String get showEncryptedAlwaysDesc => "关闭时，加密文件仅在“仅加密文件”中显示";

  @override
  String get onlyEncrypted => "仅加密文件";

  @override
  String get noEncryptedPhotos => "没有加密照片";

  @override
  String get encryptCloudHint => "已在云端：请从本地加密上传";

  @override
  String get showStorageTags => "将存储位置显示为标签";

  @override
  String get telegram => "Telegram";

  @override
  String get telegramDesc => "使用你自己的机器人将照片和视频以原始质量上传到 Telegram 聊天或主题";

  @override
  String get telegramBotToken => "机器人令牌";

  @override
  String get telegramChatId => "Chat ID";

  @override
  String get telegramTopicId => "主题/话题 ID（可选）";

  @override
  String get telegramEncryptByDefault => "上传前加密";

  @override
  String get telegramEncryptDesc => "使用你的加密密码进行 AES-256-GCM 加密。默认开启；仅在需要明文上传时关闭";

  @override
  String get telegramPlainWarning => "未加密：任何能访问该聊天的人都能看到你的照片明文";

  @override
  String get telegramWebDavBackup => "在你的 WebDAV 上备份历史记录（JSON）";

  @override
  String get telegramWebDavUrl => "JSON 文件或其文件夹的 WebDAV URL";

  @override
  String get telegramDeviceName => "此设备名称";

  @override
  String get telegramTestConnection => "测试连接";

  @override
  String get telegramConnectionOk => "连接正常";

  @override
  String get telegramUploadAll => "将全部内容同步到 Telegram";

  @override
  String get telegramUploadNew => "仅将新内容上传到 Telegram";

  @override
  String get uploadToTelegram => "上传到 Telegram";

  @override
  String get telegramHistory => "Telegram 历史记录";

  @override
  String get telegramNoHistory => "历史记录中尚无 Telegram 上传";

  @override
  String get telegramNotConfigured => "请先设置 Telegram 机器人令牌和 Chat ID";

  @override
  String get telegramNeedPassword => "加密已开启但未设置加密密码：上传前请在设置中填写";

  @override
  String get telegramSaved => "Telegram 已保存";

  @override
  String get telegramUploading => "正在上传到 Telegram";

  @override
  String get telegramDone => "Telegram：已上传 / 已跳过 / 失败";

  @override
  String get telegramEncrypted => "已加密";

  @override
  String get telegramPlain => "明文";

  @override
  String get telegramRefreshHistory => "从 WebDAV 刷新历史记录";

  @override
  String get telegramClientTitle => "Telegram 账户（客户端，最高 2 GB）";

  @override
  String get telegramClientDesc => "使用手机号和 Telegram 验证码登录，如官方应用一样。每个文件最高可上传 2 GB，不受机器人 50 MB 限制。在 my.telegram.org 创建 api_id 和 api_hash；仅保存在此设备上";

  @override
  String get telegramApiId => "api_id";

  @override
  String get telegramApiHash => "api_hash";

  @override
  String get telegramPhone => "手机号（含区号，如 +34…）";

  @override
  String get telegramConnect => "连接账户";
  String get telegramConnecting => "正在连接 Telegram…";
  String get telegramMissingClientFields => "缺少 api_id、api_hash 或电话号码。请在 my.telegram.org 创建 api_id 和 api_hash，并填写三个字段。";

  @override
  String get telegramCode => "Telegram 验证码";

  @override
  String get telegramSendCode => "发送验证码";

  @override
  String get telegramPassword2fa => "两步验证密码";

  @override
  String get telegramLogout => "退出账户登录";

  @override
  String get telegramSessionReady => "已登录：将使用你的账户上传（最高 2 GB）";

  @override
  String get telegramSessionClosed => "未登录账户：将使用机器人上传（50 MB）";

  @override
  String get telegramWaitCode => "Telegram 已发送验证码：在此输入";

  @override
  String get telegramWaitPassword => "你的账户需要两步验证密码";

  @override
  String get telegramDestination => "Telegram 上传目标";
  @override
  String get telegramSearchDestination => "搜索群组或频道";
  @override
  String get telegramSavedMessages => "收藏夹";
  @override
  String get telegramKindGroup => "群组";
  @override
  String get telegramKindChannel => "频道";
  @override
  String get telegramKindPrivate => "私聊";
  @override
  String get exportFullBackup => "导出完整加密备份";
  @override
  String get exportFullBackupDesc => "将全部设置、云、密钥、历史记录和 Telegram 会话保存在带密码加密的 .wdfotos 文件中，重装时无需重新登录";
  @override
  String get importFullBackup => "导入完整加密备份";
  @override
  String get importFullBackupDesc => "恢复 .wdfotos 文件中的全部内容，包括 Telegram 会话";
  @override
  String get backupPassword => "备份密码";
  @override
  String get backupWarning => "此文件等同于对你的 Telegram 账户和云的完全访问权限。请像密码一样保管，不要分享。";
  @override
  String get backupFailed => "备份失败（密码错误？）";

  @override
  String get sectionsView => "分区";

  @override
  String get telegramRecentChats50 => "最近使用的 50 个频道、群组和用户";
  @override
  String get telegramShowAllChats => "查看全部";
  @override
  String get telegramShowAllChatsDesc => "频道、群组和聊天的完整列表（较慢）";
  @override
  String get telegramPushWebDavIndex => "将索引上传到 WebDAV";
  @override
  String get telegramWebDavNotConfigured => "尚未为 Telegram 索引配置 WebDAV：请填写 WebDAV 地址";
  @override
  String get telegramWebDavPushOk => "索引已上传到 WebDAV";
  @override
  String get telegramWebDavPushFailed => "无法将索引上传到 WebDAV";
  @override
  String get telegramDownloading => "正在从 Telegram 下载";
  @override
  String get telegramDownloadUnavailable => "无法从 Telegram 下载原文件";
  @override
  String get telegramDecryptFailed => "无法解密：加密密码不匹配或文件已损坏";
  @override
  String get swipeDelete => "滑动删除";
  @override
  String get swipeKeep => "保留";
  @override
  String get swipeUndo => "撤销";
  @override
  String get swipeHint => "左滑删除，右滑保留";
  @override
  String get swipeEmpty => "这里没有可查看的内容";
  @override
  String swipeProgress(int current, int total) => "$current / $total";
  @override
  String swipeToDelete(int count) => "待删除 $count";
  @override
  String swipeKept(int count) => "已保留 $count";
  @override
  String swipeSpaceToFree(String size) => "可释放 $size";
  @override
  String swipeConfirmTitle(int count) => "删除 $count 项？";
  @override
  String swipeConfirmBody(String size) => "将释放约 $size。此操作无法撤销。";
  @override
  String get swipeDiscardAndExit => "不删除并退出";
  @override
  String swipeDeleteNow(int count) => "删除 $count";
  @override
  String get swipeDeleting => "正在删除…";
  @override
  String get swipeDoneTitle => "查看完成";
  @override
  String swipeMarkedSummary(int kept, int marked, String size) => "已保留：$kept · 待删除：$marked · 可释放空间：$size";
  @override
  String swipeSummary(int kept, int deleted, String size) => "已保留：$kept · 已删除：$deleted · 已释放空间：$size";
  @override
  String swipeDeleteFailed(int count) => "$count 项无法删除";
  @override
  String get swipeVideoPlayFailed => "无法播放视频";
  @override
  String get swipeClose => "关闭";
  @override
  String get cloudSourceTelegram => "Telegram";

  @override
  String get telegramNoHistoryHint => "这里只会显示你通过本应用上传到 Telegram 的照片和视频，并附带缩略图。";


  @override
  String get telegramDiagEntries => "索引中的条目";

  @override
  String get telegramDiagPreviews => "此设备上的预览";

  @override
  String get telegramDiagRegenerating => "正在重新生成预览…";

  @override
  String get telegramRebuildIndex => "从 Telegram 重建索引";
}
