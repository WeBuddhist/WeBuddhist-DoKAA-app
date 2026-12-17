import 'package:flutter_pecha/features/connect/data/models/connect_feed_model.dart';
import 'package:flutter_pecha/features/connect/data/models/connect_post_model.dart';
import 'package:flutter_pecha/features/group_chat/data/models/chat_prayer_request_source_dto.dart';
import 'package:flutter_pecha/features/group_chat/data/models/chat_room_dto.dart';
import 'package:flutter_pecha/features/group_profile/data/models/group_event_model.dart';
import 'package:flutter_pecha/features/group_profile/data/models/group_practice_model.dart';
import 'package:flutter_pecha/features/learn/data/models/reel_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// The blue tick: every response that names a space says whether WeBuddhist
/// verified it. A missing field reads as not verified, so the app works
/// against a backend that doesn't send it yet.
void main() {
  group('ConnectPostModel', () {
    test('reads group_is_verified', () {
      final post =
          ConnectPostModel.fromJson({
            'id': 'p1',
            'group_id': 'g1',
            'group_is_verified': true,
          }).toEntity();
      expect(post.groupIsVerified, isTrue);
    });

    test('reads the v2 key space_is_verified', () {
      final post =
          ConnectPostModel.fromJson({
            'id': 'p1',
            'space_is_verified': true,
          }).toEntity();
      expect(post.groupIsVerified, isTrue);
    });

    test('missing reads as not verified', () {
      expect(
        ConnectPostModel.fromJson({'id': 'p1'}).toEntity().groupIsVerified,
        isFalse,
      );
    });

    test('copyWith keeps it', () {
      final post =
          ConnectPostModel.fromJson({
            'id': 'p1',
            'group_is_verified': true,
          }).toEntity();
      expect(post.copyWith(caption: 'x').groupIsVerified, isTrue);
    });
  });

  test('feed item hands its flag down to the post inside it', () {
    final item =
        ConnectFeedItemModel.fromJson({
          'type': 'post',
          'group_id': 'g1',
          'group_name': 'Kagyu Monlam',
          'group_is_verified': true,
          'post': {'id': 'p1'},
        }, language: 'en').toEntity();
    expect(item.groupIsVerified, isTrue);
    expect(item.post!.groupIsVerified, isTrue);
  });

  test('event reads group_is_verified and space_is_verified', () {
    final v1 =
        GroupEventModel.fromJson({
          'id': 'e1',
          'group_is_verified': true,
        }).toEntity();
    final v2 =
        GroupEventModel.fromJson({
          'id': 'e1',
          'space_is_verified': true,
        }).toEntity();
    final none = GroupEventModel.fromJson({'id': 'e1'}).toEntity();
    expect(v1.groupIsVerified, isTrue);
    expect(v2.groupIsVerified, isTrue);
    expect(none.groupIsVerified, isFalse);
  });

  test('practice reads group_is_verified and copyWith keeps it', () {
    final practice =
        GroupPracticeModel.fromJson({
          'type': 'COLLECTION',
          'group_is_verified': true,
        }).toEntity();
    expect(practice.groupIsVerified, isTrue);
    expect(practice.copyWith(groupName: 'x').groupIsVerified, isTrue);
  });

  test('reel space reads is_verified', () {
    final reel =
        ReelModel.fromJson({
          'id': 'r1',
          'type': 'video',
          'video': {'mp4_url': 'https://example.com/a.mp4'},
          'space': {'id': 's1', 'name': 'WeBuddhist', 'is_verified': true},
        })!;
    expect(reel.space.isVerified, isTrue);
    expect(reel.space.copyWith(isFollowing: true).isVerified, isTrue);
  });

  test('chat room reads is_verified and survives the device cache', () {
    final room = ChatRoomDTO.fromJson({
      'id': 'c1',
      'kind': 'GROUP',
      'name': 'WeBuddhist',
      'updated_at': '',
      'is_verified': true,
    });
    expect(room.isVerified, isTrue);
    expect(ChatRoomDTO.fromJson(room.toJson()).isVerified, isTrue);
    expect(room.copyWithUnread(chat: 1).isVerified, isTrue);
  });

  test('prayer request space reads is_verified and survives the cache', () {
    final space = PrayerRequestGroupDTO.fromJson({
      'id': 'g1',
      'name': 'WeBuddhist',
      'is_verified': true,
    });
    expect(space.isVerified, isTrue);
    expect(PrayerRequestGroupDTO.fromJson(space.toJson()).isVerified, isTrue);
  });
}
