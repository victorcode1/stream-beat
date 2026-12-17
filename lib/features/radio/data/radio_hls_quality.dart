import 'dart:convert';

import 'package:flow_music/core/audio/mobile_audio_quality.dart';
import 'package:http/http.dart' as http;

/// Inspects the station's own HLS master. A failed lookup leaves the master
/// available to the normal player, including when there is only one stream.
Future<String?> findRadioHlsVariant(
  String streamUrl, {
  required bool isHls,
  required int? budget,
  bool Function(String)? allowsUrl,
}) async {
  final master = Uri.tryParse(streamUrl);
  if (budget == null ||
      master == null ||
      !_isStreamUri(master) ||
      (!isHls && !master.path.toLowerCase().endsWith('.m3u8'))) {
    return null;
  }
  final client = http.Client();
  try {
    return await _readMaster(
      client,
      master,
      budget,
      allowsUrl,
    ).timeout(const Duration(milliseconds: 900));
  } on Exception {
    return null;
  } finally {
    client.close();
  }
}

Future<String?> _readMaster(
  http.Client client,
  Uri master,
  int budget,
  bool Function(String)? allowsUrl,
) async {
  var uri = master;
  for (var redirects = 0; redirects <= 3; redirects++) {
    if (allowsUrl?.call(uri.toString()) == false) return null;
    final request = http.Request('GET', uri)..followRedirects = false;
    final response = await client.send(request);
    final location = response.headers['location'];
    if (response.statusCode >= 300 &&
        response.statusCode < 400 &&
        location != null) {
      await response.stream.drain<void>();
      final next = uri.resolve(location);
      if (!_isStreamUri(next, requireHttps: master.scheme == 'https')) {
        return null;
      }
      uri = next;
      continue;
    }
    if (response.statusCode != 200) return null;

    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > 64 * 1024) return null;
      bytes.addAll(chunk);
    }
    return selectRadioHlsVariant(
      utf8.decode(bytes),
      uri: uri,
      budget: budget,
      allowsUrl: allowsUrl,
    );
  }
  return null;
}

String? selectRadioHlsVariant(
  String playlist, {
  required Uri uri,
  required int budget,
  bool Function(String)? allowsUrl,
}) {
  final lines = const LineSplitter().convert(playlist);
  if (lines.isEmpty || lines.first.trim() != '#EXTM3U') return null;

  final variants = <({String url, int bitrate})>[];
  for (var index = 0; index + 1 < lines.length; index++) {
    final line = lines[index].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    final bitrate = int.tryParse(
      RegExp(r'(?:[:,])BANDWIDTH=(\d+)(?:,|$)').firstMatch(line)?.group(1) ??
          '',
    );
    // Variants referring to a separate audio group need the master.
    if (bitrate == null || RegExp(r'(?:[:,])AUDIO=').hasMatch(line)) continue;
    final path = lines[index + 1].trim();
    if (path.isEmpty || path.startsWith('#')) continue;
    final reference = Uri.tryParse(path);
    if (reference == null) continue;
    final variant = uri.resolveUri(reference);
    if (!_isStreamUri(variant, requireHttps: uri.scheme == 'https')) continue;
    final url = variant.toString();
    if (allowsUrl?.call(url) == false) continue;
    variants.add((url: url, bitrate: bitrate));
  }
  if (variants.map((item) => item.bitrate).toSet().length < 2) return null;
  return pickBitrateWithinBudget(variants, budget, (item) => item.bitrate)?.url;
}

bool _isStreamUri(Uri uri, {bool requireHttps = false}) =>
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    (uri.scheme == 'https' || (!requireHttps && uri.scheme == 'http'));
