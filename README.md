# TimeBlock Flutter

Android Studio에서 사용할 Flutter/Dart 버전입니다. 외부 패키지 없이 Material 3만 사용하므로 처음 실행할 때 `flutter pub get`만 필요합니다.

## Android Studio에서 실행하기

1. Flutter 및 Dart 플러그인을 설치합니다.
2. Android Studio에서 이 폴더를 엽니다.
3. 터미널에서 아래를 한 번 실행해 Android 플랫폼 파일을 생성합니다.

```powershell
flutter create --platforms=android .
flutter pub get
```

4. 에뮬레이터 또는 Android 기기를 선택한 뒤 `lib/main.dart`를 실행합니다.

## 포함된 화면

- 주간 시간표와 시간 블록
- 수강 바구니에서 시간표에 과목 추가
- 시간 충돌 검사 및 과목 삭제
- 익명 커뮤니티 글 작성
- 앱 테마 색상 및 수업 알림 설정 UI

이 버전은 수업 시연을 위한 로컬 상태 MVP입니다. 앱을 종료하면 추가한 데이터는 초기화됩니다.
