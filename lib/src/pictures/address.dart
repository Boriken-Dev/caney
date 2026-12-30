import 'dart:convert';

import 'package:caney_core/text.dart';
import 'package:flutter/foundation.dart';

import '../odd_address.dart';

final _scripted = RegExp(r'^(javascript|vbscript):');
final _noise = RegExp(r'[\s\p{Cc}\p{Cf}]', unicode: true);
final _coded = RegExp(r'(?:%[0-9a-fA-F]{2})+');

String _decodePercent(String text) => text.replaceAllMapped(_coded, (match) {
  final codes = match[0]!;
  return utf8.decode([
    for (var at = 1; at < codes.length; at += 3)
      int.parse(codes.substring(at, at + 2), radix: 16),
  ], allowMalformed: true);
});

/// Whether [address] is allowed for a picture: `http` or `https` with a host and no user name, `data:image/*` (raster
/// only, never SVG), a same-origin relative path on the web, or accepted by [allowsAlso].
///
/// Always refuses empty strings, spaces, backslashes, control or hidden characters, user names, and `javascript:` /
/// `vbscript:`.
bool isAllowedPictureAddress(
  String address, {
  bool Function(Uri address)? allowsAlso,
}) => parsePictureAddress(address, allowsAlso: allowsAlso) != null;

/// Internal validated representation of a picture address.
@immutable
final class ParsedPictureAddress {
  const ParsedPictureAddress({required this.uri, required this.isData});

  final Uri uri;
  final bool isData;
}

/// Validates and resolves [address], or returns null when refused.
ParsedPictureAddress? parsePictureAddress(
  String address, {
  bool Function(Uri address)? allowsAlso,
  bool web = kIsWeb,
  Uri? base,
}) {
  if (address.isEmpty ||
      oddAddress.hasMatch(address) ||
      showHidden(address) != address) {
    return null;
  }
  final decoded = _decodePercent(address);
  if (_scripted.hasMatch(decoded.replaceAll(_noise, '').toLowerCase())) {
    return null;
  }
  final uri = Uri.tryParse(address);
  if (uri == null || uri.userInfo.isNotEmpty) return null;

  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'javascript' || scheme == 'vbscript') return null;

  if (scheme == 'http' || scheme == 'https') {
    if (uri.host.isEmpty || !address.startsWith('//', uri.scheme.length + 1)) {
      return null;
    }
    return ParsedPictureAddress(uri: uri, isData: false);
  }

  if (scheme == 'data') {
    try {
      final data = UriData.fromUri(uri);
      final mime = data.mimeType.toLowerCase();
      if (mime.startsWith('image/') && mime != 'image/svg+xml') {
        return ParsedPictureAddress(uri: uri, isData: true);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  // On the web, a relative path with no authority resolves against the app's own origin.
  if (scheme.isEmpty && !uri.hasAuthority && !address.startsWith('//') && web) {
    final page = base ?? Uri.base;
    if ((page.scheme == 'http' || page.scheme == 'https') &&
        page.host.isNotEmpty) {
      final resolved = page.resolveUri(uri);
      if (resolved.origin == page.origin && resolved.userInfo.isEmpty) {
        return ParsedPictureAddress(uri: resolved, isData: false);
      }
    }
  }

  if (allowsAlso != null) {
    if (allowsAlso(uri)) {
      return ParsedPictureAddress(uri: uri, isData: false);
    }
  }
  return null;
}

/// Returns a log-safe description of [uri] with query, fragment, user info and `data:` payload stripped.
String redactPictureAddress(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'data') return 'data:image';
  final host = uri.host.isEmpty
      ? ''
      : '${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  final prefix = scheme.isEmpty ? '' : '$scheme://';
  return '$prefix$host${uri.path}${uri.hasQuery ? '?...' : ''}';
}
