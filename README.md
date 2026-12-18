# TimeBlock

TimeBlock은 대학생이 주간 시간표와 학업 일정을 관리하고,
캠퍼스 커뮤니티에서 게시글과 댓글을 공유할 수 있는 Flutter 앱이다.

- 개발 형태 — 모바일프로그래밍 수업 팀 프로젝트
- 개발 환경 — Flutter, Dart, Android Studio
- 인증 및 저장 — Firebase Authentication, Cloud Firestore, SQLite

## 개발 배경

대학생은 매 학기 시간표를 짜고, 과제 마감일과 시험 일정을 따로 관리해야 한다. 휴강이나 보강이 생기면 기존 시간표와 달라진 일정을 다시 확인해야 하는 불편도 있다.

이러한 불편을 줄이기 위해 수업 시간표, 과제·시험 일정, 휴강·보강 정보를 한곳에서 확인할 수 있는 TimeBlock을 개발했다. 또한 학생들이 학교생활에 필요한 정보를 나눌 수 있도록 익명으로 글을 쓰고 댓글을 달 수 있는 캠퍼스 커뮤니티를 추가했다.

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





## 주요 기능과 코드 위치

### 로그인과 계정별 저장

| 기능 | 코드 위치 | 구현 내용 |
| --- | --- | --- |
| 이메일 회원가입·로그인 | [`auth_gate.dart`](lib/auth_gate.dart) · `_submit()` | 이메일과 비밀번호를 받아 Firebase Authentication으로 회원가입 또는 로그인을 처리한다. |
| 로그인 상태에 따른 화면 전환 | [`auth_gate.dart`](lib/auth_gate.dart) · `AuthGate.build()` | Firebase 인증 상태를 확인해 로그인 화면과 앱 본화면을 전환한다. |
| 계정별 SQLite 파일 분리 | [`repo.dart`](lib/repo.dart) · `Repo.forUser()`, `_open()` | 로그인한 사용자의 `uid`를 기준으로 SQLite 파일을 선택해 시간표와 설정을 계정별로 저장한다. |
| 저장 데이터 불러오기 | [`repo.dart`](lib/repo.dart) · `_create()`, `_loadAll()` | SQLite 테이블을 생성하고 이전에 저장한 시간표, 과목, 설정을 불러온다. |
| 로그아웃 처리 | [`main.dart`](lib/main.dart) · `_signOut()` | 진행 중인 알림·위젯 작업이 끝나기를 기다린 뒤 기존 계정의 알림과 위젯 정보를 정리한다. |

### 시간표와 수강 바구니

| 기능 | 코드 위치 | 구현 내용 |
| --- | --- | --- |
| 시간표 추가·이름 변경·삭제 | [`main.dart`](lib/main.dart) · `_addTable()`, `_renameTable()`, `_deleteTable()` / [`repo.dart`](lib/repo.dart) · `addTimetable()`, `renameTimetable()`, `deleteTimetable()` | 화면에서 입력한 내용을 저장소에 반영해 여러 시간표를 관리한다. |
| 시간표 전환 | [`main.dart`](lib/main.dart) · `_scheduleCard()`, `_onPageChanged()` | 시간표를 좌우로 넘겨 볼 수 있게 하고, 마지막으로 선택한 시간표를 저장한다. |
| 주간 시간표와 현재 시간 표시 | [`main.dart`](lib/main.dart) · `_grid()`, `_courseBlock()`, `_nowLine()` | 요일과 시간에 따라 수업 블록을 배치하고 현재 시간을 선으로 표시한다. |
| 과목 등록·수정·삭제 | [`main.dart`](lib/main.dart) · `_showCourseDialog()`, `_deleteCourse()` / [`repo.dart`](lib/repo.dart) · `upsertCourse()`, `deleteCourse()` | 과목 정보를 입력받아 저장하고, 수정하거나 삭제한 내용을 반영한다. |
| 수강 바구니 | [`main.dart`](lib/main.dart) · `_basket`, `_basketCard()`, `_basketTile()` | 아직 시간표에 배치하지 않은 과목을 모아 보여준다. |
| 분반 수업 등록 | [`main.dart`](lib/main.dart) · `_showCourseDialog()`, `_sessionLabel()` / [`repo.dart`](lib/repo.dart) · `addCourseSessions()` | 한 과목을 1회차와 2회차로 나눠 저장하고, 각 회차를 서로 다른 요일과 시간에 배치할 수 있게 한다. |
| 요일·시간 선택 배치 | [`main.dart`](lib/main.dart) · `_pickTime()`, `_place()` | 바구니에 있는 과목의 요일과 시작 시간을 선택해 시간표에 넣는다. |
| 드래그 배치 | [`main.dart`](lib/main.dart) · `_dropCourse()`, `_place()` | 블록을 놓은 좌표를 요일과 시작 시간으로 바꿔 배치한다. 시작 시간은 15분 단위로 맞춘다. |
| 수업 시간 겹침 검사 | [`main.dart`](lib/main.dart) · `_place()`, `_courseClashMessage()` | 같은 요일의 수업 시간이 겹치는지 확인하고, 겹치는 경우 해당 시간 구간을 안내한다. |
| 시간표 확대·축소 | [`main.dart`](lib/main.dart) · `_zoom()`, `_onPointerMove()` | 확대·축소 조작에 따라 시간표에서 한 시간이 차지하는 높이를 바꾼다. |

### 학업 일정과 학점

| 기능 | 코드 위치 | 구현 내용 |
| --- | --- | --- |
| 과제·시험 일정 등록 및 조회 | [`main.dart`](lib/main.dart) · `_showAcademicSchedule()`, `_upcomingAcademicEntries()` | 과목별로 과제와 시험 일정을 저장하고 다가오는 일정을 날짜순으로 조회한다. |
| 과제·시험 D-day 표시 | [`main.dart`](lib/main.dart) · `_academicScheduleCard()` | 가까운 과제·시험 일정 두 건을 시간표 화면에 표시한다. |
| 휴강·보강 등록과 표시 | [`main.dart`](lib/main.dart) · `_registerClassChange()`, `_classChanges()`, `_classChangeBlock()` | 과목별 휴강·보강 정보를 저장하고 시간표에서 해당 날짜의 변경 내용을 표시한다. |
| 과목별 학점과 총학점 | [`main.dart`](lib/main.dart) · `_editCourseCredits()`, `_courseCredits()`, `_totalCredits`, `_courseGroupId()` | 과목별 학점을 저장하고 총학점을 계산한다. 같은 과목의 분반은 공통 ID로 묶어 학점을 한 번만 더한다. |
| 과목 상세 보기 | [`main.dart`](lib/main.dart) · `_showDetail()` | 과목 정보를 보여주고 학점, 과제·시험, 휴강·보강 관리 화면으로 연결한다. |

### 알림·홈 위젯·화면 설정

| 기능 | 코드 위치 | 구현 내용 |
| --- | --- | --- |
| 수업 알림 설정과 예약 | [`main.dart`](lib/main.dart) · `_setNotify()`, `_setLead()`, `_afterChange()` / [`notification_service.dart`](lib/notification_service.dart) · `requestPermission()`, `scheduleWeekly()` | 사용자가 설정한 시간만큼 수업 시작 전에 알림을 받을 수 있도록 예약한다. |
| 휴강·보강에 따른 알림 갱신 | [`notification_service.dart`](lib/notification_service.dart) · `scheduleWeekly()` | 휴강일에는 기존 수업 알림을 건너뛰고, 보강 일정에는 별도 알림을 예약한다. |
| 다음 수업 조회 | [`main.dart`](lib/main.dart) · `_nextClass()`, `_nextClassTile()` | 다음 수업을 계산해 앱 화면에 보여준다. |
| Android 홈 위젯 | [`main.dart`](lib/main.dart) · `_syncWidget()`, `_writeCurrentWidget()`, `_pinWidget()` / [`TimeBlockWidgetProvider.kt`](android/app/src/main/kotlin/com/example/timeblock/TimeBlockWidgetProvider.kt) · `onUpdate()` | Flutter에서 다음 수업 정보를 위젯에 전달하고, Android 위젯이 해당 정보를 표시한다. |
| 배경·격자선·테마·주말 표시 | [`main.dart`](lib/main.dart) · `_showTableStyle()`, `_setSeed()`, `_setWeekend()` / [`repo.dart`](lib/repo.dart) · `putSetting()` | 시간표 배경과 격자선, 앱 색상, 주말 표시 여부를 바꾸고 선택한 설정을 저장한다. |
| 시간표 이미지 공유 | [`main.dart`](lib/main.dart) · `_shareTable()` | 현재 시간표 영역을 PNG 이미지로 만든 뒤 기기의 공유 메뉴를 연다. |

### 캠퍼스 커뮤니티

| 기능 | 코드 위치 | 구현 내용 |
| --- | --- | --- |
| 게시글 목록·검색 | [`main.dart`](lib/main.dart) · `_community()` / [`community_store.dart`](lib/community_store.dart) · `watchPosts()` | Firestore에서 게시글을 최신순으로 받아오고, 제목이나 내용에 검색어가 포함된 글을 표시한다. |
| 익명 게시글 작성 | [`main.dart`](lib/main.dart) · `_writePost()` / [`community_pages.dart`](lib/community_pages.dart) · `PostEditorPage`, `_save()` / [`community_store.dart`](lib/community_store.dart) · `addPost()` | 제목과 본문을 입력받아 게시글을 저장하고, 작성자 이름은 화면에 익명으로 표시한다. |
| 게시글 상세·댓글 조회 | [`main.dart`](lib/main.dart) · `_openPost()` / [`community_pages.dart`](lib/community_pages.dart) · `PostDetailPage` / [`community_store.dart`](lib/community_store.dart) · `watchComments()` | 게시글 본문과 댓글을 보여주고, Firestore에서 받은 댓글 변경 사항을 상세 화면에 반영한다. |
| 댓글 작성·삭제 | [`community_pages.dart`](lib/community_pages.dart) · `_addComment()`, `_deleteComment()` / [`community_store.dart`](lib/community_store.dart) · `addComment()`, `deleteComment()` | 댓글을 게시글의 하위 컬렉션에 저장하거나 삭제한다. |
| 작성자 구분과 글 수정 | [`community_pages.dart`](lib/community_pages.dart) · `PostDetailPage`, `_edit()` / [`community_store.dart`](lib/community_store.dart) · `currentUserId`, `updatePost()` | 현재 로그인한 사용자의 `uid`와 글의 작성자 ID를 비교해 본인이 작성한 글에 수정·삭제 메뉴를 표시한다. |
| 게시글과 하위 댓글 함께 삭제 | [`community_pages.dart`](lib/community_pages.dart) · `_delete()` / [`community_store.dart`](lib/community_store.dart) · `deletePost()`, `batch.commit()` | 게시글과 그 글에 달린 댓글을 같은 Firestore 배치에 담아 한 번에 삭제한다. |
