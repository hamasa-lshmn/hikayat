import 'dart:typed_data';

class Album {
  final String id;
  final String title;
  final String side; // paternal | maternal | family
  final int createdAt;
  final int updatedAt;
  final String? coverPhotoId;
  final String? inviteCode;
  final String? remoteId;
  final String? cloudToken;
  final bool isOwner;

  const Album({
    required this.id,
    required this.title,
    required this.side,
    required this.createdAt,
    required this.updatedAt,
    this.coverPhotoId,
    this.inviteCode,
    this.remoteId,
    this.cloudToken,
    this.isOwner = false,
  });

  bool get isShared => cloudToken != null && cloudToken!.isNotEmpty;

  Album copyWith({
    String? title,
    String? side,
    int? updatedAt,
    String? coverPhotoId,
    String? inviteCode,
    String? remoteId,
    String? cloudToken,
    bool? isOwner,
  }) =>
      Album(
        id: id,
        title: title ?? this.title,
        side: side ?? this.side,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        coverPhotoId: coverPhotoId ?? this.coverPhotoId,
        inviteCode: inviteCode ?? this.inviteCode,
        remoteId: remoteId ?? this.remoteId,
        cloudToken: cloudToken ?? this.cloudToken,
        isOwner: isOwner ?? this.isOwner,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'side': side,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'cover_photo_id': coverPhotoId,
        'invite_code': inviteCode,
        'remote_id': remoteId,
        'cloud_token': cloudToken,
        'is_owner': isOwner ? 1 : 0,
      };

  factory Album.fromMap(Map<String, Object?> m) => Album(
        id: m['id'] as String,
        title: m['title'] as String,
        side: (m['side'] as String?) ?? 'family',
        createdAt: (m['created_at'] as int?) ?? 0,
        updatedAt: (m['updated_at'] as int?) ?? 0,
        coverPhotoId: m['cover_photo_id'] as String?,
        inviteCode: m['invite_code'] as String?,
        remoteId: m['remote_id'] as String?,
        cloudToken: m['cloud_token'] as String?,
        isOwner: ((m['is_owner'] as int?) ?? 0) != 0,
      );
}

class Photo {
  final String id;
  final String albumId;
  final String relPath;
  final String? thumbRelPath;
  final int? width;
  final int? height;
  final String? caption;
  final String? addedBy;
  final int createdAt;
  final int? takenAt;
  final String? sha256;

  const Photo({
    required this.id,
    required this.albumId,
    required this.relPath,
    this.thumbRelPath,
    this.width,
    this.height,
    this.caption,
    this.addedBy,
    required this.createdAt,
    this.takenAt,
    this.sha256,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'album_id': albumId,
        'rel_path': relPath,
        'thumb_rel_path': thumbRelPath,
        'width': width,
        'height': height,
        'caption': caption,
        'added_by': addedBy,
        'created_at': createdAt,
        'taken_at': takenAt,
        'sha256': sha256,
      };

  factory Photo.fromMap(Map<String, Object?> m) => Photo(
        id: m['id'] as String,
        albumId: m['album_id'] as String,
        relPath: m['rel_path'] as String,
        thumbRelPath: m['thumb_rel_path'] as String?,
        width: m['width'] as int?,
        height: m['height'] as int?,
        caption: m['caption'] as String?,
        addedBy: m['added_by'] as String?,
        createdAt: (m['created_at'] as int?) ?? 0,
        takenAt: m['taken_at'] as int?,
        sha256: m['sha256'] as String?,
      );
}

class Story {
  final String id;
  final String albumId;
  final String? photoId;
  final String? title;
  final String audioRelPath;
  final int durationMs;
  final Uint8List? peaks;
  final String? recordedBy;
  final int createdAt;
  final String? sha256;

  const Story({
    required this.id,
    required this.albumId,
    this.photoId,
    this.title,
    required this.audioRelPath,
    required this.durationMs,
    this.peaks,
    this.recordedBy,
    required this.createdAt,
    this.sha256,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'album_id': albumId,
        'photo_id': photoId,
        'title': title,
        'audio_rel_path': audioRelPath,
        'duration_ms': durationMs,
        'peaks': peaks,
        'recorded_by': recordedBy,
        'created_at': createdAt,
        'sha256': sha256,
      };

  factory Story.fromMap(Map<String, Object?> m) => Story(
        id: m['id'] as String,
        albumId: m['album_id'] as String,
        photoId: m['photo_id'] as String?,
        title: m['title'] as String?,
        audioRelPath: m['audio_rel_path'] as String,
        durationMs: (m['duration_ms'] as int?) ?? 0,
        peaks: m['peaks'] as Uint8List?,
        recordedBy: m['recorded_by'] as String?,
        createdAt: (m['created_at'] as int?) ?? 0,
        sha256: m['sha256'] as String?,
      );
}

class AlbumCard {
  final Album album;
  final int photoCount;
  final int storyCount;
  final String? coverThumb;
  const AlbumCard(this.album, this.photoCount, this.storyCount, this.coverThumb);
}
