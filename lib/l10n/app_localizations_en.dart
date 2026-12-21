// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get local => 'Local';

  @override
  String get cloud => 'Cloud';

  @override
  String get sync => 'Sync';

  @override
  String get cloudSync => 'Cloud sync';

  @override
  String get localFolder => 'Local folder';

  @override
  String get cloudStorage => 'Cloud storage';

  @override
  String get backgroundSync => 'Auto Sync';

  @override
  String get notSync => 'not sync';

  @override
  String get unsynchronizedPhotos => 'Unsynchronized photos';

  @override
  String get date => 'Date';

  @override
  String get delete => 'Delete';

  @override
  String get photos => 'photos';

  @override
  String get deleteThisPhoto => 'Delete this photo?';

  @override
  String get deleteThisPhotos => 'Delete this photos?';

  @override
  String get cantBeUndone => 'This action can\'t be undone';

  @override
  String get download => 'Download';

  @override
  String get upload => 'Upload';

  @override
  String get success => 'success';

  @override
  String get pics => 'pics';

  @override
  String get choose => 'Choose';

  @override
  String get stop => 'Stop';

  @override
  String get uploading => 'Uploading';

  @override
  String get downloading => 'Downloading';

  @override
  String get uploadFailed => 'Upload failed';

  @override
  String get uploaded => 'Uploaded';

  @override
  String get notUploaded => 'Not uploaded';

  @override
  String get chooseAlbum => 'Choose album';

  @override
  String get storageSetting => 'Storage setting';

  @override
  String get remoteStorageType => 'Remote storage type';

  @override
  String get samvbaServerAddress => 'Samba server address';

  @override
  String get username => 'Username';

  @override
  String get password => 'Password';

  @override
  String get share => 'Share';

  @override
  String get rootPath => 'Root path(Your photos will be uploaded to this path)';

  @override
  String get optional => 'optional';

  @override
  String get testStorage => 'Test storage';

  @override
  String get save => 'Save';

  @override
  String get enableBackgroundSync => 'Enable background sync';

  @override
  String get syncOnlyOnWifi => 'Sync only on WIFI';

  @override
  String get syncInterval => 'Sync interval';

  @override
  String get minite => 'minite';

  @override
  String get hour => 'hour';

  @override
  String get day => 'day';

  @override
  String get week => 'week';

  @override
  String get month => 'month';

  @override
  String get year => 'year';

  @override
  String get chineseday => '';

  @override
  String get yes => 'Yes';

  @override
  String get cancel => 'Cancel';

  @override
  String get permissionDenied => 'Permission denied';

  @override
  String get setLocalFirst => 'Please set local folder first';

  @override
  String get downloadFailed => 'Download failed';

  @override
  String get storageNotSetted =>
      'Remote storage is not setted,please set it first';

  @override
  String get successfullyUpload => 'Successfully upload';

  @override
  String get testSuccess => 'Test success,you can save now';

  @override
  String get connectFailed => 'Storage connection failed';

  @override
  String get selectRoot => 'Select root path';

  @override
  String get currentPath => 'Current path';

  @override
  String get refreshingPleaseWait =>
      'Comparing your local and cloud photos, the process may take longer if it\'s the first time running or if there are a large number of photos. Please be patient and wait.......';

  @override
  String get setRemoteStroage => 'Please set cloud storage first';

  @override
  String get needPermision => 'Need permission to access photos';

  @override
  String get gotoSystemSetting =>
      'To browse the system album, you need to grant access permissions to the photo library. If necessary, please go to system settings to grant permission for accessing the photo library.';

  @override
  String get openSetting => 'Open settings';

  @override
  String get advancedSetting => 'Advanced';

  @override
  String get goToSet => 'Go to set';

  @override
  String get streamFallbackDownload =>
      'Streaming failed, downloading for playback';

  @override
  String get dataDirWarning =>
      'Modifying the directory structure will only change files uploaded in the future, it will not modify files that have already been uploaded.';

  @override
  String get dirType01 => 'Multilevel by date';

  @override
  String get dirType02 => 'Single level by date';

  @override
  String get tapToSet => 'Tap to set';

  @override
  String get longPressToCancel => 'Long press to cancel';

  @override
  String get jumpTo => 'Jump to';

  @override
  String get jumpToByDate => 'Jump to';

  @override
  String get onlyCamera => 'Only camera';

  @override
  String get unlockAllAdvancedFeatures => 'Unlock all features';

  @override
  String get browseInRecents => 'You can browse in recents';

  @override
  String get failedTooMany => 'Failed too many times,stop syncing';

  @override
  String get refreshing => 'Refreshing photos,please wait...';

  @override
  String get settings => 'Settings';

  @override
  String get desktopStorageSettingDesc =>
      'Set up network storage to browse the photos you\'ve backed up using wdFotos';

  @override
  String get zoomIn => 'Zoom in';

  @override
  String get zoomOut => 'Zoom out';

  @override
  String get about => 'About';

  @override
  String get appVersion => 'App version';

  @override
  String get releaseStorage => 'Release storage';

  @override
  String get deleteSynced => 'Delete synced photos';

  @override
  String get youHaveSynced => 'You have synced';

  @override
  String get photosInCloud => 'photos or videos';

  @override
  String get canDeleteNow => 'You can now delete them to save space';

  @override
  String get canBrowserAnyTime =>
      'You can browse them in original quality in cloud storage at any time';

  @override
  String get pleaseConfirmBeforeDelete =>
      'Please make sure you have backed up these photos in cloud storage before deleting them, otherwise they will not be recoverable after deletion';

  @override
  String get installHEVCExtention =>
      'If HEIC or HEVC formats cannot be displayed correctly, please install \"HEVC Video Extension\" in the Microsoft Store';

  @override
  String get openMSStore => 'Install';

  @override
  String get clearCache => 'Clear cache';

  @override
  String get clearCacheDescription =>
      'This operation will only clear the image cache and will not delete any of your configurations. Are you sure you want to clear the cache?';

  @override
  String get clearCacheSuccess => 'Clear cache success';

  @override
  String get clearCacheFailed => 'Clear cache failed';

  @override
  String get offline => 'Offline';

  @override
  String get noLocalPhotos => 'No photos found';

  @override
  String get noCloudPhotos => 'No cloud photos';

  @override
  String get refreshUnsynchronizedPhotos => 'Refresh unsynchronized photos';

  @override
  String get onboardingWelcome => 'Welcome to wdFotos';

  @override
  String get onboardingWelcomeDesc => 'Your serverless photo sync tool';

  @override
  String get onboardingSyncTitle => 'Sync to your storage';

  @override
  String get onboardingSyncDesc =>
      'Supports SMB, WebDAV and NFS. Photos organized by date automatically';

  @override
  String get onboardingPrivacyTitle => 'Your data, your control';

  @override
  String get onboardingPrivacyDesc =>
      'No server, no database. Files stored directly in your network storage';

  @override
  String get onboardingSkip => 'Skip';

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingGetStarted => 'Get Started';

  @override
  String get onboardingPermissionTitle => 'Photo access needed';

  @override
  String get onboardingPermissionDesc =>
      'wdFotos needs access to your photo library to browse and sync photos';

  @override
  String get onboardingGrantPermission => 'Grant permission';

  @override
  String get onboardingLater => 'Set up later';

  @override
  String get onboardingStorageTitle => 'Set up cloud storage (optional)';

  @override
  String get onboardingStorageDesc => 'You can set up now or later in Settings';

  @override
  String get onboardingSetupStorage => 'Set up storage';

  @override
  String get onboardingComplete => 'Done';

  @override
  String get settingsBasic => 'Basic';

  @override
  String get settingsUtilities => 'Utilities';

  @override
  String get monthlyPlan => 'Monthly';

  @override
  String get yearlyPlan => 'Yearly';

  @override
  String get lifetimePlan => 'Lifetime';

  @override
  String perMonth(Object price) {
    return '$price/mo';
  }

  @override
  String perYear(Object price) {
    return '$price/yr';
  }

  @override
  String get oneTime => 'One-time';

  @override
  String savePercent(Object percent) {
    return 'Save $percent%';
  }

  @override
  String get recommended => 'Recommended';

  @override
  String get bestValue => 'Best value';

  @override
  String get mostFlexible => 'Most flexible';

  @override
  String get subscribe => 'Subscribe';

  @override
  String get termsOfUse => 'Terms of Use';

  @override
  String get iosBackgroundSyncDescription =>
      'iOS background sync is automatically scheduled by the system when charging, no manual interval setting required';

  @override
  String get notificationDenied =>
      'Notification permission not granted, sync works but no alerts';

  @override
  String get backgroundRefreshDisabledTitle => 'Background App Refresh is off';

  @override
  String get backgroundRefreshDisabledDesc =>
      'Background sync cannot be triggered. Please go to Settings -> wdFotos to enable Background App Refresh, then go to Settings -> General -> Background App Refresh to confirm it\'s enabled globally';

  @override
  String get backgroundRefreshDisabledAction => 'Open wdFotos Settings';

  @override
  String get bgSyncSuccessNotificationTitle => 'wdFotos Background Sync';

  @override
  String bgSyncSuccessNotificationBody(int count) {
    return 'Successfully synced $count photos';
  }

  @override
  String bgSyncSuccessNotificationBodyWithFailures(int succeeded, int failed) {
    return 'Successfully synced $succeeded photos ($failed failed)';
  }

  @override
  String get log => 'Log';

  @override
  String get copiedToClipboard => 'Copied to clipboard';

  @override
  String get skipTlsVerification => 'Skip TLS certificate verification';

  @override
  String get skipTlsWarning => '⚠️ Skipping verification is a security risk';

  @override
  String get notImplemented => 'Not implemented';
  @override
  String get viewMode => "Viewing mode";
  @override
  String get viewModeMobile => "Mobile";
  @override
  String get viewModeTv => "Android TV";
  @override
  String get notifications => "Notifications";
  @override
  String get notificationsDesc => "Show sync progress in a notification";
  @override
  String get gridColumnsLocal => "Images across (Local)";
  @override
  String get gridColumnsCloud => "Images across (Cloud)";
  @override
  String get exportConfig => "Export current configuration";
  @override
  String get importConfig => "Import configuration";
  @override
  String get exportConfigDesc => "Saves settings, clouds and paths to a JSON file. Passwords and the Telegram token are not included: they stay in the device secure store";
  @override
  String get exportConfigDone => "Configuration exported";
  @override
  String get importConfigDone => "Configuration imported";
  @override
  String get storages => "Storages";
  @override
  String get addStorage => "Add storage";
  @override
  String get defaultStorage => "Default";
  @override
  String get setAsDefault => "Use as default";
  @override
  String get storageName => "Name";
  @override
  String get viewStorage => "Cloud being shown";
  @override
  String get syncSettings => "Sync settings";
  @override
  String get syncingNotification => "Syncing photos";
  @override
  String get syncCompleteNotification => "Sync finished";
  @override
  String get deleteStorage => "Delete storage";
  @override
  String get editStorage => "Edit storage";
  @override
  String get urlWithRootPath => "URL (may include the root path, e.g. https://server:5005/photos)";
  @override
  String get encryption => "Encryption";
  @override
  String get encryptionDesc => "Encrypt photos and videos with AES-256-GCM on the phone before uploading. The password never leaves the device; if you lose it, encrypted files cannot be recovered";
  @override
  String get encryptionPassword => "Encryption password";
  @override
  String get parallelUploads => "Parallel uploads";
  @override
  String get syncFilters => "Sync filters";
  @override
  String get filterAll => "All";
  @override
  String get filterPhotos => "Photos only";
  @override
  String get filterVideos => "Videos only";
  @override
  String get syncFromDate => "From date";
  @override
  String get syncToDate => "To date";
  @override
  String get clearDates => "Clear dates";
  @override
  String get viewStyle => 'View style';

  @override
  String get gridView => 'Grid';

  @override
  String get mosaicView => 'Mosaic';

  @override
  String get home => 'Home';

  @override
  String get memories => 'Memories';

  @override
  String get pinned => 'Pinned';

  @override
  String get albums => 'Albums';

  @override
  String get today => 'Today';

  @override
  String get thisWeek => 'This week';

  @override
  String get recent => 'Recent';

  @override
  String get calendarView => 'Calendar';

  @override
  String get pin => 'Pin';

  @override
  String get unpin => 'Unpin';

  @override
  String get encryptPhoto => 'Encrypt';

  @override
  String get select => 'Select';

  @override
  String get newAlbum => 'New album';

  @override
  String get albumName => 'Album name';

  @override
  String get create => 'Create';

  @override
  String get addToAlbum => 'Add to album';

  @override
  String get deleteAlbum => 'Delete album';

  @override
  String get noPinned => 'No pinned photos. Long-press a photo and choose Pin.';

  @override
  String get photosCount => 'photos';


  @override
  String get themeMode => "Theme";

  @override
  String get themeLight => "Light";

  @override
  String get themeDark => "Dark";

  @override
  String get themeAmoled => "AMOLED";

  @override
  String get accentColor => "Accent colour";

  @override
  String get showEncryptedAlways => "Always show encrypted";

  @override
  String get showEncryptedAlwaysDesc => "When off, encrypted items only appear under “Encrypted only”";

  @override
  String get onlyEncrypted => "Encrypted only";

  @override
  String get noEncryptedPhotos => "No encrypted photos";

  @override
  String get encryptCloudHint => "Already in the cloud: encrypt from Local to upload them encrypted";

  @override
  String get showStorageTags => "Show storages as tags";

  @override
  String get telegram => "Telegram";

  @override
  String get telegramDesc => "Upload photos and videos in original quality to a Telegram chat or topic with your own bot";

  @override
  String get telegramBotToken => "Bot token";

  @override
  String get telegramChatId => "Chat ID";

  @override
  String get telegramTopicId => "Topic/thread ID (optional)";

  @override
  String get telegramEncryptByDefault => "Encrypt before uploading";

  @override
  String get telegramEncryptDesc => "AES-256-GCM with your encryption password. On by default; turn it off only to upload in plain form";

  @override
  String get telegramPlainWarning => "Unencrypted: anyone with access to the chat will see your photos in plain form";

  @override
  String get telegramWebDavBackup => "History (JSON) backup on your WebDAV";

  @override
  String get telegramWebDavUrl => "WebDAV URL of the JSON file or its folder";

  @override
  String get telegramDeviceName => "This device's name";

  @override
  String get telegramTestConnection => "Test connection";

  @override
  String get telegramConnectionOk => "Connection OK";

  @override
  String get telegramUploadAll => "Sync everything to Telegram";

  @override
  String get telegramUploadNew => "Upload only new items to Telegram";

  @override
  String get uploadToTelegram => "Upload to Telegram";

  @override
  String get telegramHistory => "Telegram history";

  @override
  String get telegramNoHistory => "No Telegram uploads in the history yet";

  @override
  String get telegramNotConfigured => "Set the Telegram bot token and Chat ID first";

  @override
  String get telegramNeedPassword => "Encryption is on but there is no encryption password: set it in Settings before uploading";

  @override
  String get telegramSaved => "Telegram saved";

  @override
  String get telegramUploading => "Uploading to Telegram";

  @override
  String get telegramDone => "Telegram: uploaded / skipped / failed";

  @override
  String get telegramEncrypted => "Encrypted";

  @override
  String get telegramPlain => "Plain";

  @override
  String get telegramRefreshHistory => "Refresh history from WebDAV";

  @override
  String get telegramClientTitle => "Telegram account (client, up to 2 GB)";

  @override
  String get telegramClientDesc => "Sign in with your phone and the Telegram code, like in the official app. Uploads up to 2 GB per file, without the bot 50 MB limit. Create your api_id and api_hash at my.telegram.org; they are stored only on this device";

  @override
  String get telegramApiId => "api_id";

  @override
  String get telegramApiHash => "api_hash";

  @override
  String get telegramPhone => "Phone (with prefix, e.g. +34…)";

  @override
  String get telegramConnect => "Connect account";
  String get telegramConnecting => "Connecting to Telegram…";
  String get telegramMissingClientFields => "Missing api_id, api_hash or phone. Create your api_id and api_hash at my.telegram.org and fill in all three fields.";

  @override
  String get telegramCode => "Telegram code";

  @override
  String get telegramSendCode => "Send code";

  @override
  String get telegramPassword2fa => "Two-step password";

  @override
  String get telegramLogout => "Log out of account";

  @override
  String get telegramSessionReady => "Signed in: uploads will use your account (up to 2 GB)";

  @override
  String get telegramSessionClosed => "No account session: uploads will use the bot (50 MB)";

  @override
  String get telegramWaitCode => "Telegram sent you a code: type it here";

  @override
  String get telegramWaitPassword => "Your account asks for the two-step password";

  @override
  String get telegramDestination => "Telegram upload destination";
  @override
  String get telegramSearchDestination => "Search group or channel";
  @override
  String get telegramSavedMessages => "Saved Messages";
  @override
  String get telegramKindGroup => "Group";
  @override
  String get telegramKindChannel => "Channel";
  @override
  String get telegramKindPrivate => "Private chat";
  @override
  String get exportFullBackup => "Export full encrypted backup";
  @override
  String get exportFullBackupDesc => "All settings, clouds, secrets, history and the Telegram session in a password-encrypted .wdfotos file, to reinstall without signing in again";
  @override
  String get importFullBackup => "Import full encrypted backup";
  @override
  String get importFullBackupDesc => "Restores a .wdfotos file with everything, including the Telegram session";
  @override
  String get backupPassword => "Backup password";
  @override
  String get backupWarning => "This file is equivalent to full access to your Telegram account and your clouds. Keep it like a password and do not share it.";
  @override
  String get backupFailed => "Backup failed (wrong password?)";

  @override
  String get sectionsView => "Sections";

  @override
  String get telegramRecentChats50 => "50 most recently used channels, groups and users";
  @override
  String get telegramShowAllChats => "Show all";
  @override
  String get telegramShowAllChatsDesc => "Full list of channels, groups and chats (slower)";
  @override
  String get telegramPushWebDavIndex => "Upload index to WebDAV";
  @override
  String get telegramWebDavNotConfigured => "No WebDAV is configured for the Telegram index: fill in the WebDAV URL";
  @override
  String get telegramWebDavPushOk => "Index uploaded to WebDAV";
  @override
  String get telegramWebDavPushFailed => "Could not upload the index to WebDAV";
  @override
  String get telegramDownloading => "Downloading from Telegram";
  @override
  String get telegramDownloadUnavailable => "Could not download the original from Telegram";
  @override
  String get telegramDecryptFailed => "Could not decrypt: the encryption password does not match or the file is damaged";
  @override
  String get swipeDelete => "Swipe to delete";
  @override
  String get swipeKeep => "Keep";
  @override
  String get swipeUndo => "Undo";
  @override
  String get swipeHint => "Swipe left to delete, right to keep";
  @override
  String get swipeEmpty => "Nothing to review here";
  @override
  String swipeProgress(int current, int total) => "$current of $total";
  @override
  String swipeToDelete(int count) => "$count to delete";
  @override
  String swipeKept(int count) => "$count kept";
  @override
  String swipeSpaceToFree(String size) => "$size to free";
  @override
  String swipeConfirmTitle(int count) => "Delete $count items?";
  @override
  String swipeConfirmBody(String size) => "About $size will be freed. This cannot be undone.";
  @override
  String get swipeDiscardAndExit => "Exit without deleting";
  @override
  String swipeDeleteNow(int count) => "Delete $count";
  @override
  String get swipeDeleting => "Deleting…";
  @override
  String get swipeDoneTitle => "Review finished";
  @override
  String swipeMarkedSummary(int kept, int marked, String size) => "Kept: $kept · Marked for deletion: $marked · Space to free: $size";
  @override
  String swipeSummary(int kept, int deleted, String size) => "Kept: $kept · Deleted: $deleted · Space freed: $size";
  @override
  String swipeDeleteFailed(int count) => "$count items could not be deleted";
  @override
  String get swipeVideoPlayFailed => "Could not play the video";
  @override
  String get swipeClose => "Close";
  @override
  String get cloudSourceTelegram => "Telegram";

  @override
  String get telegramNoHistoryHint => "Only photos and videos you upload to Telegram from the app will appear here, with their thumbnail.";


  @override
  String get telegramDiagEntries => "Entries in the index";

  @override
  String get telegramDiagPreviews => "Previews on this device";

  @override
  String get telegramDiagRegenerating => "regenerating previews…";

  @override
  String get telegramRebuildIndex => "Rebuild index from Telegram";
}
