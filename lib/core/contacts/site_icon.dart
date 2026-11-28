import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:html/parser.dart' as html;
import 'package:image/image.dart' as img;

Uri siteUri(String value) {
  final uri = Uri.tryParse(
    value.contains('://') ? value.trim() : 'https://${value.trim()}',
  );
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && uri.port != 443) ||
      uri.host == 'localhost' ||
      uri.host.endsWith('.local') ||
      InternetAddress.tryParse(uri.host) != null) {
    throw const FormatException('请输入 HTTPS 站点链接');
  }
  return uri.removeFragment();
}

class SiteResponse {
  SiteResponse(this.uri, this.bytes, this.contentType);
  final Uri uri;
  final Uint8List bytes;
  final String contentType;
}

abstract interface class SiteTransport {
  Future<SiteResponse> get(Uri uri, int limit);
}

class HttpsSiteTransport implements SiteTransport {
  @override
  Future<SiteResponse> get(Uri uri, int limit) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..findProxy = HttpClient.findProxyFromEnvironment;
    try {
      for (var redirects = 0; redirects < 5; redirects++) {
        uri = siteUri(uri.toString());
        final request = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 8));
        request.followRedirects = false;
        request.headers.set(HttpHeaders.userAgentHeader, 'InfoBox/1.0');
        final response = await request.close().timeout(
          const Duration(seconds: 8),
        );
        if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          if (location == null) throw const FormatException('无效重定向');
          uri = uri.resolve(location);
          continue;
        }
        final mime = response.headers.contentType?.mimeType ?? '';
        final page = mime == 'text/html' || mime == 'application/xhtml+xml';
        if (response.statusCode != 200 ||
            (!page && response.contentLength > limit)) {
          throw const FormatException('无法读取站点资源');
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(
          const Duration(seconds: 8),
        )) {
          if (bytes.length + chunk.length > limit) {
            if (!page) {
              throw const FormatException('资源过大');
            }
            bytes.add(chunk.sublist(0, limit - bytes.length));
            break;
          }
          bytes.add(chunk);
          if (page &&
              bytes.length >= 4096 &&
              latin1
                  .decode(bytes.toBytes(), allowInvalid: true)
                  .toLowerCase()
                  .contains('</head>')) {
            break;
          }
        }
        return SiteResponse(uri, bytes.takeBytes(), mime);
      }
      throw const FormatException('重定向次数过多');
    } finally {
      client.close(force: true);
    }
  }
}

List<Uri> iconCandidates(Uri page, String source) {
  final doc = html.parse(source);
  Uri base = page;
  final baseHref = doc.querySelector('base[href]')?.attributes['href'];
  if (baseHref != null) {
    try {
      base = siteUri(page.resolve(baseHref).toString());
    } catch (_) {}
  }
  final candidates = <(Uri, int)>[];
  for (final link in doc.querySelectorAll('link[href]')) {
    final rel = (link.attributes['rel'] ?? '').toLowerCase().split(
      RegExp(r'\s+'),
    );
    if (!rel.contains('icon') &&
        !rel.contains('apple-touch-icon') &&
        !rel.contains('apple-touch-icon-precomposed')) {
      continue;
    }
    if ((link.attributes['type'] ?? '').contains('svg') ||
        link.attributes['href']!
            .toLowerCase()
            .split('?')
            .first
            .endsWith('.svg')) {
      continue;
    }
    try {
      final uri = siteUri(base.resolve(link.attributes['href']!).toString());
      final size =
          int.tryParse((link.attributes['sizes'] ?? '').split('x').first) ?? 32;
      candidates.add((
        uri,
        rel.contains('apple-touch-icon') ? 256 : size.clamp(1, 512),
      ));
    } catch (_) {}
  }
  candidates.sort((a, b) => b.$2.compareTo(a.$2));
  return {
    ...candidates.map((c) => c.$1),
    page.resolve('/apple-touch-icon.png'),
    page.resolve('/favicon.ico'),
  }.take(8).toList();
}

Uint8List normalizeIcon(Uint8List bytes) {
  final decoder = img.findDecoderForData(bytes);
  if (decoder == null) throw const FormatException('不支持的图标格式');
  img.Image? image;
  if (decoder is img.IcoDecoder) {
    // ICO stores dimensions per frame; its container-level dimensions are 0.
    image = img.IcoDecoder(maxPixels: 4000000).decodeImageLargest(bytes);
  } else {
    final info = decoder.startDecode(bytes);
    if (info == null ||
        info.width <= 0 ||
        info.height <= 0 ||
        info.width * info.height > 4000000) {
      throw const FormatException('图标尺寸过大');
    }
    image = decoder.decodeFrame(0);
  }
  if (image == null) throw const FormatException('无效图标');
  final output = image.width > 512 || image.height > 512
      ? img.copyResize(
          image,
          width: image.width >= image.height ? 512 : null,
          height: image.height > image.width ? 512 : null,
        )
      : image;
  return Uint8List.fromList(img.encodePng(output));
}

class SiteIconService {
  SiteIconService({SiteTransport? transport})
    : transport = transport ?? HttpsSiteTransport();
  final SiteTransport transport;
  Future<Uint8List> fetch(String value) async {
    final uri = siteUri(value);
    var candidates = [
      uri.resolve('/apple-touch-icon.png'),
      uri.resolve('/favicon.ico'),
    ];
    try {
      final page = await transport.get(uri, 1024 * 1024);
      if (page.contentType.startsWith('image/')) {
        return normalizeIcon(page.bytes);
      }
      candidates = iconCandidates(
        page.uri,
        utf8.decode(page.bytes, allowMalformed: true),
      );
    } catch (_) {}
    for (final icon in candidates) {
      try {
        return normalizeIcon(
          (await transport.get(icon, 2 * 1024 * 1024)).bytes,
        );
      } catch (_) {}
    }
    throw const FormatException('未找到可用图标');
  }
}
