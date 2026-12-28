import 'dart:convert';
import 'dart:typed_data';


class CloudException implements Exception {
  final String code;
  final int? statusCode;
  final String? message;

  const CloudException(this.code, {this.statusCode, this.message});

  @override
  String toString() =>
      'CloudException($code${statusCode == null ? '' : ', status=$statusCode'})';
}

class CloudSession {
  final String albumId;
  final String title;
  final String side;
  final String inviteCode;
  final DateTime? inviteExpiresAt;
  final String memberId;
  final bool isOwner;
  final String token;

  const CloudSession({
    required this.albumId,
    required this.title,
    required this.side,
    required this.inviteCode,
    this.inviteExpiresAt,
    required this.memberId,
    required this.isOwner,
    required this.token,
  });

  factory CloudSession.fromJson(Map<String, Object?> m) {
    final token = m['token'] as String?;
    final albumId = m['album_id'] as String?;
    if (token == null || token.isEmpty || albumId == null || albumId.isEmpty) {
      throw const CloudException('invalid_response');
    }
    return CloudSession(
      albumId: albumId,
      title: (m['title'] as String?) ?? 'حكايات',
      side: (m['side'] as String?) ?? 'family',
      inviteCode: (m['invite_code'] as String?) ?? '',
      inviteExpiresAt: parseCloudDate(m['invite_expires_at']),
      memberId: (m['member_id'] as String?) ?? '',
      isOwner: (m['is_owner'] as bool?) ?? false,
      token: token,
    );
  }
}

class CloudMember {
  final String id;
  final String name;
  final bool isOwner;
  final DateTime? joinedAt;

  const CloudMember({
    required this.id,
    required this.name,
    required this.isOwner,
    this.joinedAt,
  });

  factory CloudMember.fromJson(Map<String, Object?> m) => CloudMember(
        id: (m['id'] as String?) ?? '',
        name: (m['name'] as String?) ?? '',
        isOwner: (m['is_owner'] as bool?) ?? false,
        joinedAt: parseCloudDate(m['joined_at']),
      );
}

class CloudRemotePhoto {
  final String id;
  final String sha256;
  final String? caption;
  final DateTime? takenAt;
  final DateTime? createdAt;
  final int? width;
  final int? height;
  final int bytes;
  final String? addedBy;

  const CloudRemotePhoto({
    required this.id,
    required this.sha256,
    this.caption,
    this.takenAt,
    this.createdAt,
    this.width,
    this.height,
    required this.bytes,
    this.addedBy,
  });

  factory CloudRemotePhoto.fromJson(Map<String, Object?> m) => CloudRemotePhoto(
        id: (m['id'] as String?) ?? '',
        sha256: (m['sha256'] as String?) ?? '',
        caption: m['caption'] as String?,
        takenAt: parseCloudDate(m['taken_at']),
        createdAt: parseCloudDate(m['created_at']),
        width: (m['width'] as num?)?.toInt(),
        height: (m['height'] as num?)?.toInt(),
        bytes: (m['bytes'] as num?)?.toInt() ?? 0,
        addedBy: m['added_by'] as String?,
      );
}

class CloudRemoteStory {
  final String id;
  final String? photoId;
  final String sha256;
  final String? title;
  final int durationMs;
  final Uint8List? peaks;
  final int bytes;
  final String? recordedBy;
  final DateTime? createdAt;

  const CloudRemoteStory({
    required this.id,
    this.photoId,
    required this.sha256,
    this.title,
    required this.durationMs,
    this.peaks,
    required this.bytes,
    this.recordedBy,
    this.createdAt,
  });

  factory CloudRemoteStory.fromJson(Map<String, Object?> m) {
    final peaksB64 = m['peaks'] as String?;
    Uint8List? peaks;
    if (peaksB64 != null && peaksB64.isNotEmpty) {
      try {
        peaks = base64Decode(peaksB64);
      } catch (_) {}
    }
    return CloudRemoteStory(
      id: (m['id'] as String?) ?? '',
      photoId: m['photo_id'] as String?,
      sha256: (m['sha256'] as String?) ?? '',
      title: m['title'] as String?,
      durationMs: (m['duration_ms'] as num?)?.toInt() ?? 0,
      peaks: peaks,
      bytes: (m['bytes'] as num?)?.toInt() ?? 0,
      recordedBy: m['recorded_by'] as String?,
      createdAt: parseCloudDate(m['created_at']),
    );
  }
}

class CloudState {
  final String albumId;
  final String title;
  final String side;
  final String inviteCode;
  final DateTime? inviteExpiresAt;
  final String myMemberId;
  final String myName;
  final bool isOwner;
  final List<CloudMember> members;
  final List<CloudRemotePhoto> photos;
  final List<CloudRemoteStory> stories;

  const CloudState({
    required this.albumId,
    required this.title,
    required this.side,
    required this.inviteCode,
    this.inviteExpiresAt,
    required this.myMemberId,
    required this.myName,
    required this.isOwner,
    required this.members,
    required this.photos,
    required this.stories,
  });

  factory CloudState.fromJson(Map<String, Object?> m) {
    final album = (m['album'] as Map?)?.cast<String, Object?>() ?? const {};
    final me = (m['me'] as Map?)?.cast<String, Object?>() ?? const {};
    final membersRaw = (m['members'] as List?) ?? const [];
    final photosRaw = (m['photos'] as List?) ?? const [];
    final storiesRaw = (m['stories'] as List?) ?? const [];

    return CloudState(
      albumId: (album['id'] as String?) ?? '',
      title: (album['title'] as String?) ?? 'حكايات',
      side: (album['side'] as String?) ?? 'family',
      inviteCode: (album['code'] as String?) ?? '',
      inviteExpiresAt: parseCloudDate(album['invite_expires_at']),
      myMemberId: (me['id'] as String?) ?? '',
      myName: (me['name'] as String?) ?? '',
      isOwner: (me['is_owner'] as bool?) ?? false,
      members: membersRaw
          .whereType<Map>()
          .map((e) => CloudMember.fromJson(e.cast<String, Object?>()))
          .toList(),
      photos: photosRaw
          .whereType<Map>()
          .map((e) => CloudRemotePhoto.fromJson(e.cast<String, Object?>()))
          .toList(),
      stories: storiesRaw
          .whereType<Map>()
          .map((e) => CloudRemoteStory.fromJson(e.cast<String, Object?>()))
          .toList(),
    );
  }
}

class CloudUploadResult {
  final String id;
  final String sha256;
  const CloudUploadResult({required this.id, required this.sha256});
}

class CloudRotatedCode {
  final String inviteCode;
  final DateTime? inviteExpiresAt;
  const CloudRotatedCode({required this.inviteCode, this.inviteExpiresAt});
}

DateTime? parseCloudDate(Object? v) {
  if (v is! String || v.isEmpty) return null;
  return DateTime.tryParse(v);
}

/// HTTPS REST client talking to the Hikayat API Gateway (Cloudflare Workers +
/// Neon + R2). No database driver or DB credentials ever exist in the APK.
