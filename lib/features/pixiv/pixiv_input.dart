import '../../data/repositories/pixiv_repository.dart';

enum PixivInputKind { empty, artwork, keyword, invalid }

final _numeric = RegExp(r'^[0-9]+$');
final _pixivHost = RegExp(
  r'^(?:(?:www\.)?pixiv\.net|pixiv\.pictures)(?:[./:@?#]|$)',
  caseSensitive: false,
);
final _urlStart =
    RegExp(r'^(?:[a-z][a-z0-9+.-]*:/{0,2}|//|www\.)', caseSensitive: false);
final _locale = RegExp(r'^[a-z]{2}(?:-[a-z]{2})?$', caseSensitive: false);
final _dotPath = RegExp(r'/(?:\.|%2e){1,2}(?:/|$)', caseSensitive: false);
const _viewerHost = 'pixiv.pictures';
const _viewerPaths = {'artworks', 'illusts', 'illust', 'i'};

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
  final rawPath = value.split(RegExp(r'[?#]')).first;
  if (rawPath.contains('\\') || _dotPath.hasMatch(rawPath)) {
    return (kind: PixivInputKind.invalid, value: value);
  }
  final uri = Uri.tryParse(pixivHost ? 'https://$value' : value);
  if (uri == null ||
      uri.scheme != 'https' ||
      !const {'www.pixiv.net', 'pixiv.net', _viewerHost}.contains(uri.host) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return (kind: PixivInputKind.invalid, value: value);
  }
  final parts = uri.pathSegments;
  final viewer = uri.host == _viewerHost;
  final start =
      !viewer && parts.length == 3 && _locale.hasMatch(parts.first) ? 1 : 0;
  if (parts.length == start + 2 &&
      (viewer
          ? _viewerPaths.contains(parts[start])
          : parts[start] == 'artworks') &&
      PixivRepository.isArtworkId(parts.last)) {
    return (kind: PixivInputKind.artwork, value: parts.last);
  }
  return (kind: PixivInputKind.invalid, value: value);
}
