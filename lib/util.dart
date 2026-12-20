import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:img_syncer/logger/logger.dart';
import 'package:path/path.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// 按日期降序排序（issue #84：Android 上 photo_manager 枚举顺序与
/// 显示日期不一致导致年份穿插）。提取为纯函数以便单元测试。
List<T> sortByDateDesc<T>(List<T> items, DateTime Function(T) dateOf) {
  final sorted = List<T>.of(items);
  sorted.sort((a, b) => dateOf(b).compareTo(dateOf(a)));
  return sorted;
}

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Fecha completa: es «Lunes, 30 de Noviembre» (con año: «... de 2026»),
/// en «Monday, 30 November», zh «11月30日 星期一».
String wdFullDate(DateTime date, String localeCode, {bool year = false}) {
  if (localeCode == 'zh') {
    final base = DateFormat('M月d日 EEEE', 'zh').format(date);
    return year ? '${date.year}年$base' : base;
  }
  final weekday = _capitalize(DateFormat('EEEE', localeCode).format(date));
  final month = _capitalize(DateFormat('MMMM', localeCode).format(date));
  if (localeCode == 'es') {
    return year
        ? '$weekday, ${date.day} de $month de ${date.year}'
        : '$weekday, ${date.day} de $month';
  }
  return year
      ? '$weekday, ${date.day} $month ${date.year}'
      : '$weekday, ${date.day} $month';
}

/// Nombre completo del mes con mayúscula inicial: es «Noviembre».
String wdMonthName(DateTime date, String localeCode) {
  if (localeCode == 'zh') return DateFormat('M月', 'zh').format(date);
  return _capitalize(DateFormat('MMMM', localeCode).format(date));
}

/// Mes y año con mayúscula inicial: es «Noviembre 2026».
String wdMonthYear(DateTime date, String localeCode) {
  if (localeCode == 'zh') {
    return DateFormat('yyyy年M月', 'zh').format(date);
  }
  return _capitalize(DateFormat('MMMM yyyy', localeCode).format(date));
}

bool isVideoByPath(String path) {
  if (extension(path).toLowerCase() == ".aes") {
    path = basenameWithoutExtension(path);
  }
  switch (extension(path).toLowerCase()) {
    case ".mp4":
    case ".avi":
    case ".mov":
    case ".mkv":
    case ".flv":
    case ".rmvb":
    case ".rm":
    case ".3gp":
    case ".wmv":
    case ".mpeg":
    case ".mpg":
    case ".webm":
      return true;
  }
  return false;
}

String? mimeTypeByExtension(String ext) {
  switch (ext) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'png':
      return 'image/png';
    case 'gif':
      return 'image/gif';
    case 'bmp':
      return 'image/bmp';
    case 'webp':
      return 'image/webp';
    case 'heic':
      return 'image/heic';
    case 'heif':
      return 'image/heif';
    case 'dng':
      return 'image/x-adobe-dng';
    case 'tif':
    case 'tiff':
      return 'image/tiff';
    case 'cr2':
      return 'image/x-canon-cr2';
    case 'nef':
      return 'image/x-nikon-nef';
    case 'arw':
      return 'image/x-sony-arw';
    case 'rw2':
      return 'image/x-panasonic-rw2';
    case 'orf':
      return 'image/x-olympus-orf';
    case 'pef':
      return 'image/x-pentax-pef';
    case 'raf':
      return 'image/x-fuji-raf';
    case 'x3f':
      return 'image/x-sigma-x3f';
    case 'srw':
      return 'image/x-samsung-srw';
    case ".mp4":
      return "video/mp4";
    case ".avi":
      return "video/avi";
    case ".mov":
      return "video/mov";
    case ".mkv":
      return "video/mkv";
    case ".flv":
      return "video/flv";
    case ".rmvb":
      return "video/rmvb";
    case ".rm":
      return "video/rm";
    case ".3gp":
      return "video/3gp";
    case ".wmv":
      return "video/wmv";
    case ".mpeg":
      return "video/mpeg";
    case ".mpg":
      return "video/mpg";
    case ".webm":
      return "video/webm";
    default:
      return null;
  }
}

bool isDesktop() {
  return Platform.isLinux || Platform.isMacOS || Platform.isWindows;
}

Future<void> keepScreenOn(bool on) async {
  if (isDesktop()) {
    return;
  }
  try {
    if (Platform.isIOS) {
      const channel = MethodChannel('com.example.img_syncer/notifications');
      await channel.invokeMethod('keepScreenOn', {'enable': on});
    } else {
      if (on) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    }
  } catch (e) {
    logger.addLog("keepScreenOn($on) failed: $e");
  }
}
