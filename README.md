# TimeBlock

TimeBlock은 대학생이 주간 시간표와 학업 일정을 관리하고,
캠퍼스 커뮤니티에서 게시글과 댓글을 공유할 수 있는 Flutter 앱이다.

- 개발 형태 — 모바일프로그래밍 수업 팀 프로젝트
- 개발 환경 — Flutter, Dart, Android Studio
- 인증 및 저장 — Firebase Authentication, Cloud Firestore, SQLite

## 주요 기능

- 수강 바구니에서 과목을 시간표에 배치하고 겹치는 시간 확인
- 과제·시험 일정, 휴강·보강, 과목별 학점과 총학점 관리
- 배경색과 격자선 설정, 시간표 이미지 공유, 2×2 홈 위젯
- 이메일 회원가입·로그인, 계정별 시간표 저장
- 캠퍼스 커뮤니티 게시글·댓글 작성 및 실시간 조회

## 시스템 아키텍처

```mermaid
flowchart LR
    User["사용자"] --> App["TimeBlock 앱 · Flutter / Dart"]

    subgraph Device["Android 기기"]
        App
        Repo["Repo.forUser(uid)"]
        DB[("계정별 SQLite 파일")]
        Widget["수업 알림 · 홈 위젯"]

        App -->|"시간표 저장·조회 요청"| Repo
        Repo -->|"uid에 맞는 파일 선택"| DB
        App -->|"시간표 변경 시 갱신"| Widget
    end

    subgraph Firebase["Firebase"]
        Auth["Firebase Authentication"]
        Store[("Cloud Firestore")]
    end

    App -->|"로그인 요청"| Auth
    Auth -->|"로그인한 사용자 uid"| App
    App -->|"게시글·댓글 저장"| Store
    Store -->|"snapshots()로 변경 사항 전달"| App
```

- **커뮤니티** — 게시글과 댓글은 Cloud Firestore에 저장합니다. 앱은 변경 사항을 받아 커뮤니티 화면에 반영합니다.
- **시간표** — 로그인한 사용자의 `uid`를 `Repo.forUser(uid)`에 전달합니다. 해당 계정의 SQLite 파일을 열어 시간표를 저장하고 불러옵니다.
- **알림과 홈 위젯** — 시간표가 변경되면 수업 알림과 홈 위젯에 변경 내용을 반영합니다.

## 내가 맡은 부분

커뮤니티 기능 개발과 Firebase 연동을 담당했다. Cloud Firestore에
게시글과 댓글을 저장하고, 변경 사항이 화면에 실시간으로 반영되도록 구현했다.
게시글은 별도 화면에서 작성하고, 댓글은 상세 화면 하단에서 바로 입력할 수
있도록 구성했다. 화면에는 익명 이름을 표시하고, 로그인 계정의 UID로
작성자를 구분해 본인이 쓴 글에 수정·삭제 메뉴를 표시했다.

두 계정으로 로그인해 같은 게시글과 댓글을 볼 수 있고,
계정에 따라 수정·삭제 메뉴가 다르게 표시되는 것을 확인했다.

## 문제 해결 경험

같은 기기에서 계정을 바꿔도 동일한 시간표가 표시되는 문제가 있었다.
모든 계정이 같은 SQLite 파일을 사용하고 있었기 때문이다.
Firebase UID별로 SQLite 파일을 분리하고, 로그인 시 해당 계정의 파일을
열도록 수정했다. 계정 A의 시간표가 계정 B에서 보이지 않고,
A로 다시 로그인하면 불러와지는 것을 확인했다.

## 직무 연계

공기업의 전산·IT 직무를 희망한다. TimeBlock 프로젝트에서 Firebase를 연동해 게시글과 댓글을 실시간으로 공유하고, 로그인 계정에 따라 작성자를 구분하는 기능을 구현했다. 또한 같은 기기에서 계정을 바꿔도 동일한 시간표가 표시되는 문제를 발견해, 사용자별로 SQLite 저장소를 분리하고 정상적으로 동작하는지 검증했다. 이 과정에서 사용자별 데이터와 권한을 관리하고, 문제가 생겼을 때 원인을 추적해 수정하는 경험을 쌓았다. 이러한 경험을 바탕으로 공기업의 정보시스템을 안정적으로 운영하고 이용자가 겪는 불편을 개선하는 데 기여하고 싶다.
## 커뮤니티 실행 화면

| 게시글 검색 | 새 글 작성 | 게시글 상세 및 댓글 |
| :---: | :---: | :---: |
| <img src="community-search.png.png" width="200" alt="커뮤니티 게시글 검색 화면"> | <img src="community-write.png.png" width="200" alt="새 게시글 작성 화면"> | <img src="community-comments.png.png" width="200" alt="게시글 상세와 댓글 입력 화면"> |
| 제목과 내용으로 게시글을 검색한다. | 별도 화면에서 익명으로 게시글을 작성한다. | 게시글을 읽고 하단에서 댓글을 작성한다. |


## 실행 방법

Android Studio에서 프로젝트를 열고, 실행 환경에 맞는 Firebase 설정 파일을
준비한다. Android 에뮬레이터 또는 기기를 연결하고 아래 명령을 실행한다.

    flutter pub get
    flutter run
