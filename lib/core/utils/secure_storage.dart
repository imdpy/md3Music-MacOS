import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 平台自适应的安全存储实例。
///
/// **macOS 为什么单独配置**：本仓库的 macOS 版使用 ad-hoc 签名（`codesign -s -`）
/// 且运行在 App Sandbox 下，没有 Team ID，无法声明 Keychain Access Group。
/// `flutter_secure_storage` 在 macOS 默认 `usesDataProtectionKeychain = true`，
/// 会走 Data Protection Keychain，此时 `SecItemAdd` 返回
/// `-34018 (errSecMissingEntitlement)`，登录凭证因此保存失败。
/// 关闭该选项后走传统 login keychain，ad-hoc 签名下可正常读写。
FlutterSecureStorage createSecureStorage() {
  final isMacOS = !kIsWeb && Platform.isMacOS;
  if (isMacOS) {
    return const FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    );
  }
  return const FlutterSecureStorage();
}
