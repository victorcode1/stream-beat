class StorageUsage {
  const StorageUsage({
    required this.downloadBytes,
    required this.downloadCount,
    required this.offlineBytes,
    required this.offlineCount,
    required this.recentBytes,
    required this.recentCount,
    required this.cacheBytes,
  });

  final int downloadBytes;
  final int downloadCount;
  final int offlineBytes;
  final int offlineCount;

  /// Copias automaticas de las canciones escuchadas hace poco.
  final int recentBytes;
  final int recentCount;

  /// Lo que se vuelve a pedir solo si se borra, como las caratulas.
  final int cacheBytes;

  int get totalBytes => downloadBytes + offlineBytes + recentBytes + cacheBytes;
}
