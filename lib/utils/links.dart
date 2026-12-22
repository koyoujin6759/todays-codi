/// Pinterest 핀 검색 페이지 (공개 검색 API가 없어서 링크로 연결한다).
String pinterestSearchUrl(String query) =>
    Uri.https('www.pinterest.com', '/search/pins/', {'q': query}).toString();
