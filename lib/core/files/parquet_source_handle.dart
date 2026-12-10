class ParquetSourceHandle {
  const ParquetSourceHandle(this.path, this.dispose);
  final String path;
  final Future<void> Function() dispose;
}
