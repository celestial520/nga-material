const List<String> ngaDomainSuffixes = [
  'nga.cn',
  'nga.178.com',
  'ngabbs.com',
  'ngabbs.cn',
  'ngacn.cc',
];

bool isNgaHost(String host) {
  final normalized = host.toLowerCase();
  if (normalized.isEmpty) return false;
  return ngaDomainSuffixes.any(
    (suffix) => normalized == suffix || normalized.endsWith('.$suffix'),
  );
}

const ngaImageOrigin = 'https://img.nga.cn';
const ngaImage4Origin = 'https://img4.nga.cn';
const ngaAttachmentBase = '$ngaImageOrigin/attachments';

final _legacyImageOrigin = RegExp(
  r'^(?:https?:)?//(img4?)\.(?:nga\.178\.com|ngacn\.cc)(?=[/?#:]|$)',
  caseSensitive: false,
);

String normalizeNgaImageUrl(String url) {
  return url.replaceFirstMapped(_legacyImageOrigin, (m) {
    return m[1]!.toLowerCase() == 'img4' ? ngaImage4Origin : ngaImageOrigin;
  });
}
