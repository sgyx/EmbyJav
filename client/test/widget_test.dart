import 'package:flutter_test/flutter_test.dart';
import 'package:localemby/emby/models.dart';

void main() {
  test('多段片以剧集形态出现，番号取外部 ID', () {
    final item = EmbyItem.fromJson({
      'Id': '1',
      'Name': 'dsvr-047',
      'Type': 'Series',
      'ProviderIds': {'num': 'DSVR-047'},
      'People': [
        {'Name': '市川まさみ', 'Type': 'Actor'},
      ],
      'UserData': {'PlaybackPositionTicks': 600000000, 'Played': false},
    });
    expect(item.isMultiPart, isTrue);
    expect(item.displayCode, 'DSVR-047');
    expect(item.actors, ['市川まさみ']);
    expect(item.resumePosition, const Duration(minutes: 1));
  });
}
