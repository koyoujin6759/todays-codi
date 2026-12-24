<p align="center">
  <img src="assets/brand/wordmark.png" alt="오늘의코디" width="260">
</p>

<p align="center">
  옷·신발 사진 한 장으로 <b>어울리는 코디를 찾고</b>, <b>비슷한 상품의 최저가를 비교</b>하고,<br>
  <b>AI 스타일리스트와 대화</b>하고, <b>이번 시즌 트렌드</b>를 보는 Flutter 앱
</p>

<p align="center">
  <img src="https://github.com/koyoujin6759/todays-codi/actions/workflows/test.yml/badge.svg" alt="tests">
</p>

> 개인 포트폴리오용 비상업 프로젝트입니다. 스토어에 배포하지 않습니다.

## 스크린샷

| 홈 | 가격 비교 | AI 스타일리스트 | 트렌드 | 관심 급상승 |
| :-: | :-: | :-: | :-: | :-: |
| <img src="docs/screenshots/home.png" width="160"> | <img src="docs/screenshots/price.png" width="160"> | <img src="docs/screenshots/stylist.png" width="160"> | <img src="docs/screenshots/trend.png" width="160"> | <img src="docs/screenshots/rising.png" width="160"> |

## 주요 기능

| 기능 | 내용 |
| --- | --- |
| **코디 추천** | 옷 사진을 최대 4장 올리면 Gemini가 아이템을 분석하고, 어울리는 코디 검색어를 만들어 핀터레스트 코디 사진을 보여줌 |
| **가격 비교** | 아이템 사진으로 구글 렌즈 이미지 검색 → AI가 후보 상품 사진을 원본과 비교해 유사도를 매기고, 비슷한 상품만 최저가순으로 정렬 |
| **AI 스타일리스트** | 스트리밍 답변, 사진 첨부 질문, "사진 보여줘"라고 하면 AI가 함수 호출로 실제 코디 사진을 검색해 대화에 표시 |
| **트렌드** | ① 팬톤 올해의 컬러 ② **네이버 쇼핑 실제 데이터**로 이번 시즌 관심이 오른 컬러·아이템 ③ 패션위크·트렌드 리포트로 정리한 시즌 트렌드 |
| **코디 둘러보기** | 카테고리를 누르면 Pinterest 검색 페이지로 연결 (홈) |
| **찜한 코디** | 코디 추천 결과·트렌드 상세의 코디 사진을 하트로 저장. 헤더 배지와 찜 목록에 바로 반영되고 앱을 다시 켜도 유지 |
| **내 취향** | 성별·선호 스타일·핏·예산을 한 번 설정하면 코디 추천, AI 스타일리스트, 가격비교(예산 이하 필터)에 함께 반영 |

## 기술 스택

- **Flutter 3 / Dart 3**, Material 3 (자체 테마: 흰 바탕 + 검정 타이포 + 크림 포인트)
- **Riverpod 3**: 앱 전체 상태(찜 목록, 내 취향)와 비동기 데이터(트렌드, 네이버 관심 급상승, 핀터레스트 검색) 관리, `shared_preferences`로 기기에 저장
- **Gemini API**: 구조화된 출력(JSON 스키마), 스트리밍(SSE), 함수 호출(Function Calling), 이미지 입력
- **SerpApi**: 구글 렌즈·쇼핑·이미지 검색
- **NAVER API HUB 쇼핑인사이트**: 시즌별 키워드 관심도
- **Firebase**: 익명 인증 + Storage (렌즈 검색용 임시 이미지 업로드)
- 테스트: `flutter_test`, `http` MockClient (단위·위젯 테스트 80개, GitHub Actions에서 자동 실행)

## 기술적으로 고민한 점

### 1. 가격 비교의 정확도: 텍스트 검색 → 이미지 검색 + AI 재검증
처음에는 AI가 만든 검색어로 쇼핑 검색을 했는데, 검색어가 조금만 어긋나도 전혀 다른 상품이 섞였습니다.
- **구글 렌즈 이미지 검색**을 먼저 쓰고, 결과가 8개 미만일 때만 텍스트 검색으로 보충
- 후보 상품 사진(최대 20개)을 **Gemini가 원본 사진과 직접 비교**해 종류·색·소재·모양 유사도(0~100)를 매기고, 같은 종류이면서 60점 이상만 남김
- 렌즈 검색에는 공개 이미지 URL이 필요해서, 사진을 Firebase Storage에 올렸다가 검색 직후 삭제
  (Storage 규칙: 익명 로그인한 사용자가 자기 폴더에 2MB 미만 이미지만)

### 2. 트렌드 데이터의 함정: "클릭이 많다 ≠ 유행한다"
네이버 쇼핑 데이터를 그대로 쓰면 결과가 왜곡되는 문제가 있었습니다.
- **플랫폼 전체 감소**: 네이버 쇼핑 패션 카테고리 전체 클릭이 작년보다 약 30% 줄어서, 거의 모든 키워드가 "하락"으로 나왔습니다
  → 키워드 증가율을 **카테고리 전체 증가율로 나눈 상대 증가율**(관심 비중 변화)로 비교
- **계절 효과·기본템**: 겨울이면 패딩이 늘 상위권 → 양이 아니라 **작년 같은 기간 대비**로 비교
- **일시적 화제**: 4주 단위 구간 중 **3/4 이상에서 꾸준히 오른** 키워드만 인정
- **검색량이 적은 키워드의 노이즈**: 주별 데이터가 85% 미만이면 제외. 컬러 단독("버건디")은 데이터가 적어 "컬러 + 아이템"("버건디 니트")으로 비교
- **정밀도**: 쇼핑인사이트는 한 요청 안의 최댓값을 100으로 맞추므로, 키워드를 따로 조회해 작은 값도 정밀하게 받음
- 시즌(SS 3~8월 / FW 9~2월)은 날짜로 자동 결정 → 해가 바뀌어도 코드 수정 없이 해당 시즌 데이터

그 결과 퍼플 니트·버건디 니트·발레리나플랫·트렌치코트처럼 **패션 리포트가 꼽은 트렌드와 실제 쇼핑 관심이 겹치는 것**을 확인할 수 있었고,
화면에는 "리포트(업계 시각)"와 "실제 관심(소비자 반응)"을 나란히 보여줍니다.

### 3. 서버 없이 무료 한도 안에서 운영하기
- Gemini 무료 등급이 붐빌 때(503/429) 같은 모델로 한 번 재시도 후 **예비 모델로 자동 전환**
- SerpApi(월 250회): 렌즈 1회 + 부족할 때만 텍스트 검색, 챗봇 사진은 **같은 검색어를 다시 검색하지 않음**, 사용 횟수를 화면에 표시
- 하단 탭은 **처음 열 때만** 화면을 만들어, 트렌드 탭을 열지 않으면 네이버 API를 호출하지 않음
- Firebase 이미지는 업로드 직후 삭제 → 비교 1회 약 0.07원

### 4. AI가 "사진을 보여줄 수 없다"고 답하던 문제
챗봇은 텍스트만 생성할 수 있어서 코디 사진을 요청하면 거절했습니다.
→ `show_outfit_photos` **함수 정의를 Gemini에 주고**, 모델이 검색어와 함께 호출하면 앱이 실제 이미지를 검색해 대화에 붙이도록 바꿨습니다.

### 5. 검색어 품질
"트렌치코트 스타일링"으로 검색하면 헤어 사진이 섞여 나왔습니다. → AI 프롬프트와 코드 양쪽에서 검색어를 "~ 코디"로 맞춤.

### 6. 상태관리: 화면마다 setState → Riverpod
처음에는 화면마다 `setState`와 `FutureBuilder`로 충분했지만, 찜하기와 내 취향처럼 **여러 화면이 같은 값을 봐야 하는 기능**이 생기면서 Riverpod를 도입했습니다.
- **전역 상태** (`Notifier`): 찜 목록과 내 취향을 한 곳에서 바꾸고 저장 → 트렌드 상세, 코디 추천 결과, 찜 목록, 헤더 배지가 동시에 갱신
- **비동기 데이터** (`FutureProvider`): 로딩·에러·데이터를 `AsyncValue`로 다루고, 트렌드 탭은 당겨서 새로고침과 "다시 시도"(`ref.invalidate`)를 지원. 외부 API 호출 횟수가 한정되어 있어 자동 재시도는 끔
- **필요한 만큼만 다시 그리기**: 하트 버튼은 `select`로 자기 사진의 찜 여부만 구독
- **화면 안에서만 쓰는 값**(선택한 탭, 입력 중인 글자)은 그대로 `setState`로 두어 역할을 나눔
- 테스트에서는 서비스·에셋·저장소를 provider override로 바꿔 끼움

## 외부 데이터 사용에 대해

- **핀터레스트 사진**: 핀터레스트는 무료 공식 검색 API를 제공하지 않아, 웹사이트와 같은 **비공식 검색 요청**을 사용합니다.
  핀터레스트 이용약관은 자동 수집을 제한하므로, 학습용 프로젝트에서 위험을 줄이도록 다음을 지켰습니다.
  - 사용자가 요청할 때만 검색 (한 번에 최대 3개 검색어), 미리 모아 두는 데이터는 없음
  - 이미지를 저장하지 않고, 사진을 누르면 **원본 핀 링크와 작성자**를 표시
  - 차단되면 우회하지 않고 핀터레스트 검색 링크만 보여줌
  - 실제 서비스라면 제휴나 공식 API로 바꿔야 합니다
- **시즌 트렌드**(`assets/trends/season_trends.json`): 팬톤 발표와 패션 매체 리포트를 직접 정리했고, 앱 화면에 출처 링크를 표시합니다.
- **홈 배너 사진**: Laura Chouette, [Unsplash](https://unsplash.com/photos/a-woman-in-a-trench-coat-walking-down-a-walkway-U6sbjQhG5hg) ([Unsplash License](https://unsplash.com/license)).
- **로고 글꼴**: 주아체(SIL Open Font License 1.1). `assets/brand/` 참고.

## 프로젝트 구조

```
lib/
├── config/      실행 시 주입하는 API 키 (env.dart)
├── models/      분석 결과, 상품, 채팅, 트렌드 데이터 모델
├── providers/   Riverpod 상태 (찜 목록, 내 취향, 트렌드 데이터, 서비스)
├── services/    Gemini, SerpApi, 네이버, 핀터레스트, Firebase 호출 (화면과 분리, 테스트에서 Mock)
├── screens/     탭 화면 (가격 비교, 홈, 스타일리스트, 트렌드)과 상세 화면
├── widgets/     사진 그리드, 글자 탭, 미니 그래프 등 공용 위젯
└── theme/       앱 테마 (색, 버튼, 탭)
assets/
├── trends/      시즌 트렌드 정리 데이터, 관심 급상승 후보 키워드
└── brand/       로고
```

## 실행 방법

1. API 키 발급

   | 키 | 발급처 | 용도 |
   | --- | --- | --- |
   | `GEMINI_API_KEY` | [Google AI Studio](https://aistudio.google.com/apikey) | 필수. 무료 등급 |
   | `SERPAPI_API_KEY` | [SerpApi](https://serpapi.com/users/sign_up) | 가격 비교, 챗봇 사진. 무료 월 250회 |
   | `NAVER_CLIENT_ID` / `NAVER_CLIENT_SECRET` | [NAVER API HUB](https://www.ncloud.com/product/applicationService/naverApiHub) (쇼핑인사이트) | 트렌드 관심 급상승. 없으면 그 섹션만 숨김 |

2. 키 파일 만들기 (`env.json`은 git에 올라가지 않음)
   ```sh
   cp env.example.json env.json   # 값 입력
   flutter run --dart-define-from-file=env.json
   ```

3. 테스트
   ```sh
   flutter test
   ```

4. 내부 테스터 배포 (Android)
   ```sh
   cp deploy.example.env deploy.env   # Firebase 계정, 테스터 그룹 입력
   ./run.sh                           # 또는 ./run.sh "릴리스 노트"
   ```
   릴리스 APK를 빌드 번호를 1 올려 만들고, Firebase App Distribution의 테스터 그룹에 배포합니다.
   릴리스 노트를 주지 않으면 마지막 커밋 메시지를 씁니다.

> ⚠️ `--dart-define`으로 넣은 키는 앱 바이너리에 포함됩니다. 배포하지 않는 포트폴리오용 방식이며,
> 실제 서비스라면 API 호출을 서버(예: Cloud Functions)로 옮겨 키를 숨겨야 합니다.

<details>
<summary>세부 설정 (Gemini 모델, Firebase, Android 빌드)</summary>

**Gemini 모델**: 기본 `gemini-flash-lite-latest`. `env.json`에 `"GEMINI_MODEL"`로 바꾸고,
예비 모델은 `"GEMINI_FALLBACK_MODELS": "모델1,모델2"`로 지정 (기본 `gemini-3.1-flash-lite`, `gemini-3.5-flash`).

**Firebase**: 프로젝트 `toyproject-image`(Gemini 키와 다른 프로젝트 — 같은 프로젝트에 결제를 연결하면 Gemini가 유료 등급이 됨).
Storage는 Blaze 요금제 필요. 규칙 배포: `firebase deploy --only storage`.
앱 설정 파일(`lib/firebase_options.dart`, `GoogleService-Info.plist`, `google-services.json`)은 `flutterfire configure`로 생성.

**Android 릴리스 빌드**: `android/key.properties`에 업로드 키 정보를 적으면 그 키로 서명합니다 (키스토어와 이 파일은 git에 올라가지 않음).
```sh
flutter build appbundle --release --dart-define-from-file=env.json
```
</details>
