import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_native/hyper_native.dart';

class _Memory implements CookieStorage {
  String? cookies;

  @override
  Future<String?> read() async => cookies;

  @override
  Future<void> write(String cookies) async => this.cookies = cookies;
}

/// The same rules as CookieJarTest.kt, in the same order.
void main() {
  const shop = 'https://shop.test/a/b';
  late int now;
  late _Memory storage;
  late CookieJar jar;

  CookieJar open() => CookieJar(storage: storage, now: () => DateTime.fromMillisecondsSinceEpoch(now));
  setUp(() {
    now = 1000000;
    storage = _Memory();
    jar = open();
  });

  Future<void> store(List<String> headers, {String from = shop}) => jar.store(headers, Uri.parse(from));
  Future<String?> sent([String url = shop]) => jar.header(Uri.parse(url));

  test('the last value counts, and others stay', () async {
    await store(['a=1', 'b=x=y; HttpOnly', 'a=2']);
    expect(await sent(), 'a=2; b=x=y');
    expect(await sent('https://other.test/'), isNull);
  });

  test('a path covers only what is under it', () async {
    await store(['root=1; Path=/', 'deep=1; Path=/a/b', 'default=1']);
    expect(await sent(), 'deep=1; default=1; root=1');
    expect(await sent('https://shop.test/a/bc'), 'default=1; root=1');
    expect(await sent('https://shop.test'), 'root=1');
  });

  test('a domain covers what is under it, but not others', () async {
    const api = 'https://api.test.example/';
    await store(['own=1; Path=/', 'all=1; Path=/; Domain=.Test.example'], from: api);
    await store(['bad=1; Domain=other.example', 'worse=1; Domain=est.example'], from: api);
    expect(await sent(api), 'own=1; all=1');
    expect(await sent('https://www.test.example/'), 'all=1');
    expect(await sent('https://best.example/'), isNull);
  });

  test('a secure cookie needs https', () async {
    await store(['s=1; Path=/; Secure']);
    await store(['t=1; Path=/; Secure'], from: 'http://shop.test/');
    expect(await sent(), 's=1');
    expect(await sent('http://shop.test/'), isNull);
  });

  test('cookies expire', () async {
    await store([
      'a=1; Max-Age=10; Expires=Wed, 21 Oct 2015 07:28:00 GMT',
      'b=1; Expires=Thu, 01 Jan 1970 00:20:00 GMT',
      'c=1',
    ]);
    expect(await sent(), 'a=1; b=1; c=1');
    now += 10000;
    expect(await sent(), 'b=1; c=1');
    now = 1200000;
    expect(await sent(), 'c=1');
    await store(['c=; Max-Age=0']);
    expect(await sent(), isNull);
  });

  test('only cookies with an end outlive the process', () async {
    await store(['kept=ü"; Max-Age=10', 'session=1']);
    jar = open();
    expect(await sent(), 'kept=ü"');
    await jar.clear();
    jar = open();
    expect(await sent(), isNull);
    storage.cookies = '{broken';
    jar = open();
    expect(await sent(), isNull);
  });
}
