import 'package:flutter_pecha/features/home/data/models/series_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _series(Map<String, dynamic> group) => {
  'id': 's1',
  'metadata': {'title': 'Series'},
  'group': group,
};

void main() {
  test('the series space carries is_verified', () {
    final series =
        SeriesModel.fromJson(
          _series({'id': 'g1', 'is_verified': true}),
        ).toEntity();

    expect(series.group?.isVerified, isTrue);
  });

  test('the series space is unverified when the field is missing', () {
    final series = SeriesModel.fromJson(_series({'id': 'g1'})).toEntity();

    expect(series.group?.isVerified, isFalse);
  });
}
