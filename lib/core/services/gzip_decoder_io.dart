import 'dart:io';

class GzipAssetDecoder {
  static List<int> decodeBytes(List<int> compressed) {
    return gzip.decode(compressed);
  }
}
