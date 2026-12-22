import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lai_cui_ba/models/models.dart';
import 'package:lai_cui_ba/services/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    return AppStore.load();
  }

  test('初始无追更账号，平台为 none', () async {
    final store = await freshStore();
    expect(store.followAccounts, isEmpty);
    expect(store.follows, isEmpty);
    expect(store.followPlatform, FollowPlatform.none);
  });

  test('保存账号后可选为追更平台，重启仍在', () async {
    var store = await freshStore();
    await store.saveFollowAccount(const FollowAccount(
      platform: FollowPlatform.trakt,
      accessToken: 'TOKEN',
      username: 'lcb-user',
    ));
    expect(store.followAccount(FollowPlatform.trakt)?.username, 'lcb-user');
    expect(store.followPlatform, FollowPlatform.trakt);

    store = await AppStore.load();
    expect(store.followAccount(FollowPlatform.trakt)?.accessToken, 'TOKEN');
    expect(store.followPlatform, FollowPlatform.trakt);
  });

  test('追更列表增删去重，重启仍在', () async {
    var store = await freshStore();
    const entry = FollowEntry(
      key: 'follow-trakt-16',
      title: '破坏',
      platform: FollowPlatform.trakt,
      externalId: '16',
    );
    await store.addFollow(entry);
    await store.addFollow(entry); // 重复不生效
    expect(store.follows, hasLength(1));
    expect(store.isFollowed('follow-trakt-16'), isTrue);

    store = await AppStore.load();
    expect(store.follows, hasLength(1));
    await store.removeFollow('follow-trakt-16');
    expect(store.follows, isEmpty);
  });

  test('退出账号会清掉该平台追更并退回 none', () async {
    var store = await freshStore();
    await store.saveFollowAccount(const FollowAccount(
      platform: FollowPlatform.bangumi,
      accessToken: 'TOKEN',
      username: 'lcb',
    ));
    await store.addFollow(const FollowEntry(
      key: 'follow-bangumi-253',
      title: '巨人',
      platform: FollowPlatform.bangumi,
      externalId: '253',
    ));
    expect(store.followPlatform, FollowPlatform.bangumi);

    await store.removeFollowAccount(FollowPlatform.bangumi);
    expect(store.followAccount(FollowPlatform.bangumi), isNull);
    expect(store.follows, isEmpty);
    expect(store.followPlatform, FollowPlatform.none);

    store = await AppStore.load();
    expect(store.follows, isEmpty);
  });

  test('平台选择切换', () async {
    final store = await freshStore();
    await store.saveFollowAccount(const FollowAccount(
      platform: FollowPlatform.trakt,
      accessToken: 'T1',
    ));
    await store.saveFollowAccount(const FollowAccount(
      platform: FollowPlatform.bangumi,
      accessToken: 'B1',
    ));
    expect(store.followPlatform, FollowPlatform.trakt); // 第一个登录的
    await store.setFollowPlatform(FollowPlatform.bangumi);
    expect(store.followPlatform, FollowPlatform.bangumi);

    final reloaded = await AppStore.load();
    expect(reloaded.followPlatform, FollowPlatform.bangumi);
  });
}
