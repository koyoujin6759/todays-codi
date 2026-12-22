import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toy/models/shopping.dart';
import 'package:toy/screens/price_compare_page.dart';
import 'package:toy/services/shopping_service.dart';

Map<String, dynamic> _r(String title, num? price, {String source = '몰'}) => {
  'title': title,
  'product_link': 'https://example.com/$title',
  'source': source,
  'price': price == null ? null : '₩$price',
  'extracted_price': price,
  'thumbnail': 'https://img/$title.jpg',
};

String _body(List<Map<String, dynamic>> results) =>
    jsonEncode({'shopping_results': results});

ShoppingProduct _p(String title, double price, int rank) => ShoppingProduct(
  title: title,
  price: price,
  priceText: '',
  store: '',
  link: 'l',
  thumbnail: '',
  relevanceRank: rank,
);

void main() {
  group('ShoppingService.search', () {
    test('구글 쇼핑(한국) 파라미터로 요청하고 결과를 파싱한다', () async {
      late Uri sent;
      final client = MockClient((req) async {
        sent = req.url;
        return http.Response.bytes(
          utf8.encode(_body([_r('부츠A', 59000), _r('부츠B', 39000)])),
          200,
        );
      });
      final service = ShoppingService(client: client, apiKey: 'sk');

      final products = await service.search('블랙 첼시부츠');

      expect(sent.host, 'serpapi.com');
      expect(sent.queryParameters['engine'], 'google_shopping');
      expect(sent.queryParameters['q'], '블랙 첼시부츠');
      expect(sent.queryParameters['gl'], 'kr');
      expect(sent.queryParameters['api_key'], 'sk');
      expect(products.map((p) => p.title), ['부츠A', '부츠B']);
      expect(products.first.price, 59000);
      expect(products.first.relevanceRank, 1);
      expect(products.first.link, 'https://example.com/부츠A');
    });

    test('키가 없으면 요청하지 않고 실패한다', () {
      final service = ShoppingService(
        client: MockClient((_) async => fail('호출되면 안 됨')),
        apiKey: '',
      );
      expect(service.isConfigured, isFalse);
      expect(() => service.search('q'), throwsA(isA<ShoppingException>()));
    });

    test('API 오류 메시지를 전달한다', () {
      final service = ShoppingService(
        client: MockClient(
          (_) async =>
              http.Response(jsonEncode({'error': 'Invalid API key.'}), 401),
        ),
        apiKey: 'bad',
      );
      expect(
        () => service.search('q'),
        throwsA(
          isA<ShoppingException>().having(
            (e) => e.message,
            'message',
            contains('Invalid API key'),
          ),
        ),
      );
    });
  });

  group('ShoppingService.searchBest', () {
    MockClient clientFor(
      Map<String, List<Map<String, dynamic>>> byQuery,
      List<String> calls,
    ) {
      return MockClient((req) async {
        final q = req.url.queryParameters['q']!;
        calls.add(q);
        return http.Response.bytes(utf8.encode(_body(byQuery[q] ?? [])), 200);
      });
    }

    test('같은 종류가 적으면 다음 검색어로 이어서 찾고 결과를 합친다', () async {
      final calls = <String>[];
      final service = ShoppingService(
        client: clientFor({
          'q1': [_r('Logo Tee', 27000), _r('플랫슈즈 A', 50000)],
          'q2': [
            _r('플랫슈즈 A', 50000), // q1과 중복
            _r('플랫슈즈 B', 40000),
            _r('단화 C', 45000),
          ],
          'q3': [_r('플랫 D', 30000)],
        }, calls),
        apiKey: 'k',
      );
      final queriesTried = <String>[];

      final result = await service.searchBest(
        ['q1', 'q2', 'q3'],
        keywords: ['플랫', '단화'],
        enough: 3,
        onQuery: (_, q) => queriesTried.add(q),
      );

      expect(calls, ['q1', 'q2']); // 3개 모였으니 q3는 검색 안 함
      expect(result.usedQueries, ['q1', 'q2']);
      expect(queriesTried, ['q1', 'q2']);
      expect(result.products.map((p) => p.title), [
        'Logo Tee',
        '플랫슈즈 A',
        '플랫슈즈 B',
        '단화 C',
      ]);
      expect(result.products.map((p) => p.relevanceRank), [1, 2, 3, 4]);
    });

    test('키워드가 없으면 첫 검색어만 쓴다', () async {
      final calls = <String>[];
      final service = ShoppingService(
        client: clientFor({
          'q1': [_r('a', 1)],
        }, calls),
        apiKey: 'k',
      );
      await service.searchBest(['q1', 'q2']);
      expect(calls, ['q1']);
    });

    test('끝까지 못 찾으면 모든 검색어를 쓰고 끝난다', () async {
      final calls = <String>[];
      final service = ShoppingService(
        client: clientFor({
          'q1': [_r('Tee', 1)],
          'q2': [],
        }, calls),
        apiKey: 'k',
      );
      final result = await service.searchBest(['q1', 'q2'], keywords: ['플랫']);
      expect(calls, ['q1', 'q2']);
      expect(
        ShoppingService.filterByKeywords(result.products, ['플랫']),
        isEmpty,
      );
    });
  });

  group('ShoppingService.parseResponse', () {
    test('가격 없는 상품과 중복을 빼고, 가격 문자열만 있어도 숫자로 읽는다', () {
      final products = ShoppingService.parseResponse(
        _body([
          _r('가격없음', null),
          _r('A', 10000),
          _r('A', 10000),
          {
            'title': '문자열가격',
            'link': 'https://x',
            'price': '₩12,500',
            'source': 's',
          },
        ]),
      );
      expect(products.map((p) => p.title), ['A', '문자열가격']);
      expect(products.last.price, 12500);
      expect(products.map((p) => p.relevanceRank), [1, 2]);
    });

    test('같은 쇼핑몰·같은 가격에 사이즈만 다른 상품은 하나로 합친다', () {
      final products = ShoppingService.parseResponse(
        _body([
          _r('빌츠 첼시 부츠 블랙 / 250', 69900, source: '히썸'),
          _r('빌츠 첼시 부츠 블랙 / 270', 69900, source: '히썸'),
          _r('빌츠 첼시 부츠 블랙 / 250', 69900, source: '다른몰'),
          _r('레더 셔링 플랫슈즈 브라운-230', 54000, source: '셀프'),
          _r('레더 셔링 플랫슈즈 브라운-240', 54000, source: '셀프'),
          _r('라운드 첼시부츠 (블랙) 245', 73500, source: '아날로그'),
          _r('라운드 첼시부츠 (블랙) 250', 73500, source: '아날로그'),
        ]),
      );
      expect(products.map((p) => p.store), ['히썸', '다른몰', '셀프', '아날로그']);
    });

    test('결과 없음 오류는 빈 목록으로 처리한다', () {
      expect(
        ShoppingService.parseResponse(
          jsonEncode({
            'error': "Google hasn't returned any results for this query.",
          }),
        ),
        isEmpty,
      );
    });
  });

  group('ShoppingService.rank', () {
    ShoppingProduct scored(String t, double price, int? sim) =>
        _p(t, price, 1).copyWith(similarity: sim);

    test('최저가순: 가격 오름차순으로 최대 10개', () {
      final products = [
        for (var i = 0; i < 12; i++) _p('상품$i', 100000.0 - i * 1000, i + 1),
      ];
      final ranked = ShoppingService.rank(products);
      expect(ranked, hasLength(10));
      expect(ranked.first.title, '상품11');
      final prices = ranked.map((p) => p.price).toList();
      expect(prices, [...prices]..sort());
    });

    test('유사도순: 유사도 높은 순, 같으면 싼 것부터', () {
      final products = [
        scored('a', 50000, 70),
        scored('b', 90000, 95),
        scored('c', 40000, 95),
        scored('d', 10000, null),
      ];
      expect(
        ShoppingService.rank(
          products,
          sort: ShoppingSort.similarity,
        ).map((p) => p.title),
        ['c', 'b', 'a', 'd'],
      );
    });
  });

  group('ShoppingService.filterByKeywords', () {
    test('상품명에 종류 단어가 있는 것만 (대소문자·띄어쓰기 무시)', () {
      final products = [
        _p('레더 자켓', 1, 1),
        _p('레더 첼시 부츠', 1, 2),
        _p('Chelsea BOOTS', 1, 3),
      ];
      expect(
        ShoppingService.filterByKeywords(products, [
          '첼시부츠',
          'boots',
        ]).map((p) => p.title),
        ['레더 첼시 부츠', 'Chelsea BOOTS'],
      );
      expect(ShoppingService.filterByKeywords(products, []), hasLength(3));
    });
  });

  group('ShoppingService.lensSearch', () {
    test('구글 렌즈로 요청하고 가격 있는 결과만 쓴다', () async {
      late Uri sent;
      final service = ShoppingService(
        client: MockClient((req) async {
          sent = req.url;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'visual_matches': [
                  {
                    'title': '블로그 글',
                    'link': 'https://blog',
                    'source': 'Naver Blog',
                  },
                  {
                    'title': '아티클 레더 첼시 부츠',
                    'link': 'https://nareum.co.kr/p/1',
                    'source': '나름',
                    'thumbnail': 'https://t/1',
                    'rating': 4.6,
                    'reviews': 5,
                    'price': {
                      'value': '₩71,000*',
                      'extracted_value': 71000.0,
                      'currency': '₩',
                    },
                  },
                ],
              }),
            ),
            200,
          );
        }),
        apiKey: 'k',
      );

      final products = await service.lensSearch('https://img/x.jpg');

      expect(sent.queryParameters['engine'], 'google_lens');
      expect(sent.queryParameters['url'], 'https://img/x.jpg');
      expect(sent.queryParameters['country'], 'kr');
      expect(products, hasLength(1));
      expect(products.single.price, 71000);
      expect(products.single.priceText, '₩71,000');
      expect(products.single.link, 'https://nareum.co.kr/p/1');
      expect(products.single.store, '나름');
    });
  });

  test('원화 표시: 쇼핑몰 표시가 원화면 그대로, 아니면 콤마 + 원', () {
    expect(
      formatWon(
        const ShoppingProduct(
          title: 't',
          price: 39000,
          priceText: '₩39,000',
          store: '',
          link: '',
          thumbnail: '',
          relevanceRank: 1,
        ),
      ),
      '₩39,000',
    );
    expect(
      formatWon(
        const ShoppingProduct(
          title: 't',
          price: 1234567,
          priceText: r'$10',
          store: '',
          link: '',
          thumbnail: '',
          relevanceRank: 1,
        ),
      ),
      '1,234,567원',
    );
  });
}
