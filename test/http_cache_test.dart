import 'package:flutter_test/flutter_test.dart';
import 'package:qinglong_app/base/http/http_cache.dart';

/// HTTP 响应缓存：账号隔离、TTL、前缀失效、LRU 与分级 TTL。
void main() {
  setUp(HttpCache.clearAll);

  group('账号隔离', () {
    test('一个账号写入的缓存另一个账号读不到', () {
      HttpCache(0).set<String>('k', 'v0');
      HttpCache(1).set<String>('k', 'v1');
      expect(HttpCache(0).get<String>('k'), 'v0');
      expect(HttpCache(1).get<String>('k'), 'v1');
    });

    test('clearAccount 只清指定账号', () {
      HttpCache(0).set<String>('k', 'v0');
      HttpCache(1).set<String>('k', 'v1');
      HttpCache.clearAccount(0);
      expect(HttpCache(0).get<String>('k'), isNull);
      expect(HttpCache(1).get<String>('k'), 'v1');
    });

    test('同一账号的缓存实例是复用的', () {
      HttpCache(3).set<String>('k', 'v');
      expect(identical(HttpCache(3), HttpCache(3)), isTrue);
      expect(HttpCache(3).get<String>('k'), 'v');
    });
  });

  group('TTL', () {
    test('超过 TTL 后读不到', () async {
      HttpCache(0).set<String>('k', 'v', ttl: const Duration(milliseconds: 40));
      expect(HttpCache(0).get<String>('k'), 'v');
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(HttpCache(0).get<String>('k'), isNull);
    });

    test('过期条目被清除后不会再次返回', () async {
      HttpCache(0).set<String>('k', 'v', ttl: const Duration(milliseconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(HttpCache(0).get<String>('k'), isNull);
      expect(HttpCache(0).get<String>('k'), isNull);
    });
  });

  group('失效', () {
    test('invalidate 只删指定 key', () {
      HttpCache(0).set<String>('a', '1');
      HttpCache(0).set<String>('b', '2');
      HttpCache(0).invalidate('a');
      expect(HttpCache(0).get<String>('a'), isNull);
      expect(HttpCache(0).get<String>('b'), '2');
    });

    test('invalidatePrefix 只清该资源前缀，带路径与查询串的 key 一并清理', () {
      HttpCache(0).set<String>('/api/crons?page=1', 'list');
      HttpCache(0).set<String>('/api/crons/7/log', 'log');
      HttpCache(0).set<String>('/api/envs', 'envs');
      HttpCache(0).set<String>('/open/crons/run', 'run');
      HttpCache(0).invalidatePrefix('/api/crons');
      expect(HttpCache(0).get<String>('/api/crons?page=1'), isNull);
      expect(HttpCache(0).get<String>('/api/crons/7/log'), isNull);
      expect(HttpCache(0).get<String>('/api/envs'), 'envs');
      expect(HttpCache(0).get<String>('/open/crons/run'), 'run');
    });

    test('前缀失效后同前缀的新缓存正常写入与读取', () {
      HttpCache(0).set<String>('/api/envs', 'old');
      HttpCache(0).invalidatePrefix('/api/envs');
      HttpCache(0).set<String>('/api/envs', 'new');
      expect(HttpCache(0).get<String>('/api/envs'), 'new');
      HttpCache(0).invalidatePrefix('/api/envs');
      expect(HttpCache(0).get<String>('/api/envs'), isNull);
    });

    test('覆盖写入同一条 key 后以前缀失效能清掉新值', () {
      HttpCache(0).set<String>('/api/scripts', 'old');
      HttpCache(0).set<String>('/api/scripts', 'new');
      HttpCache(0).invalidatePrefix('/api/scripts');
      expect(HttpCache(0).get<String>('/api/scripts'), isNull);
    });

    test('invalidateAll 清空当前账号', () {
      HttpCache(0).set<String>('a', '1');
      HttpCache(0).invalidateAll();
      expect(HttpCache(0).get<String>('a'), isNull);
    });
  });

  group('LRU', () {
    test('超过单账号上限时淘汰最久未访问的条目', () {
      final cache = HttpCache(0);
      for (var i = 0; i <= HttpCache.maxEntries; i++) {
        cache.set<String>('k$i', '$i');
      }
      expect(cache.get<String>('k0'), isNull);
      expect(cache.get<String>('k${HttpCache.maxEntries}'), isNotNull);
    });

    test('命中会刷新访问顺序，被访问过的条目不会被优先淘汰', () {
      final cache = HttpCache(0);
      for (var i = 0; i < HttpCache.maxEntries; i++) {
        cache.set<String>('k$i', '$i');
      }
      expect(cache.get<String>('k0'), '0');
      cache.set<String>('overflow', 'x');
      expect(cache.get<String>('k0'), '0');
      expect(cache.get<String>('k1'), isNull);
    });
  });

  group('CacheTtl.forUri', () {
    Duration ttl(String uri) => CacheTtl.forUri(uri);

    test('各资源类型映射到对应分级', () {
      expect(ttl('/open/scripts/detail?path=a.js'), CacheTtl.scripts);
      expect(ttl('/api/logs'), CacheTtl.logs);
      expect(ttl('/api/configs/detail?path=config.sh'), CacheTtl.configs);
      expect(ttl('/open/envs?searchValue='), CacheTtl.envs);
      expect(ttl('/api/dependencies'), CacheTtl.dependencies);
      expect(ttl('/api/subscriptions'), CacheTtl.subscriptions);
      expect(ttl('/api/crons?page=1'), CacheTtl.tasks);
      expect(ttl('/api/dashboard/trend?days=7'), CacheTtl.dashboard);
      expect(ttl('/api/system'), CacheTtl.system);
      expect(ttl('/open/user'), CacheTtl.system);
    });

    test('未归类的接口使用默认 30 秒', () {
      expect(ttl('/api/apps'), CacheTtl.defaultTtl);
      expect(ttl('/open/auth/token'), CacheTtl.defaultTtl);
      expect(CacheTtl.defaultTtl, const Duration(seconds: 30));
    });

    test('匹配顺序：/crons/:id/logs 归入 logs 分级', () {
      expect(ttl('/api/crons/1/logs'), CacheTtl.logs);
    });
  });
}
