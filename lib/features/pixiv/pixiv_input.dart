import '../../data/repositories/pixiv_repository.dart';

enum PixivInputKind { empty, artwork, keyword, invalid }

final _numeric = RegExp(r'^[0-9]+$');
final _pixivHost =
    RegExp(r'^(?:www\.)?pixiv\.net(?:[/:?#]|$)', caseSensitive: false);
final _urlStart =
    RegExp(r'^(?:[a-z][a-z0-9+.-]*:/{0,2}|//|www\.)', caseSensitive: false);
final _locale = RegExp(r'^[a-z]{2}(?:-[a-z]{2})?$', caseSensitive: false);

({PixivInputKind kind, String value}) resolvePixivInput(String input) {
  final value = input.trim();
  if (value.isEmpty) return (kind: PixivInputKind.empty, value: '');
  if (_numeric.hasMatch(value)) {
    return (
      kind: PixivRepository.isArtworkId(value)
          ? PixivInputKind.artwork
          : PixivInputKind.invalid,
      value: value,
    );
  }

  final pixivHost = _pixivHost.hasMatch(value);
  if (!pixivHost && !_urlStart.hasMatch(value)) {
    return (kind: PixivInputKind.keyword, value: value);
  }
  final uri = Uri.tryParse(pixivHost ? 'https://$value' : value);
  if (uri == null ||
      uri.scheme != 'https' ||
      (uri.host != 'www.pixiv.net' && uri.host != 'pixiv.net') ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return (kind: PixivInputKind.invalid, value: value);
  }
  final parts = uri.pathSegments;
  final start = parts.length == 3 && _locale.hasMatch(parts.first) ? 1 : 0;
  if (parts.length == start + 2 &&
      parts[start] == 'artworks' &&
      PixivRepository.isArtworkId(parts.last)) {
    return (kind: PixivInputKind.artwork, value: parts.last);
  }
  return (kind: PixivInputKind.invalid, value: value);
}
