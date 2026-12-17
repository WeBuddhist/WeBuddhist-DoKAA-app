import 'package:flutter_pecha/features/group_profile/data/models/group_profile_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json({Object? tradition}) => {
  'id': 'g1',
  'group_type': 'COMMUNITY',
  'is_public': true,
  if (tradition != null) 'tradition': tradition,
};

void main() {
  test('reads the space\'s tradition code from the profile', () {
    final profile =
        GroupProfileModel.fromJson(
          _json(tradition: {'id': 't1', 'code': 'pali', 'name': 'Theravada'}),
        ).toEntity();

    expect(profile.traditionCode, 'pali');
    expect(profile.isTheravada, isTrue);
  });

  test('another tradition is not Theravada', () {
    final profile =
        GroupProfileModel.fromJson(
          _json(
            tradition: {'id': 't2', 'code': 'tibetan', 'name': 'Vajrayana'},
          ),
        ).toEntity();

    expect(profile.traditionCode, 'tibetan');
    expect(profile.isTheravada, isFalse);
  });

  test('a profile with no tradition is not Theravada', () {
    final none = GroupProfileModel.fromJson(_json()).toEntity();
    final odd = GroupProfileModel.fromJson(_json(tradition: 'pali')).toEntity();

    expect(none.traditionCode, isNull);
    expect(none.isTheravada, isFalse);
    expect(odd.traditionCode, isNull);
  });

  test('copyWith keeps the tradition', () {
    final profile =
        GroupProfileModel.fromJson(
          _json(tradition: {'code': 'pali'}),
        ).toEntity();

    expect(profile.copyWith(isFollowing: true).isTheravada, isTrue);
  });

  group('is_verified', () {
    test('reads a verified space', () {
      final profile =
          GroupProfileModel.fromJson({..._json(), 'is_verified': true})
              .toEntity();

      expect(profile.isVerified, isTrue);
    });

    test('is false when the backend leaves it out or sends null', () {
      expect(GroupProfileModel.fromJson(_json()).toEntity().isVerified, isFalse);
      expect(
        GroupProfileModel.fromJson({..._json(), 'is_verified': null})
            .toEntity()
            .isVerified,
        isFalse,
      );
    });

    test('copyWith keeps it', () {
      final profile =
          GroupProfileModel.fromJson({..._json(), 'is_verified': true})
              .toEntity();

      expect(profile.copyWith(isFollowing: true).isVerified, isTrue);
      expect(profile.withMemberCountDelta(1).isVerified, isTrue);
    });
  });
}
