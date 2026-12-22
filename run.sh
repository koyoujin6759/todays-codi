#!/usr/bin/env bash
# 안드로이드 릴리스 APK를 빌드해 Firebase App Distribution으로 내부 테스터에게 배포한다.
#
#   ./run.sh                 빌드 번호를 1 올려 빌드하고 배포
#   ./run.sh "릴리스 노트"     노트를 직접 적어 배포 (없으면 마지막 커밋 메시지)
#
# 준비물
#   env.json      앱 API 키 (env.example.json 참고)
#   deploy.env    배포 설정 (deploy.example.env 참고): Firebase 계정, 테스터 그룹
#   android/key.properties  릴리스 서명 키
set -euo pipefail
cd "$(dirname "$0")"

fail() { echo "✘ $*" >&2; exit 1; }

[ -f deploy.env ] || fail "deploy.env가 없습니다. deploy.example.env를 복사해 값을 채워 주세요."
# shellcheck disable=SC1091
source deploy.env
: "${FIREBASE_ACCOUNT:?deploy.env에 FIREBASE_ACCOUNT를 적어 주세요}"
FIREBASE_PROJECT="${FIREBASE_PROJECT:-toyproject-image}"
FIREBASE_ANDROID_APP_ID="${FIREBASE_ANDROID_APP_ID:-1:28393441563:android:c096b4b421e4c238116bbe}"
TESTER_GROUPS="${TESTER_GROUPS:-internal}"

[ -f env.json ] || fail "env.json이 없습니다. env.example.json을 복사해 키를 채워 주세요."
[ -f android/key.properties ] || fail "android/key.properties가 없어 릴리스 서명을 할 수 없습니다."
command -v flutter >/dev/null || fail "flutter를 찾을 수 없습니다."
command -v firebase >/dev/null || fail "firebase CLI를 찾을 수 없습니다. (npm i -g firebase-tools)"

# 빌드 번호: 마지막으로 배포한 번호 + 1 (로컬 파일에 저장, 배포 성공 후에만 갱신)
BUILD_FILE=.deploy_build_number
last=$(cat "$BUILD_FILE" 2>/dev/null || echo 1)
build=$((last + 1))
version=$(grep -E '^version:' pubspec.yaml | sed -E 's/version: *([^+]+).*/\1/')

commit="$(git rev-parse --short HEAD) $(git log -1 --format=%s)"
branch=$(git rev-parse --abbrev-ref HEAD)
dirty=""
[ -n "$(git status --porcelain)" ] && dirty=" + 커밋 안 한 변경"
notes="${1:-$commit ($branch$dirty)}"

echo "▶ $version ($build) 빌드 · 브랜치 $branch$dirty"
flutter build apk --release --dart-define-from-file=env.json --build-number="$build"

apk=build/app/outputs/flutter-apk/app-release.apk
echo "▶ Firebase App Distribution 업로드 → 그룹: $TESTER_GROUPS"
firebase appdistribution:distribute "$apk" \
  --app "$FIREBASE_ANDROID_APP_ID" \
  --project "$FIREBASE_PROJECT" \
  --account "$FIREBASE_ACCOUNT" \
  --groups "$TESTER_GROUPS" \
  --release-notes "$notes"

echo "$build" > "$BUILD_FILE"
echo "✔ $version ($build) 배포 완료. 테스터에게 알림 메일이 갑니다."
