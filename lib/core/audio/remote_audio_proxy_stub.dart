void refreshRemoteAudioConnections() {}

int remoteAudioBytesReceived(String? url) => 0;

Future<String> prepareRemoteAudioUrl({
  required String url,
  Map<String, String> requestHeaders = const {},
  String? mimeType,
  int? contentLength,
  String? videoId,
}) async {
  return url;
}
